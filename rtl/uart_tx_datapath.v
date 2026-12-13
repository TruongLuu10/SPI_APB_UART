module uart_tx_datapath (
    input wire        pclk,
    input wire        presetn,
    input wire [7:0]  tx_data,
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
    input wire        piso_shift,
    output wire       tick_last,
    output wire       data_last,
    output wire       stop_last,
    output wire       parity_enabled,
    output wire       first_bit,
    output wire       shift_bit,
    output wire       parity_bit
);
    reg [3:0] tick_cnt;
    reg [3:0] bit_idx;
    reg [3:0] frame_len;
    reg [7:0] shift_reg;
    reg       first_data_bit;
    reg       frame_parity;
    reg       frame_par_en;
    reg       frame_stop2;

    wire [7:0] data_mask;
    wire [7:0] masked_tx_data;
    wire       p_even;
    wire       p_odd;
    wire       calc_parity;
    wire [3:0] current_len;

    assign data_mask = (data_bits == 2'b00) ? 8'h1f :
                       (data_bits == 2'b01) ? 8'h3f :
                       (data_bits == 2'b10) ? 8'h7f :
                                              8'hff;

    assign masked_tx_data = tx_data & data_mask;
    assign p_even = ^masked_tx_data;
    assign p_odd = ~p_even;
    assign calc_parity = parity_type ? p_even : p_odd;
    assign current_len = 4'd5 + {2'b00, data_bits};

    assign tick_last = (tick_cnt == 4'd15);
    assign data_last = !(bit_idx < (frame_len - 1'b1));
    assign stop_last = !(frame_stop2 && (bit_idx == 4'd0));
    assign parity_enabled = frame_par_en;
    assign first_bit = first_data_bit;
    assign shift_bit = shift_reg[0];
    assign parity_bit = frame_parity;

    always @(posedge pclk or negedge presetn) begin
        if (!presetn) begin
            tick_cnt <= 4'd0;
            bit_idx <= 4'd0;
            shift_reg <= 8'h00;
            first_data_bit <= 1'b0;
            frame_parity <= 1'b0;
            frame_len <= 4'd8;
            frame_par_en <= 1'b0;
            frame_stop2 <= 1'b0;
        end else begin
            if (frame_capture) begin
                first_data_bit <= masked_tx_data[0];
                frame_len <= current_len;
                frame_par_en <= parity_en;
                frame_parity <= calc_parity;
                frame_stop2 <= stop_bits;
                shift_reg <= {1'b0, masked_tx_data[7:1]};
            end else if (piso_shift) begin
                shift_reg <= {1'b0, shift_reg[7:1]};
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
