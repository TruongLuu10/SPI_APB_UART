`timescale 1ns/1ps
// Black-box APB/UART test. Oracle: project spec section 4.3, 16 ticks/bit.
// At 25 MHz and BAUD=1: bit period 640 ns, rate 1,562,500 baud.
// Independent RX driver and TX decoder; no DUT internal signals are observed.
module uart_max_baud_tb;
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
  integer tx_frames=0,rx_frames=0,checks=0;
  integer phase_idx,value_idx;
  reg [31:0] rd;
  time start_at,first_data_at;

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

  task automatic decode_tx(input [7:0] expected);
    reg [7:0] got;
    integer j;
    @(negedge tx);
    #320;ck(tx===0,"TX start bit");
    for(j=0;j<8;j++) begin #640;got[j]=tx;end
    #640;ck(tx===1,"TX stop bit");
    ck(got===expected,$sformatf("TX data exp=%02h got=%02h",expected,got));
    tx_frames++;
  endtask

  task automatic send_rx(input [7:0] data,input integer phase_ns);
    integer j;
    @(negedge pclk); #(phase_ns);
    rx=0;#640;
    for(j=0;j<8;j++)begin rx=data[j];#640;end
    rx=1;#640;
  endtask

  task automatic wait_tx_idle;
    integer j;
    j=0;
    while(tx_done!==1 && j<300)begin @(negedge pclk);j++;end
    ck(tx_done===1,"TX completion watchdog");
  endtask

  initial begin
    repeat(5)@(negedge pclk);
    presetn=1;
    repeat(6)@(negedge pclk);
    wr(12'h008,32'h3); // 8N1
    wr(12'h014,32'h1); // div_int=1, div_frac=0
    read_reg(12'h014,rd);ck(rd===32'h1,"Minimum divisor readback");

    // Explicit bit-duration measurement, using 0x55 so D0=1.
    wr(12'h000,32'h55);
    fork
      wr(12'h00c,32'h1);
      begin
        @(negedge tx);start_at=$time;
        @(posedge tx);first_data_at=$time;
        ck(first_data_at-start_at==640,"TX bit period must be 640 ns");
        $display("MAX_BAUD_PERIOD bit_ns=%0d baud=1562500",first_data_at-start_at);
      end
      decode_tx(8'h55);
    join
    wait_tx_idle();

    // All 256 bytes, independent serial input/output, four RX clock phases.
    for(phase_idx=0;phase_idx<4;phase_idx++)begin
      for(value_idx=0;value_idx<256;value_idx++)begin
        wr(12'h000,value_idx);
        fork
          wr(12'h00c,32'h1);
          decode_tx(value_idx[7:0]);
          send_rx(value_idx[7:0],1+10*phase_idx);
        join
        begin : wait_rx_block
          integer n;
          n=0;
          while(rx_done!==1 && n<100)begin @(negedge pclk);n++;end
          ck(rx_done===1,"RX completion watchdog");
        end
        // STAT is checked before RXDATA because reading RXDATA clears flags.
        // Spec STAT: parity_err[2], frame_err[6], overrun[7], rx_done[1].
        read_reg(12'h010,rd);
        ck((rd & 32'hc4)===0,"Unexpected parity/frame/overrun flags before RXDATA");
        ck(rd[1]===1,"RXDATA should be pending");
        read_reg(12'h004,rd);
        ck(rd[7:0]===value_idx[7:0],$sformatf("RX data exp=%02h got=%02h phase=%0d",value_idx[7:0],rd[7:0],phase_idx));
        ck(parity_err===0,"Unexpected parity error");
        read_reg(12'h010,rd);
        ck((rd & 32'hc6)===0,"RX flags should clear after RXDATA");
        rx_frames++;
        wait_tx_idle();
      end
    end
    $display("MAX_BAUD_SUMMARY tx_frames=%0d rx_frames=%0d rx_phases=4 checks=%0d errors=0 baud=1562500",tx_frames,rx_frames,checks);
    $finish;
  end
  initial begin #20000000;$fatal(1,"Global watchdog");end
endmodule
