module uart_tx_fsm (
    input wire  pclk,
    input wire  presetn,
    input wire  tick,
    input wire  start,
    input wire  cts_s,
    input wire  tx_dis,
    input wire  tick_last,
    input wire  data_last,
    input wire  stop_last,
    input wire  parity_enabled,
    input wire  first_bit,
    input wire  shift_bit,
    input wire  parity_bit,
    output reg  frame_capture,
    output reg  tick_clear,
    output reg  tick_inc,
    output reg  bit_clear,
    output reg  bit_inc,
    output reg  stop_second,
    output reg  piso_shift,
    output reg  tx,
    output reg  tx_done
);
    localparam [2:0] TX_IDLE       = 3'd0;
    localparam [2:0] TX_WAIT_CTS   = 3'd1;
    localparam [2:0] TX_START_WAIT = 3'd2;
    localparam [2:0] TX_START      = 3'd3;
    localparam [2:0] TX_DATA       = 3'd4;
    localparam [2:0] TX_PARITY     = 3'd5;
    localparam [2:0] TX_STOP       = 3'd6;

    reg [2:0] state;
    reg [2:0] next_state;
    reg       tx_write;
    reg       tx_value;
    reg       done_write;
    reg       done_value;

    always @* begin
        next_state = state;
        frame_capture = 1'b0;
        tick_clear = 1'b0;
        tick_inc = 1'b0;
        bit_clear = 1'b0;
        bit_inc = 1'b0;
        stop_second = 1'b0;
        piso_shift = 1'b0;
        tx_write = 1'b0;
        tx_value = 1'b1;
        done_write = 1'b0;
        done_value = 1'b0;

        case (state)
            TX_IDLE: begin
                tx_write = 1'b1;
                done_write = 1'b1;
                done_value = 1'b1;
                tick_clear = 1'b1;
                bit_clear = 1'b1;
                if (start && !tx_dis) begin
                    frame_capture = 1'b1;
                    done_value = 1'b0;
                    if (cts_s) begin
                        next_state = TX_WAIT_CTS;
                    end else if (tick) begin
                        next_state = TX_START;
                        tx_value = 1'b0;
                    end else begin
                        next_state = TX_START_WAIT;
                    end
                end
            end

            TX_WAIT_CTS: begin
                tx_write = 1'b1;
                done_write = 1'b1;
                if (!cts_s) begin
                    if (tick) begin
                        next_state = TX_START;
                        tx_value = 1'b0;
                        tick_clear = 1'b1;
                        bit_clear = 1'b1;
                    end else begin
                        next_state = TX_START_WAIT;
                    end
                end
            end

            TX_START_WAIT: begin
                tx_write = 1'b1;
                done_write = 1'b1;
                if (cts_s) begin
                    next_state = TX_WAIT_CTS;
                end else if (tick) begin
                    next_state = TX_START;
                    tx_value = 1'b0;
                    tick_clear = 1'b1;
                    bit_clear = 1'b1;
                end
            end

            TX_START: begin
                tx_write = 1'b1;
                tx_value = 1'b0;
                done_write = 1'b1;
                if (tick) begin
                    if (tick_last) begin
                        tick_clear = 1'b1;
                        bit_clear = 1'b1;
                        next_state = TX_DATA;
                        tx_value = first_bit;
                    end else begin
                        tick_inc = 1'b1;
                    end
                end
            end

            TX_DATA: begin
                done_write = 1'b1;
                if (tick) begin
                    if (tick_last) begin
                        tick_clear = 1'b1;
                        if (!data_last) begin
                            bit_inc = 1'b1;
                            piso_shift = 1'b1;
                            tx_write = 1'b1;
                            tx_value = shift_bit;
                        end else begin
                            bit_clear = 1'b1;
                            tx_write = 1'b1;
                            if (parity_enabled) begin
                                next_state = TX_PARITY;
                                tx_value = parity_bit;
                            end else begin
                                next_state = TX_STOP;
                                tx_value = 1'b1;
                            end
                        end
                    end else begin
                        tick_inc = 1'b1;
                    end
                end
            end

            TX_PARITY: begin
                tx_write = 1'b1;
                tx_value = parity_bit;
                done_write = 1'b1;
                if (tick) begin
                    if (tick_last) begin
                        tick_clear = 1'b1;
                        bit_clear = 1'b1;
                        next_state = TX_STOP;
                        tx_value = 1'b1;
                    end else begin
                        tick_inc = 1'b1;
                    end
                end
            end

            TX_STOP: begin
                tx_write = 1'b1;
                tx_value = 1'b1;
                done_write = 1'b1;
                if (tick) begin
                    if (tick_last) begin
                        tick_clear = 1'b1;
                        if (!stop_last) begin
                            stop_second = 1'b1;
                        end else begin
                            next_state = TX_IDLE;
                            done_value = 1'b1;
                            bit_clear = 1'b1;
                        end
                    end else begin
                        tick_inc = 1'b1;
                    end
                end
            end

            default: begin
                next_state = TX_IDLE;
                tx_write = 1'b1;
                done_write = 1'b1;
                done_value = 1'b1;
            end
        endcase
    end

    always @(posedge pclk or negedge presetn) begin
        if (!presetn) begin
            state <= TX_IDLE;
            tx <= 1'b1;
            tx_done <= 1'b1;
        end else begin
            state <= next_state;
            if (tx_write) begin
                tx <= tx_value;
            end
            if (done_write) begin
                tx_done <= done_value;
            end
        end
    end

endmodule
