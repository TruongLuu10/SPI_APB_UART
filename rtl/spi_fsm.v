// =============================================================================
// Module: spi_fsm
// Description: SPI mode-0 frame controller FSM with 3-block architecture:
//              1. Sequential State & Counter Register
//              2. Combinational Next-State Logic (matching frame flow diagram)
//              3. Combinational Output Logic using case(state) with default assigns
// =============================================================================

module spi_fsm (
    input  wire        pclk,
    input  wire        presetn,
    input  wire        cs_sync,
    input  wire        sclk_rise,
    output wire [2:0]  spi_state,
    output wire [5:0]  bit_count,
    output wire [4:0]  read_bit_offset,
    output reg         cmd_shift_en,
    output reg         cmd_end,
    output reg         data_shift_en,
    output reg         data_end,
    output reg  [1:0]  miso_sel,
    output reg         wait_cs
);
    localparam [2:0] SPI_IDLE    = 3'd0;
    localparam [2:0] SPI_CMD     = 3'd1;
    localparam [2:0] SPI_TURN    = 3'd2;
    localparam [2:0] SPI_DATA    = 3'd3;
    localparam [2:0] SPI_STATUS  = 3'd4;
    localparam [2:0] SPI_WAIT_CS = 3'd5;

    reg [2:0] state;
    reg [2:0] next_state;
    reg [5:0] bit_counter;
    reg [5:0] next_bit_counter;

    wire [5:0] raw_bit_offset;
    assign raw_bit_offset  = 6'd47 - bit_counter;
    assign read_bit_offset = raw_bit_offset[4:0];

    assign spi_state = state;
    assign bit_count = bit_counter;

    // -------------------------------------------------------------------------
    // Khối 1: Cập nhật trạng thái và bộ đếm (Sequential State Register)
    // -------------------------------------------------------------------------
    always @(posedge pclk or negedge presetn) begin
        if (!presetn) begin
            state       <= SPI_IDLE;
            bit_counter <= 6'd0;
        end else begin
            state       <= next_state;
            bit_counter <= next_bit_counter;
        end
    end

    // -------------------------------------------------------------------------
    // Khối 2: Logic chuyển trạng thái (Combinational Next-State Logic)
    // -------------------------------------------------------------------------
    always @* begin
        next_state       = state;
        next_bit_counter = bit_counter;

        if (cs_sync) begin
            next_state       = SPI_IDLE;
            next_bit_counter = 6'd0;
        end else begin
            case (state)
                SPI_IDLE: begin
                    next_state = SPI_CMD;
                    if (sclk_rise) begin
                        next_bit_counter = 6'd1;
                    end else begin
                        next_bit_counter = 6'd0;
                    end
                end

                SPI_CMD: begin
                    if (sclk_rise) begin
                        next_bit_counter = bit_counter + 6'd1;
                        if (bit_counter == 6'd7) begin
                            next_state = SPI_TURN;
                        end
                    end
                end

                SPI_TURN: begin
                    if (sclk_rise) begin
                        next_bit_counter = bit_counter + 6'd1;
                        if (bit_counter == 6'd15) begin
                            next_state = SPI_DATA;
                        end
                    end
                end

                SPI_DATA: begin
                    if (sclk_rise) begin
                        next_bit_counter = bit_counter + 6'd1;
                        if (bit_counter == 6'd47) begin
                            next_state = SPI_STATUS;
                        end
                    end
                end

                SPI_STATUS: begin
                    if (sclk_rise) begin
                        if (bit_counter < 6'd55) begin
                            next_bit_counter = bit_counter + 6'd1;
                        end
                        if (bit_counter == 6'd55) begin
                            next_state = SPI_WAIT_CS;
                        end
                    end
                end

                SPI_WAIT_CS: begin
                    next_state = SPI_WAIT_CS;
                end

                default: begin
                    next_state = SPI_IDLE;
                end
            endcase
        end
    end

    // -------------------------------------------------------------------------
    // Khối 3: Tín hiệu điều khiển cho Datapath & MISO (Output Logic theo case)
    // -------------------------------------------------------------------------
    always @* begin
        // Gán giá trị mặc định cho toàn bộ biến tổ hợp -> TRIỆT TIÊU LATCH 100%
        cmd_shift_en  = 1'b0;
        cmd_end       = 1'b0;
        data_shift_en = 1'b0;
        data_end      = 1'b0;
        miso_sel      = 2'b00;
        wait_cs       = 1'b0;

        if (!cs_sync) begin
            case (state)
                SPI_IDLE: begin
                    cmd_shift_en = sclk_rise;
                end

                SPI_CMD: begin
                    cmd_shift_en = sclk_rise;
                    cmd_end      = sclk_rise && (bit_counter == 6'd7);
                end

                SPI_TURN: begin
                    // Giữ nguyên giá trị mặc định (0)
                end

                SPI_DATA: begin
                    data_shift_en = sclk_rise;
                    data_end      = sclk_rise && (bit_counter == 6'd47);
                    miso_sel      = 2'b01; // Chọn đọc dữ liệu (read_data)
                end

                SPI_STATUS: begin
                    if (bit_counter == 6'd54) begin
                        miso_sel = 2'b10; // Chọn cờ lỗi lệnh (cmd_error)
                    end else if (bit_counter == 6'd55) begin
                        miso_sel = 2'b11; // Chọn cờ lỗi APB (apb_error)
                    end else begin
                        miso_sel = 2'b00;
                    end
                end

                SPI_WAIT_CS: begin
                    wait_cs  = 1'b1;
                    miso_sel = 2'b00;
                end

                default: begin
                    // Giữ nguyên giá trị mặc định (0)
                end
            endcase
        end
    end

endmodule
