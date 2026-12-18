module apb_regs (
    input  wire        pclk,
    input  wire        presetn,
    input  wire        psel,
    input  wire        penable,
    input  wire        pwrite,
    input  wire [11:0] paddr,
    input  wire [3:0]  pstrb,
    input  wire [31:0] pwdata,
    output wire        pready,
    output wire        pslverr,
    output reg  [31:0] prdata,
    output wire [7:0]  tx_data,
    output reg         start_tx,
    input  wire        tx_done,
    input  wire [7:0]  rx_data_in,
    input  wire        rx_valid,
    input  wire        rx_busy,
    input  wire        rx_start_pending,
    input  wire        parity_err_in,
    input  wire        frame_err_in,
    output wire [1:0]  data_bits,
    output wire        stop_bits,
    output wire        parity_en,
    output wire        parity_type,
    output wire        tx_dis,
    output wire        rx_dis,
    output wire [11:0] div_int,
    output wire [3:0]  div_frac,
    output reg         rx_done,
    output reg         parity_err,
    output reg         frame_err,
    output reg         overrun,
    output wire        rts_n,
    output reg         irq,
    output wire        soft_rst,
    output reg         peripheral_rst_n
);

    localparam [11:0]
        ADDR_TXDATA = 12'h000,
        ADDR_RXDATA = 12'h004,
        ADDR_CFG    = 12'h008,
        ADDR_CTRL   = 12'h00C,
        ADDR_STAT   = 12'h010,
        ADDR_BAUD   = 12'h014,
        ADDR_IER    = 12'h018;

    reg [7:0]  r_txdata;
    reg [7:0]  r_rxdata;
    reg [6:0]  r_cfg;
    reg [15:0] r_baud;
    reg [2:0]  r_ier;
    reg        tx_launch_pending;
    reg [1:0]  soft_rst_cnt;
    reg        reset_release_hold;

    assign pready      = 1'b1;
    assign tx_data     = r_txdata;
    assign data_bits   = r_cfg[1:0];
    assign stop_bits   = r_cfg[2];
    assign parity_en   = r_cfg[3];
    assign parity_type = r_cfg[4];
    assign tx_dis      = r_cfg[5];
    assign rx_dis      = r_cfg[6];
    assign div_int     = r_baud[11:0];
    assign div_frac    = r_baud[15:12];
    assign soft_rst    = (soft_rst_cnt != 2'd0);
    assign rts_n       = (!presetn) || reset_release_hold || soft_rst || r_cfg[6] || rx_done;

    // All writable fields fit in the low two APB byte lanes.
    wire [17:0] unused_upper_lanes = {pstrb[3:2], pwdata[31:16]};
    wire tx_busy            = !tx_done || tx_launch_pending;
    wire apb_access         = presetn && psel && penable;
    wire valid_aligned_addr = (paddr[1:0] == 2'b00) && (paddr <= ADDR_IER);
    wire soft_rst_req       = apb_access && pwrite && (paddr == ADDR_CTRL) && pstrb[1] && pwdata[8];
    wire rxdata_read_fire   = apb_access && !pwrite && (paddr == ADDR_RXDATA);

    wire [11:0] new_div_int = {
        pstrb[1] ? pwdata[11:8] : r_baud[11:8],
        pstrb[0] ? pwdata[7:0]  : r_baud[7:0]
    };

    wire err_e1 = !valid_aligned_addr;
    wire err_e2 = pwrite && ((paddr == ADDR_RXDATA) || (paddr == ADDR_STAT));
    // TXDATA and CTRL.start_tx are both in byte 0. Upper-only writes are no-ops.
    wire err_e3 = pwrite && tx_busy && pstrb[0] &&
                  ((paddr == ADDR_TXDATA) || ((paddr == ADDR_CTRL) && pwdata[0]));
    wire err_e4 = pwrite && (tx_busy || rx_busy || rx_start_pending) &&
                  (((paddr == ADDR_CFG) && pstrb[0]) || ((paddr == ADDR_BAUD) && (|pstrb[1:0])));
    wire err_e5 = pwrite && (paddr == ADDR_BAUD) && (|pstrb[1:0]) && (new_div_int == 12'd0);

    assign pslverr = apb_access && !soft_rst_req && !soft_rst &&
                     (err_e1 || err_e2 || err_e3 || err_e4 || err_e5);

    always @(*) begin
        prdata = 32'd0;
        if (apb_access && !pwrite) begin
            case (paddr)
                ADDR_TXDATA: prdata = {24'd0, r_txdata};
                ADDR_RXDATA: prdata = {24'd0, r_rxdata};
                ADDR_CFG:    prdata = {25'd0, r_cfg};
                ADDR_STAT:   prdata = {24'd0, overrun, frame_err, r_cfg[6], r_cfg[5], rx_busy, parity_err, rx_done, tx_done};
                ADDR_BAUD:   prdata = {16'd0, r_baud};
                ADDR_IER:    prdata = {29'd0, r_ier};
                default:     prdata = 32'd0;
            endcase
        end
    end

    always @(posedge pclk or negedge presetn) begin
        if (!presetn) begin
            reset_release_hold <= 1'b1;
            soft_rst_cnt       <= 2'd0;
            peripheral_rst_n   <= 1'b0;
            r_txdata           <= 8'h00;
            r_rxdata           <= 8'h00;
            r_cfg              <= 7'h00;
            r_baud             <= 16'h900D;
            r_ier              <= 3'b000;
            rx_done            <= 1'b0;
            parity_err         <= 1'b0;
            frame_err          <= 1'b0;
            overrun            <= 1'b0;
            start_tx           <= 1'b0;
            tx_launch_pending  <= 1'b0;
            irq                <= 1'b0;
        end else begin
            reset_release_hold <= 1'b0;
            // Registered reset output: no combinational decode or AND gate
            // drives peripheral asynchronous reset pins. Match the next
            // soft_rst_cnt state (00 -> 11 -> 01 -> 00), including ignored
            // requests while a soft reset is already active.
            peripheral_rst_n <= soft_rst ? ~soft_rst_cnt[1] : ~soft_rst_req;
            if (soft_rst || soft_rst_req) begin
                soft_rst_cnt      <= soft_rst ? {1'b0, soft_rst_cnt[1]} : 2'b11;
                r_txdata          <= 8'h00;
                r_rxdata          <= 8'h00;
                r_cfg             <= 7'h00;
                r_baud            <= 16'h900D;
                r_ier             <= 3'b000;
                rx_done           <= 1'b0;
                parity_err        <= 1'b0;
                frame_err         <= 1'b0;
                overrun           <= 1'b0;
                start_tx          <= 1'b0;
                tx_launch_pending <= 1'b0;
                irq               <= 1'b0;
            end else begin
                start_tx <= 1'b0;
                if (!tx_done)
                    tx_launch_pending <= 1'b0;

                if (rx_valid && (rxdata_read_fire || !rx_done)) begin
                    r_rxdata   <= rx_data_in;
                    rx_done    <= 1'b1;
                    parity_err <= parity_err_in;
                    frame_err  <= frame_err_in;
                    if (rxdata_read_fire)
                        overrun <= 1'b0;
                end else if (rxdata_read_fire) begin
                    rx_done    <= 1'b0;
                    parity_err <= 1'b0;
                    frame_err  <= 1'b0;
                    overrun    <= 1'b0;
                end else if (rx_valid) begin
                    overrun <= 1'b1;
                end

                if (apb_access && pwrite && !pslverr) begin
                    case (paddr)
                        ADDR_TXDATA: if (pstrb[0]) r_txdata <= pwdata[7:0];
                        ADDR_CFG:    if (pstrb[0]) r_cfg    <= pwdata[6:0];
                        ADDR_CTRL: begin
                            if (pstrb[0] && pwdata[0] && !tx_busy && !r_cfg[5]) begin
                                start_tx          <= 1'b1;
                                tx_launch_pending <= 1'b1;
                            end
                        end
                        ADDR_BAUD: begin
                            if (pstrb[0]) r_baud[7:0]  <= pwdata[7:0];
                            if (pstrb[1]) r_baud[15:8] <= pwdata[15:8];
                        end
                        ADDR_IER:    if (pstrb[0]) r_ier <= pwdata[2:0];
                        default: begin end
                    endcase
                end

                irq <= (r_ier[0] & tx_done) |
                       (r_ier[1] & rx_done) |
                       (r_ier[2] & (parity_err | frame_err | overrun));
            end
        end
    end

endmodule
