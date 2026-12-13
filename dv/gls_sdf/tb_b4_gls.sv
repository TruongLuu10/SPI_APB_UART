`timescale 1ns/1ps
module tb_b4_gls;
  reg  [7:0] ui_in;
  wire [7:0] uo_out;
  reg  [7:0] uio_in;
  wire [7:0] uio_out;
  wire [7:0] uio_oe;
  reg        ena;
  reg        clk;
  reg        rst_n;

  // Pin aliases
  wire uart_tx     = uo_out[0];
  wire uart_rts_n  = uo_out[1];
  wire spi_miso    = uo_out[2];
  wire tx_done     = uo_out[3];
  wire rx_done     = uo_out[4];
  wire parity_err  = uo_out[5];
  wire irq         = uo_out[6];

  tt_um_hust_apb_uart dut (
    .ui_in(ui_in), .uo_out(uo_out),
    .uio_in(uio_in), .uio_out(uio_out), .uio_oe(uio_oe),
    .ena(ena), .clk(clk), .rst_n(rst_n)
  );

  // 25 MHz clock (40 ns)
  initial clk = 1'b0;
  always #20 clk = ~clk;

  initial begin
    #1_000_000;
    $display("TIMEOUT B4_GLS @%0t checks=%0d errors=%0d", $time, checks, errors);
    $finish;
  end

  integer checks = 0;
  integer errors = 0;

  task check_eq(input [31:0] got, input [31:0] exp, input [8*48-1:0] msg);
    begin
      checks = checks + 1;
      if (got !== exp) begin
        errors = errors + 1;
        $display("ERR @%0t %0s: got=0x%08h exp=0x%08h", $time, msg, got, exp);
      end
    end
  endtask

  // 56-bit SPI Mode-0 transfer (sclk period = 400 ns = 10 pclk cycles)
  task spi_xfer(
    input        is_write,
    input  [3:0] word_addr,
    input [31:0] wdata,
    output [31:0] rdata,
    output [15:0] status_tail
  );
    reg [55:0] mosi_frame;
    reg [55:0] miso_frame;
    integer i;
    begin
      mosi_frame = {is_write, 3'b000, word_addr, 8'h00, wdata, 8'h00};
      miso_frame = 56'd0;
      ui_in[3] = 1'b0; // sclk = 0
      ui_in[2] = 1'b0; // cs_n = 0
      #200;
      for (i = 55; i >= 0; i = i - 1) begin
        ui_in[4] = mosi_frame[i];
        #200;
        ui_in[3] = 1'b1; // sclk rise
        miso_frame[i] = spi_miso;
        #200;
        ui_in[3] = 1'b0; // sclk fall
      end
      #200;
      ui_in[2] = 1'b1; // cs_n = 1
      ui_in[4] = 1'b0;
      #400;
      rdata = miso_frame[39:8];
      status_tail = miso_frame[7:0];
    end
  endtask

  task uart_send_byte(input [7:0] b, input integer bit_ns);
    integer i;
    begin
      ui_in[0] = 1'b0; // start bit
      #(bit_ns);
      for (i = 0; i < 8; i = i + 1) begin
        ui_in[0] = b[i];
        #(bit_ns);
      end
      ui_in[0] = 1'b1; // stop bit
      #(bit_ns);
    end
  endtask

  task uart_recv_byte(output [7:0] b, input integer bit_ns);
    integer i;
    begin
      @(negedge uart_tx);
      #(bit_ns / 2); // middle of start bit
      check_eq(uart_tx, 1'b0, "uart_tx_start_bit");
      for (i = 0; i < 8; i = i + 1) begin
        #(bit_ns);
        b[i] = uart_tx;
      end
      #(bit_ns);
      check_eq(uart_tx, 1'b1, "uart_tx_stop_bit");
    end
  endtask

  reg [31:0] rd;
  reg [15:0] st;
  reg [7:0]  tx_byte;

  initial begin
    // rx=1, cts_n=0, spi_cs_n=1, spi_sclk=0, spi_mosi=0
    ui_in  = 8'b0000_0101;
    uio_in = 8'h00;
    ena    = 1'b1;
    rst_n  = 1'b0;

    repeat (4) @(posedge clk);
    #5;
    check_eq(uo_out, 8'b0000_1011, "during_reset_uo_out");
    check_eq(uio_out, 8'h00, "during_reset_uio_out");
    check_eq(uio_oe,  8'h00, "during_reset_uio_oe");

    @(negedge clk);
    rst_n = 1'b1;
    repeat (2) @(posedge clk);
    #5;
    check_eq(uart_rts_n, 1'b0, "post_reset_rts_n");

    // 1. Write & Read BAUD (addr 0x014 = word 5): div_int=1 -> 16*1 = 16 pclks = 640 ns/bit
    spi_xfer(1'b1, 4'd5, 32'h0000_0001, rd, st);
    spi_xfer(1'b0, 4'd5, 32'h0000_0000, rd, st);
    check_eq(rd, 32'h0000_0001, "baud_readback");

    // 2. Write & Read CFG (addr 0x008 = word 2): 8N1 = 0x03
    spi_xfer(1'b1, 4'd2, 32'h0000_0003, rd, st);
    spi_xfer(1'b0, 4'd2, 32'h0000_0000, rd, st);
    check_eq(rd, 32'h0000_0003, "cfg_readback");

    // 3. Write IER (addr 0x018 = word 6): 0x07
    spi_xfer(1'b1, 4'd6, 32'h0000_0007, rd, st);
    spi_xfer(1'b0, 4'd6, 32'h0000_0000, rd, st);
    check_eq(rd, 32'h0000_0007, "ier_readback");

    // 4. TX test: write TXDATA=0x55 (word 0), start_tx=1 (word 3)
    spi_xfer(1'b1, 4'd0, 32'h0000_0055, rd, st);
    fork
      spi_xfer(1'b1, 4'd3, 32'h0000_0001, rd, st);
      uart_recv_byte(tx_byte, 640);
    join
    check_eq(tx_byte, 8'h55, "uart_tx_0x55");
    repeat (20) @(posedge clk);
    check_eq(tx_done, 1'b1, "tx_done_high");
    check_eq(irq,     1'b1, "irq_high_after_tx");

    // 5. RX test: send 0xA3 on rx, then read RXDATA (word 1)
    uart_send_byte(8'hA3, 640);
    repeat (20) @(posedge clk);
    check_eq(rx_done, 1'b1, "rx_done_high");
    spi_xfer(1'b0, 4'd1, 32'h0000_0000, rd, st);
    check_eq(rd[7:0], 8'hA3, "uart_rx_0xA3");

    // 6. Soft reset (CTRL[8]=1 -> word 3, 0x0100)
    spi_xfer(1'b1, 4'd3, 32'h0000_0100, rd, st);
    repeat (4) @(posedge clk);
    check_eq(tx_done, 1'b1, "soft_rst_tx_done");
    check_eq(rx_done, 1'b0, "soft_rst_rx_done");

    if (errors == 0) begin
      $display("PASS B4_GLS checks=%0d errors=0", checks);
    end else begin
      $display("FAIL B4_GLS checks=%0d errors=%0d", checks, errors);
    end
    $finish;
  end
endmodule
