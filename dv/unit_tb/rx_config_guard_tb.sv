`timescale 1ns/1ps
// 25 MHz, 8N1, divisor 8: 320 ns per tick and 5120 ns per bit.
module rx_config_guard_tb;
  reg pclk=0, presetn=0;
  always #20 pclk=~pclk;
  reg psel=0,penable=0,pwrite=0;
  reg [11:0] paddr=0;
  reg [3:0] pstrb=0;
  reg [31:0] pwdata=0;
  wire pready,pslverr;
  wire [31:0] prdata;
  reg rx=1,cts_n=0;
  wire tx,rts_n,irq,tx_done,rx_done,parity_err;
  apb_uart_core dut(.*);
  integer checks=0;
  integer k;
  reg [31:0] rd;

  task automatic ck(input bit ok,input string message);
    checks++;
    if (!ok) $fatal(1,"%s at %0t",message,$time);
  endtask

  task automatic wr(input [11:0] addr,input [31:0] data);
    @(negedge pclk); psel=1;penable=0;pwrite=1;paddr=addr;pwdata=data;pstrb=4'hf;
    @(negedge pclk); penable=1;
    @(posedge pclk); ck(pready===1 && pslverr===0,"APB write response");
    @(negedge pclk); psel=0;penable=0;pwrite=0;pstrb=0;
  endtask

  task automatic read_reg(input [11:0] addr,output [31:0] data);
    @(negedge pclk); psel=1;penable=0;pwrite=0;paddr=addr;pstrb=0;
    @(negedge pclk); penable=1;
    @(posedge pclk); data=prdata;ck(pready===1 && pslverr===0,"APB read response");
    @(negedge pclk); psel=0;penable=0;
  endtask

  task automatic attempt(input [11:0] addr,input [31:0] data,
                         input [3:0] mask,input bit expect_error);
    @(negedge pclk); psel=1;penable=0;pwrite=1;paddr=addr;pwdata=data;pstrb=mask;
    @(negedge pclk); penable=1;
    @(posedge pclk);
    ck(pready===1 && pslverr===expect_error,
       $sformatf("addr=%h mask=%b expected error=%b got=%b",addr,mask,expect_error,pslverr));
    @(negedge pclk); psel=0;penable=0;pwrite=0;pstrb=0;
  endtask

  task automatic check_frame(input integer delay_ns,input bit cfg);
    integer j;
    @(negedge pclk); #1;
    fork
      begin
        rx=0; #5120;
        for(j=0;j<8;j++) begin rx=(j%2==0); #5120; end
        rx=1; #5120;
      end
      begin
        // delay=0 aligns APB completion with capture of the synchronized edge.
        #(delay_ns);
        if(cfg) attempt(8,0,1,1);
        else attempt(20,16,3,1);
        read_reg(16,rd); ck(rd[3]===0,"busy asserted before start confirmation");
        read_reg(8,rd); ck(rd===3,"CFG changed");
        read_reg(20,rd); ck(rd===8,"BAUD changed");
        #3000;
        read_reg(16,rd); ck(rd[3]===1,"confirmed start must assert busy");
      end
    join
    read_reg(16,rd); ck(rd===3,"unexpected flags after frame");
    read_reg(4,rd); ck(rd===8'h55,"corrupted RX data");
  endtask

  initial begin
    repeat(5) @(negedge pclk); presetn=1;
    repeat(8) @(negedge pclk);
    wr(8,3); wr(20,8); repeat(200) @(negedge pclk);
    for(k=0;k<=7;k++) begin
      check_frame(k*320,0);
      check_frame(k*320,1);
    end
    // A short pulse must release the guard after the midpoint check.
    @(negedge pclk); rx=0; #640; rx=1;
    #3200; read_reg(16,rd); ck(rd===1,"false start changed status");
    wr(20,12); read_reg(20,rd); ck(rd===12,"BAUD locked after false start");
    wr(8,2); read_reg(8,rd); ck(rd===2,"CFG locked after false start");
    wr(0,85); wr(12,1); repeat(10) @(negedge pclk);
    for(k=0;k<16;k++) begin
      ck(tx_done===0,"TX must be busy");
      attempt(0,32'hffffffff,k[3:0],k[0]);
      read_reg(0,rd); ck(rd===85,"TXDATA changed while busy");
    end
    attempt(12,1,2,0);
    attempt(12,1,1,1);
    $display("GUARD_SUMMARY checks=%0d errors=0",checks);
    $finish;
  end
endmodule
