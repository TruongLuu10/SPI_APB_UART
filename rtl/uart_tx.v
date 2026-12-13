// UART transmitter FSMD wrapper; external interface retained.
module uart_tx (
    input wire        pclk,
    input wire        presetn,
    input wire        tick,
    input wire [7:0]  tx_data,
    input wire        start,
    input wire        cts_s,
    input wire        tx_dis,
    input wire [1:0]  data_bits,
    input wire        parity_en,
    input wire        parity_type,
    input wire        stop_bits,
    output wire       tx,
    output wire       tx_done
);
    wire frame_capture;
    wire tick_clear;
    wire tick_inc;
    wire bit_clear;
    wire bit_inc;
    wire stop_second;
    wire piso_shift;
    wire tick_last;
    wire data_last;
    wire stop_last;
    wire parity_enabled;
    wire first_bit;
    wire shift_bit;
    wire parity_bit;

    uart_tx_datapath u_datapath (
        .pclk(pclk),
        .presetn(presetn),
        .tx_data(tx_data),
        .data_bits(data_bits),
        .parity_en(parity_en),
        .parity_type(parity_type),
        .stop_bits(stop_bits),
        .frame_capture(frame_capture),
        .tick_clear(tick_clear),
        .tick_inc(tick_inc),
        .bit_clear(bit_clear),
        .bit_inc(bit_inc),
        .stop_second(stop_second),
        .piso_shift(piso_shift),
        .tick_last(tick_last),
        .data_last(data_last),
        .stop_last(stop_last),
        .parity_enabled(parity_enabled),
        .first_bit(first_bit),
        .shift_bit(shift_bit),
        .parity_bit(parity_bit)
    );

    uart_tx_fsm u_fsm (
        .pclk(pclk),
        .presetn(presetn),
        .tick(tick),
        .start(start),
        .cts_s(cts_s),
        .tx_dis(tx_dis),
        .tick_last(tick_last),
        .data_last(data_last),
        .stop_last(stop_last),
        .parity_enabled(parity_enabled),
        .first_bit(first_bit),
        .shift_bit(shift_bit),
        .parity_bit(parity_bit),
        .frame_capture(frame_capture),
        .tick_clear(tick_clear),
        .tick_inc(tick_inc),
        .bit_clear(bit_clear),
        .bit_inc(bit_inc),
        .stop_second(stop_second),
        .piso_shift(piso_shift),
        .tx(tx),
        .tx_done(tx_done)
    );
endmodule
