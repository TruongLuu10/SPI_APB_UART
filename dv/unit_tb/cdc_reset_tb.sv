`timescale 1ns/1ps
// Targeted public-interface regression for B6 idle qualification and reset output.
module cdc_reset_tb;
  reg pclk=0,presetn=1;
  always #20 pclk=~pclk;
  reg psel=0,penable=0,pwrite=0;
  reg [11:0] paddr=0;
  reg [3:0] pstrb=0;
  reg [31:0] pwdata=0;
  wire soft_rst,peripheral_rst_n;
  integer checks=0,received=0;
  reg check_reset_edges=0;
  reg rx=0;
  wire [7:0] rx_data;
  wire rx_valid,parity_err,frame_err;
  apb_regs regs(.pclk(pclk),.presetn(presetn),.psel(psel),.penable(penable),
    .pwrite(pwrite),.paddr(paddr),.pstrb(pstrb),.pwdata(pwdata),
    .tx_done(1'b1),.rx_start_pending(1'b0),
        .rx_data_in(8'h00),.rx_valid(1'b0),.rx_busy(1'b0),
    .parity_err_in(1'b0),.frame_err_in(1'b0),.soft_rst(soft_rst),
    .peripheral_rst_n(peripheral_rst_n));
  uart_rx receiver(.pclk(pclk),.presetn(presetn),.tick(1'b1),.rx(rx),
    .rx_dis(1'b0),.rx_done(1'b0),.data_bits(2'd3),.parity_en(1'b0),
    .parity_type(1'b0),.stop_bits(1'b0),.rx_data(rx_data),.rx_valid(rx_valid),
    .parity_err(parity_err),.frame_err(frame_err));
  task automatic ck(input bit pass,input string text);
    checks++;
    if(!pass)$fatal(1,"%s at %0t",text,$time);
  endtask
  always @(peripheral_rst_n) begin
    if(check_reset_edges && presetn)
      ck(($time % 40)==20,"Peripheral reset changed between clock edges");
  end
  always @(negedge pclk) begin
    if(presetn && rx_valid)begin
      received++;
      ck(rx_data===8'ha6,"RX recovery data mismatch");
      ck(parity_err===0 && frame_err===0,"RX recovery frame flags");
    end
  end
  task automatic request_setup;
    psel=1;penable=0;pwrite=1;paddr=12'h00c;pstrb=4'h2;pwdata=32'h100;
  endtask
  task automatic bus_idle;
    psel=0;penable=0;pwrite=0;pstrb=0;pwdata=0;
  endtask
  task automatic send_a6;
    reg [7:0] byte_value;
    integer i;
    byte_value=8'ha6;
    @(negedge pclk);#17;rx=0;#640;
    for(i=0;i<8;i++)begin rx=byte_value[i];#640;end
    rx=1;#640;
  endtask
  initial begin
    // Drive a real asynchronous assertion edge before the first pclk edge.
    #1;presetn=0;
    #1;ck(peripheral_rst_n===0,"Hardware reset must assert without waiting for clock");
    repeat(4)@(negedge pclk);
    presetn=1;check_reset_edges=1;
    #1;ck(peripheral_rst_n===0,"Hardware reset release must wait for pclk");
    @(posedge pclk);#1;ck(peripheral_rst_n===1,"Hardware reset release");
    // Bus changes during SETUP must never reach an asynchronous reset pin.
    @(negedge pclk);request_setup();
    #3;pwdata=0;#3;pwdata=32'h100;#3;paddr=12'h008;#3;paddr=12'h00c;
    ck(peripheral_rst_n===1,"SETUP glitches affected registered reset");
    @(negedge pclk);penable=1;
    @(posedge pclk);#1;ck(soft_rst===1 && peripheral_rst_n===0,"Soft reset first active cycle");
    @(negedge pclk);bus_idle();request_setup();
    @(posedge pclk);#1;ck(soft_rst===1 && peripheral_rst_n===0,"Soft reset second active cycle");
    @(negedge pclk);penable=1;
    @(posedge pclk);#1;ck(soft_rst===0 && peripheral_rst_n===1,"Repeated request must not stretch active reset");
    @(negedge pclk);bus_idle();
    // RX held low across reset must not become an artificial start bit.
    #8000;ck(received==0,"RX manufactured frame from synchronizer reset values");
    rx=1;#2560;
    send_a6();#1280;
    ck(received==1,"RX did not recover after real idle/start");
    @(negedge pclk);#7;presetn=0;rx=0;
    #1;ck(peripheral_rst_n===0,"Off-edge hard reset assertion");
    repeat(3)@(negedge pclk);presetn=1;
    #8000;ck(received==1,"RX manufactured frame after second reset");
    rx=1;#2560;send_a6();#1280;
    ck(received==2,"RX second reset recovery");
    $display("CDC_RESET_SUMMARY checks=%0d errors=0",checks);
    $finish;
  end
  initial begin #1000000;$fatal(1,"Watchdog");end
endmodule
