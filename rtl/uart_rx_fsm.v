module uart_rx_fsm (
    input wire  pclk,
    input wire  presetn,
    input wire  tick,
    input wire  rx_dis,
    input wire  rx_falling_edge,
    input wire  rx_sample,
    input wire  tick_mid,
    input wire  tick_last,
    input wire  data_last,
    input wire  parity_enabled,
    input wire  stop2_enabled,
    input wire  first_stop,
    output reg  frame_capture,
    output reg  tick_clear,
    output reg  tick_inc,
    output reg  bit_clear,
    output reg  bit_inc,
    output reg  stop_second,
    output reg  sample_data,
    output reg  check_parity,
    output reg  check_stop,
    output reg  commit_data,
    output reg  rx_valid,
    output reg  rx_busy,
    output wire rx_start_pending
);
    localparam [2:0] RX_IDLE   = 3'd0;
    localparam [2:0] RX_START  = 3'd1;
    localparam [2:0] RX_DATA   = 3'd2;
    localparam [2:0] RX_PARITY = 3'd3;
    localparam [2:0] RX_STOP   = 3'd4;

    reg [2:0] state;
    reg [2:0] next_state;
    reg       busy_write;
    reg       busy_value;
    reg       valid_set;

    // Lock configuration on the capture edge, before STAT.rx_busy at tick 8.
    assign rx_start_pending = frame_capture || ((state == RX_START) && !rx_busy);

    always @* begin
        next_state = state;
        frame_capture = 1'b0;
        tick_clear = 1'b0;
        tick_inc = 1'b0;
        bit_clear = 1'b0;
        bit_inc = 1'b0;
        stop_second = 1'b0;
        sample_data = 1'b0;
        check_parity = 1'b0;
        check_stop = 1'b0;
        commit_data = 1'b0;
        busy_write = 1'b0;
        busy_value = 1'b0;
        valid_set = 1'b0;

        case (state)
            RX_IDLE: begin
                busy_write = 1'b1;
                tick_clear = 1'b1;
                bit_clear = 1'b1;
                if (rx_falling_edge && !rx_dis) begin
                    next_state = RX_START;
                    frame_capture = 1'b1;
                end
            end

            RX_START: begin
                // Assert rx_busy only after confirming a low start bit at tick 8.
                busy_write = 1'b1;
                busy_value = rx_busy;
                if (tick) begin
                    if (tick_mid) begin
                        if (rx_sample) begin
                            next_state = RX_IDLE;
                            busy_value = 1'b0;
                            tick_clear = 1'b1;
                        end else begin
                            busy_value = 1'b1;
                            tick_inc = 1'b1;
                        end
                    end else if (tick_last) begin
                        tick_clear = 1'b1;
                        bit_clear = 1'b1;
                        next_state = RX_DATA;
                    end else begin
                        tick_inc = 1'b1;
                    end
                end
            end

            RX_DATA: begin
                busy_write = 1'b1;
                busy_value = 1'b1;
                if (tick) begin
                    if (tick_mid) begin
                        sample_data = 1'b1;
                        tick_inc = 1'b1;
                    end else if (tick_last) begin
                        tick_clear = 1'b1;
                        if (!data_last) begin
                            bit_inc = 1'b1;
                        end else begin
                            bit_clear = 1'b1;
                            if (parity_enabled) begin
                                next_state = RX_PARITY;
                            end else begin
                                next_state = RX_STOP;
                            end
                        end
                    end else begin
                        tick_inc = 1'b1;
                    end
                end
            end

            RX_PARITY: begin
                busy_write = 1'b1;
                busy_value = 1'b1;
                if (tick) begin
                    if (tick_mid) begin
                        check_parity = 1'b1;
                        tick_inc = 1'b1;
                    end else if (tick_last) begin
                        tick_clear = 1'b1;
                        bit_clear = 1'b1;
                        next_state = RX_STOP;
                    end else begin
                        tick_inc = 1'b1;
                    end
                end
            end

            RX_STOP: begin
                busy_write = 1'b1;
                busy_value = 1'b1;
                if (tick) begin
                    if (!stop2_enabled) begin
                        if (tick_mid) begin
                            check_stop = 1'b1;
                            commit_data = 1'b1;
                            valid_set = 1'b1;
                            next_state = RX_IDLE;
                            busy_value = 1'b1;
                            tick_clear = 1'b1;
                            bit_clear = 1'b1;
                        end else begin
                            tick_inc = 1'b1;
                        end
                    end else if (first_stop) begin
                        if (tick_mid) begin
                            check_stop = 1'b1;
                            tick_inc = 1'b1;
                        end else if (tick_last) begin
                            stop_second = 1'b1;
                            tick_clear = 1'b1;
                        end else begin
                            tick_inc = 1'b1;
                        end
                    end else begin
                        if (tick_mid) begin
                            check_stop = 1'b1;
                            commit_data = 1'b1;
                            valid_set = 1'b1;
                            next_state = RX_IDLE;
                            busy_value = 1'b1;
                            tick_clear = 1'b1;
                            bit_clear = 1'b1;
                        end else begin
                            tick_inc = 1'b1;
                        end
                    end
                end
            end

            default: begin
                next_state = RX_IDLE;
                busy_write = 1'b1;
            end
        endcase
    end

    always @(posedge pclk or negedge presetn) begin
        if (!presetn) begin
            state <= RX_IDLE;
            rx_busy <= 1'b0;
            rx_valid <= 1'b0;
        end else begin
            state <= next_state;
            rx_valid <= valid_set;
            if (busy_write) begin
                rx_busy <= busy_value;
            end
        end
    end

endmodule
