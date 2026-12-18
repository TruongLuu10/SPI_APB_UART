module uart_rx_datapath (
    input wire        pclk,
    input wire        presetn,
    input wire        rx,
    input wire [1:0]  data_bits,
    input wire        parity_en,
    input wire        parity_type,
    input wire        stop_bits,
    input wire        frame_capture,
    input wire        tick_clear,
    input wire        tick_inc,
    input wire        bit_clear,
    input wire        bit_inc,
    input wire        stop_second,
    input wire        sample_data,
    input wire        check_parity,
    input wire        check_stop,
    input wire        commit_data,
    output wire       rx_falling_edge,
    output wire       rx_sample,
    output wire       tick_mid,
    output wire       tick_last,
    output wire       data_last,
    output wire       parity_enabled,
    output wire       stop2_enabled,
    output wire       first_stop,
    output reg [7:0]  rx_data,
    output reg        parity_err,
    output reg        frame_err
);
    (* async_reg = "true" *) reg rx_sync1;
    (* async_reg = "true" *) reg rx_sync2;
    reg rx_sync2_d;
    reg [1:0] rx_sync_valid;
    reg rx_armed;
    reg idle_high_seen;
    reg [3:0] tick_cnt;
    reg [3:0] bit_idx;
    reg [3:0] frame_len;
    reg [7:0] rx_shift_reg;
    reg frame_par_en;
    reg frame_par_type;
    reg frame_stop2;

    wire [7:0] data_mask;
    wire [7:0] masked_rx_data;
    wire       p_calc_even;
    wire       p_calc_odd;
    wire       p_expected;

    assign data_mask = (frame_len == 4'd5) ? 8'h1f :
                       (frame_len == 4'd6) ? 8'h3f :
                       (frame_len == 4'd7) ? 8'h7f :
                                             8'hff;

    assign masked_rx_data = rx_shift_reg & data_mask;
    assign p_calc_even = ^masked_rx_data;
    assign p_calc_odd = ~p_calc_even;
    assign p_expected = frame_par_type ? p_calc_even : p_calc_odd;

    // After reset, require idle-high before accepting a falling edge.
    assign rx_falling_edge = rx_armed &&
                             (rx_sync2_d == 1'b1) &&
                             (rx_sync2 == 1'b0);
    assign rx_sample = rx_sync2;

    // Zero-based count 7 marks the eighth oversampling tick.
    assign tick_mid = (tick_cnt == 4'd7);
    assign tick_last = (tick_cnt == 4'd15);
    assign data_last = !(bit_idx < (frame_len - 1'b1));
    assign parity_enabled = frame_par_en;
    assign stop2_enabled = frame_stop2;
    assign first_stop = (bit_idx == 4'd0);

    always @(posedge pclk or negedge presetn) begin
        if (!presetn) begin
            rx_sync1 <= 1'b1;
            rx_sync2 <= 1'b1;
            rx_sync2_d <= 1'b1;
            rx_sync_valid <= 2'b00;
            rx_armed <= 1'b0;
            idle_high_seen <= 1'b0;
            tick_cnt <= 4'd0;
            bit_idx <= 4'd0;
            rx_shift_reg <= 8'h00;
            frame_len <= 4'd8;
            frame_par_en <= 1'b0;
            frame_par_type <= 1'b0;
            frame_stop2 <= 1'b0;
            rx_data <= 8'h00;
            parity_err <= 1'b0;
            frame_err <= 1'b0;
        end else begin
            rx_sync1 <= rx;
            rx_sync2 <= rx_sync1;
            rx_sync2_d <= rx_sync2;
            rx_sync_valid <= {rx_sync_valid[0], 1'b1};

            if (!rx_armed) begin
                // Wait for real samples to traverse both stages after reset.
                // FF1 must feed FF2 only; all functional logic uses FF2.
                if (rx_sync_valid[1] && rx_sync2) begin
                    if (idle_high_seen) begin
                        rx_armed <= 1'b1;
                    end else begin
                        idle_high_seen <= 1'b1;
                    end
                end else begin
                    idle_high_seen <= 1'b0;
                end
            end

            if (frame_capture) begin
                rx_shift_reg <= 8'h00;
                parity_err <= 1'b0;
                frame_err <= 1'b0;
                frame_len <= 4'd5 + {2'b00, data_bits};
                frame_par_en <= parity_en;
                frame_par_type <= parity_type;
                frame_stop2 <= stop_bits;
            end else begin
                if (sample_data) begin
                    rx_shift_reg[bit_idx[2:0]] <= rx_sync2;
                end
                if (check_parity && (rx_sync2 != p_expected)) begin
                    parity_err <= 1'b1;
                end
                if (check_stop && (rx_sync2 == 1'b0)) begin
                    frame_err <= 1'b1;
                end
            end

            if (commit_data) begin
                rx_data <= rx_shift_reg & data_mask;
            end

            if (tick_clear) begin
                tick_cnt <= 4'd0;
            end else if (tick_inc) begin
                tick_cnt <= tick_cnt + 1'b1;
            end

            if (bit_clear) begin
                bit_idx <= 4'd0;
            end else if (stop_second) begin
                bit_idx <= 4'd1;
            end else if (bit_inc) begin
                bit_idx <= bit_idx + 1'b1;
            end
        end
    end

endmodule
