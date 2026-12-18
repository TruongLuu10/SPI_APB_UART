// =============================================================================
// Module: spi_datapath
// Description: SPI mode-0 datapath containing synchronizers, MOSI shifters,
//              MISO multiplexer, and APB4 master interface. Controlled by spi_fsm.
//              APB Master uses direct registered outputs (no FSM localparam).
// =============================================================================

module spi_datapath (
    input  wire        pclk,
    input  wire        presetn,
    input  wire        spi_cs_n,
    input  wire        spi_sclk,
    input  wire        spi_mosi,
    output wire        spi_miso,

    // Control signals from FSM
    input  wire        cmd_shift_en,
    input  wire        cmd_end,
    input  wire        data_shift_en,
    input  wire        data_end,
    input  wire [1:0]  miso_sel,
    input  wire [4:0]  read_bit_offset,
    input  wire        wait_cs,

    // Status to FSM
    output wire        cs_sync,
    output wire        sclk_rise,

    // APB Master interface (Direct Registered Outputs)
    output reg         psel,
    output reg         penable,
    output reg         pwrite,
    output reg  [11:0] paddr,
    output reg  [3:0]  pstrb,
    output reg  [31:0] pwdata,
    input  wire        pready,
    input  wire        pslverr,
    input  wire [31:0] prdata
);
    // -------------------------------------------------------------------------
    // SPI Input Synchronizers and Edge Detection
    // -------------------------------------------------------------------------
    reg cs_meta;
    reg cs_sync_reg;
    reg sclk_meta;
    reg sclk_sync;
    reg mosi_meta;
    reg mosi_sync;
    reg cs_prev;
    reg sclk_prev;

    wire cs_fall;
    wire sclk_rise_comb;
    wire sclk_fall_comb;

    assign cs_fall        = cs_prev && !cs_sync_reg;
    assign sclk_rise_comb = !sclk_prev && sclk_sync;
    assign sclk_fall_comb = sclk_prev && !sclk_sync;

    assign cs_sync   = cs_sync_reg;
    assign sclk_rise = sclk_rise_comb;

    always @(posedge pclk or negedge presetn) begin
        if (!presetn) begin
            cs_meta     <= 1'b1;
            cs_sync_reg <= 1'b1;
            cs_prev     <= 1'b1;
            sclk_meta   <= 1'b0;
            sclk_sync   <= 1'b0;
            sclk_prev   <= 1'b0;
            mosi_meta   <= 1'b0;
            mosi_sync   <= 1'b0;
        end else begin
            cs_meta     <= spi_cs_n;
            cs_sync_reg <= cs_meta;
            cs_prev     <= cs_sync_reg;
            sclk_meta   <= spi_sclk;
            sclk_sync   <= sclk_meta;
            sclk_prev   <= sclk_sync;
            mosi_meta   <= spi_mosi;
            mosi_sync   <= mosi_meta;
        end
    end

    // -------------------------------------------------------------------------
    // Shift Registers and Command Latch (Controlled entirely by FSM)
    // -------------------------------------------------------------------------
    reg [6:0]  command_shift;
    reg        command_write;
    reg [3:0]  command_index;
    reg [31:0] write_shift;
    reg        cmd_error;
    reg        read_req;
    reg        write_req;

    wire [7:0] command_next;
    assign command_next = {command_shift[6:0], mosi_sync};

    always @(posedge pclk or negedge presetn) begin
        if (!presetn) begin
            command_shift <= 7'd0;
            {command_write, command_index} <= 5'd0;
            write_shift   <= 32'd0;
            cmd_error     <= 1'b0;
            read_req      <= 1'b0;
            write_req     <= 1'b0;
        end else begin
            read_req  <= 1'b0;
            write_req <= 1'b0;

            if (cs_sync_reg) begin
                command_shift <= 7'd0;
                {command_write, command_index} <= 5'd0;
                write_shift   <= 32'd0;
                cmd_error     <= 1'b0;
            end else begin
                if (cmd_shift_en) begin
                    command_shift <= command_next[6:0];
                end

                if (cmd_end) begin
                    {command_write, command_index} <= {command_next[7], command_next[3:0]};
                    cmd_error <= |command_next[6:4];
                    if (!(|command_next[6:4]) && !command_next[7]) begin
                        read_req <= 1'b1;
                    end
                end

                if (data_shift_en) begin
                    write_shift <= {write_shift[30:0], mosi_sync};
                end

                if (data_end) begin
                    if (!cmd_error && command_write) begin
                        write_req <= 1'b1;
                    end
                end
            end
        end
    end

    // -------------------------------------------------------------------------
    // APB Master Controller (Direct Registered Outputs - No FSM localparam)
    // -------------------------------------------------------------------------
    reg [31:0] read_data;
    reg        apb_error;

    always @(posedge pclk or negedge presetn) begin
        if (!presetn) begin
            psel      <= 1'b0;
            penable   <= 1'b0;
            paddr     <= 12'd0;
            pwrite    <= 1'b0;
            pstrb     <= 4'd0;
            pwdata    <= 32'd0;
            read_data <= 32'd0;
            apb_error <= 1'b0;
        end else begin
            if (!psel) begin
                if (read_req || write_req) begin
                    psel      <= 1'b1;
                    penable   <= 1'b0;
                    paddr     <= {6'd0, command_index, 2'b00};
                    pwrite    <= write_req;
                    pstrb     <= write_req ? 4'hF : 4'h0;
                    pwdata    <= write_req ? write_shift : 32'd0;
                end
            end else if (!penable) begin
                penable <= 1'b1;
            end else if (pready) begin
                psel    <= 1'b0;
                penable <= 1'b0;
                if (!pwrite) begin
                    read_data <= prdata;
                end
                apb_error <= pslverr;
            end

            if (cs_fall) begin
                read_data <= 32'd0;
                apb_error <= 1'b0;
            end
        end
    end

    // -------------------------------------------------------------------------
    // SPI MISO Response Path (Controlled by miso_sel from FSM)
    // -------------------------------------------------------------------------
    reg miso;

    always @(posedge pclk or negedge presetn) begin
        if (!presetn) begin
            miso <= 1'b0;
        end else if (cs_sync_reg || wait_cs) begin
            miso <= 1'b0;
        end else if (sclk_fall_comb) begin
            case (miso_sel)
                2'b01: begin
                    if (!command_write && !cmd_error) begin
                        miso <= read_data[read_bit_offset];
                    end else begin
                        miso <= 1'b0;
                    end
                end

                2'b10: begin
                    miso <= cmd_error;
                end

                2'b11: begin
                    miso <= apb_error;
                end

                default: begin
                    miso <= 1'b0;
                end
            endcase
        end
    end

    assign spi_miso = (!spi_cs_n && presetn) ? miso : 1'b0;

endmodule
