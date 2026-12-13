// =============================================================================
// Module: spi2apb
// Description: SPI mode-0, MSB-first, fixed 56-bit frame to APB4 bridge wrapper.
//              Integrates spi_fsm (3-block frame controller FSM with bit_counter)
//              and spi_datapath (pure datapath driven by FSM control enables).
// Reference: HD-APB-UART-tuong-tac.html, Section 9
// Standard: Verilog-2001, synchronous to pclk, active-low presetn
// =============================================================================

module spi2apb (
    input  wire        pclk,
    input  wire        presetn,
    input  wire        spi_cs_n,
    input  wire        spi_sclk,
    input  wire        spi_mosi,
    output wire        spi_miso,
    output wire        psel,
    output wire        penable,
    output wire        pwrite,
    output wire [11:0] paddr,
    output wire [3:0]  pstrb,
    output wire [31:0] pwdata,
    input  wire        pready,
    input  wire        pslverr,
    input  wire [31:0] prdata
);
    wire        cs_sync;
    wire        sclk_rise;
    wire        sclk_fall;
    wire        cmd_shift_en;
    wire        cmd_end;
    wire        data_shift_en;
    wire        data_end;
    wire [1:0]  miso_sel;
    wire [4:0]  read_bit_offset;
    wire        wait_cs;

    spi_fsm u_fsm (
        .pclk(pclk),
        .presetn(presetn),
        .cs_sync(cs_sync),
        .sclk_rise(sclk_rise),
        .spi_state(),
        .bit_count(),
        .read_bit_offset(read_bit_offset),
        .cmd_shift_en(cmd_shift_en),
        .cmd_end(cmd_end),
        .data_shift_en(data_shift_en),
        .data_end(data_end),
        .miso_sel(miso_sel),
        .wait_cs(wait_cs)
    );

    spi_datapath u_datapath (
        .pclk(pclk),
        .presetn(presetn),
        .spi_cs_n(spi_cs_n),
        .spi_sclk(spi_sclk),
        .spi_mosi(spi_mosi),
        .spi_miso(spi_miso),
        .cmd_shift_en(cmd_shift_en),
        .cmd_end(cmd_end),
        .data_shift_en(data_shift_en),
        .data_end(data_end),
        .miso_sel(miso_sel),
        .read_bit_offset(read_bit_offset),
        .wait_cs(wait_cs),
        .cs_sync(cs_sync),
        .sclk_rise(sclk_rise),
        .sclk_fall(sclk_fall),
        .psel(psel),
        .penable(penable),
        .pwrite(pwrite),
        .paddr(paddr),
        .pstrb(pstrb),
        .pwdata(pwdata),
        .pready(pready),
        .pslverr(pslverr),
        .prdata(prdata)
    );

endmodule
