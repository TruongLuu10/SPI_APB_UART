module uart_rx (
    input wire        pclk,
    input wire        presetn,
    input wire        tick,
    input wire        rx,
    input wire        rx_dis,
    input wire        rx_done,
    input wire [1:0]  data_bits,
    input wire        parity_en,
    input wire        parity_type,
    input wire        stop_bits,
    output wire [7:0] rx_data,
    output wire       rx_valid,
    output wire       rx_busy,
    output wire       parity_err,
    output wire       frame_err,
    output wire       rts_n,
    output wire       rx_start_pending
);
    wire frame_capture;
    wire tick_clear;
    wire tick_inc;
    wire bit_clear;
    wire bit_inc;
    wire stop_second;
    wire sample_data;
    wire check_parity;
    wire check_stop;
    wire commit_data;
    wire rx_falling_edge;
    wire rx_sample;
    wire tick_mid;
    wire tick_last;
    wire data_last;
    wire parity_enabled;
    wire stop2_enabled;
    wire first_stop;

    assign rts_n = rx_dis | rx_done;

    uart_rx_datapath u_datapath (
        .pclk(pclk),
        .presetn(presetn),
        .rx(rx),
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
        .sample_data(sample_data),
        .check_parity(check_parity),
        .check_stop(check_stop),
        .commit_data(commit_data),
        .rx_falling_edge(rx_falling_edge),
        .rx_sample(rx_sample),
        .tick_mid(tick_mid),
        .tick_last(tick_last),
        .data_last(data_last),
        .parity_enabled(parity_enabled),
        .stop2_enabled(stop2_enabled),
        .first_stop(first_stop),
        .rx_data(rx_data),
        .parity_err(parity_err),
        .frame_err(frame_err)
    );

    uart_rx_fsm u_fsm (
        .pclk(pclk),
        .presetn(presetn),
        .tick(tick),
        .rx_dis(rx_dis),
        .rx_falling_edge(rx_falling_edge),
        .rx_sample(rx_sample),
        .tick_mid(tick_mid),
        .tick_last(tick_last),
        .data_last(data_last),
        .parity_enabled(parity_enabled),
        .stop2_enabled(stop2_enabled),
        .first_stop(first_stop),
        .frame_capture(frame_capture),
        .tick_clear(tick_clear),
        .tick_inc(tick_inc),
        .bit_clear(bit_clear),
        .bit_inc(bit_inc),
        .stop_second(stop_second),
        .sample_data(sample_data),
        .check_parity(check_parity),
        .check_stop(check_stop),
        .commit_data(commit_data),
        .rx_valid(rx_valid),
        .rx_busy(rx_busy),
        .rx_start_pending(rx_start_pending)
    );
endmodule
