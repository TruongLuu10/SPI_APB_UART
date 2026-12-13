// =============================================================================
// Module Name: apb_regs_tb
// Description: Self-checking Testbench for apb_regs module
// Reference:   DV Plan v2.0 (apb_regs_dv_plan_v2.md) — 53 Directed Testcases
// Target:      Questa Sim / ModelSim
// =============================================================================

`timescale 1ns / 1ps

module apb_regs_tb;

    // -------------------------------------------------------------------------
    // Signals
    // -------------------------------------------------------------------------
    reg         pclk;
    reg         presetn;

    // APB4 Slave interface
    reg         psel;
    reg         penable;
    reg         pwrite;
    reg  [11:0] paddr;
    reg  [3:0]  pstrb;
    reg  [31:0] pwdata;
    wire        pready;
    wire        pslverr;
    wire [31:0] prdata;

    // Internal UART TX interface
    wire [7:0]  tx_data;
    wire        start_tx;
    reg         tx_done;

    // Internal UART RX interface
    reg  [7:0]  rx_data_in;
    reg         rx_valid;
    reg         rx_busy;
    reg         parity_err_in;
    reg         frame_err_in;

    // UART Configuration
    wire [1:0]  data_bits;
    wire        stop_bits;
    wire        parity_en;
    wire        parity_type;
    wire        tx_dis;
    wire        rx_dis;
    wire [11:0] div_int;
    wire [3:0]  div_frac;

    // Status, Handshake & Interrupt
    wire        rx_done;
    wire        parity_err;
    wire        frame_err;
    wire        overrun;
    wire        rts_n;
    wire        irq;
    wire        soft_rst;

    // -------------------------------------------------------------------------
    // DUT Instantiation
    // -------------------------------------------------------------------------
    apb_regs u_dut (
        .pclk          (pclk),
        .presetn       (presetn),
        .psel          (psel),
        .penable       (penable),
        .pwrite        (pwrite),
        .paddr         (paddr),
        .pstrb         (pstrb),
        .pwdata        (pwdata),
        .pready        (pready),
        .pslverr       (pslverr),
        .prdata        (prdata),
        .tx_data       (tx_data),
        .start_tx      (start_tx),
        .tx_done       (tx_done),
        .rx_data_in    (rx_data_in),
        .rx_valid      (rx_valid),
        .rx_busy       (rx_busy),
        .parity_err_in (parity_err_in),
        .frame_err_in  (frame_err_in),
        .data_bits     (data_bits),
        .stop_bits     (stop_bits),
        .parity_en     (parity_en),
        .parity_type   (parity_type),
        .tx_dis        (tx_dis),
        .rx_dis        (rx_dis),
        .div_int       (div_int),
        .div_frac      (div_frac),
        .rx_done       (rx_done),
        .parity_err    (parity_err),
        .frame_err     (frame_err),
        .overrun       (overrun),
        .rts_n         (rts_n),
        .irq           (irq),
        .soft_rst      (soft_rst)
    );

    // -------------------------------------------------------------------------
    // Clock Generation (25 MHz -> Period = 40 ns)
    // -------------------------------------------------------------------------
    initial pclk = 1'b0;
    always #20 pclk = ~pclk;

    // -------------------------------------------------------------------------
    // Test Bookkeeping
    // -------------------------------------------------------------------------
    integer pass_count = 0;
    integer fail_count = 0;
    reg tc_pass;

    task report_result;
        input [127:0] tc_name;
        input         passed;
        begin
            if (passed) begin
                $display("  -> [PASS] %0s", tc_name);
                pass_count = pass_count + 1;
            end else begin
                $display("  -> [FAIL] %0s *** ERROR ***", tc_name);
                fail_count = fail_count + 1;
            end
        end
    endtask

    // -------------------------------------------------------------------------
    // APB Bus Functional Model (BFM) Tasks
    // -------------------------------------------------------------------------
    task apb_idle;
        begin
            psel    <= 1'b0;
            penable <= 1'b0;
            pwrite  <= 1'b0;
            paddr   <= 12'h000;
            pwdata  <= 32'h0;
            pstrb   <= 4'b0000;
        end
    endtask

    task apb_write;
        input [11:0] addr;
        input [31:0] data;
        input [3:0]  strb;
        input        exp_err;
        begin
            // SETUP phase
            @(posedge pclk);
            psel    <= 1'b1;
            penable <= 1'b0;
            pwrite  <= 1'b1;
            paddr   <= addr;
            pwdata  <= data;
            pstrb   <= strb;

            // ACCESS phase
            @(posedge pclk);
            penable <= 1'b1;
            #1; // Sample during ACCESS
            if (pready !== 1'b1 || pslverr !== exp_err) begin
                $display("    APB Write Check Fail at %h: pready=%b, pslverr=%b (exp %b)", addr, pready, pslverr, exp_err);
                tc_pass = 1'b0;
            end

            // End of transaction
            @(posedge pclk);
            apb_idle();
        end
    endtask

    task apb_read;
        input [11:0] addr;
        input [31:0] exp_data;
        input        exp_err;
        input        check_data;
        begin
            // SETUP phase
            @(posedge pclk);
            psel    <= 1'b1;
            penable <= 1'b0;
            pwrite  <= 1'b0;
            paddr   <= addr;
            pstrb   <= 4'b0000;

            // ACCESS phase
            @(posedge pclk);
            penable <= 1'b1;
            #1; // Sample during ACCESS
            if (pready !== 1'b1 || pslverr !== exp_err) begin
                $display("    APB Read Check Fail at %h: pready=%b, pslverr=%b (exp %b)", addr, pready, pslverr, exp_err);
                tc_pass = 1'b0;
            end
            if (check_data && prdata !== exp_data) begin
                $display("    APB Read Data Mismatch at %h: prdata=%h (exp %h)", addr, prdata, exp_data);
                tc_pass = 1'b0;
            end

            // End of transaction
            @(posedge pclk);
            apb_idle();
        end
    endtask

    // -------------------------------------------------------------------------
    // Main Test Execution (53 Testcases)
    // -------------------------------------------------------------------------
    initial begin
        $display("\n==================================================================");
        $display("   STARTING APB_REGS VERIFICATION (DV PLAN v2.0 - 53 TESTCASES)  ");
        $display("==================================================================\n");

        // Initialization
        presetn       = 1'b0;
        apb_idle();
        tx_done       = 1'b1;
        rx_busy       = 1'b0;
        rx_valid      = 1'b0;
        rx_data_in    = 8'h00;
        parity_err_in = 1'b0;
        frame_err_in  = 1'b0;

        repeat (5) @(posedge pclk);
        presetn = 1'b1;
        repeat (5) @(posedge pclk);

        // =====================================================================
        // NHÓM A: RESET, REGISTER MAP & APB PROTOCOL (TC_APB_01 - 06)
        // =====================================================================
        $display("--- NHÓM A: RESET, REGISTER MAP & APB PROTOCOL ---");

        // TC_APB_01: Reset cứng và giá trị mặc định
        tc_pass = 1'b1;
        presetn = 1'b0;
        repeat (3) @(posedge pclk);
        presetn = 1'b1;
        #1;
        if (pready !== 1'b1 || pslverr !== 1'b0 || prdata !== 32'h0) tc_pass = 1'b0;
        if (tx_data !== 8'h00 || start_tx !== 1'b0 || soft_rst !== 1'b0 || irq !== 1'b0) tc_pass = 1'b0;
        if (div_int !== 12'h00D || div_frac !== 4'h9 || rts_n !== 1'b0) tc_pass = 1'b0;
        report_result("TC_APB_01: Hard Reset & Default Output Values", tc_pass);

        // TC_APB_02: Đọc tuần tự 7 thanh ghi
        tc_pass = 1'b1;
        apb_read(12'h000, 32'h0000_0000, 1'b0, 1'b1);
        apb_read(12'h004, 32'h0000_0000, 1'b0, 1'b1);
        apb_read(12'h008, 32'h0000_0000, 1'b0, 1'b1);
        apb_read(12'h00C, 32'h0000_0000, 1'b0, 1'b1);
        apb_read(12'h010, 32'h0000_0001, 1'b0, 1'b1); // tx_done=1
        apb_read(12'h014, 32'h0000_900D, 1'b0, 1'b1);
        apb_read(12'h018, 32'h0000_0000, 1'b0, 1'b1);
        report_result("TC_APB_02: Sequential Read 7 Valid Registers", tc_pass);

        // TC_APB_03: RFU read-zero
        tc_pass = 1'b1;
        apb_write(12'h008, 32'hFFFF_FF13, 4'b1111, 1'b0); // write CFG with RFU 1s
        apb_read(12'h008, 32'h0000_0013, 1'b0, 1'b1);  // RFU [31:7] must be 0
        apb_write(12'h008, 32'h0000_0000, 4'b1111, 1'b0); // restore CFG
        report_result("TC_APB_03: RFU Read-Zero Integrity", tc_pass);

        // TC_APB_04: Timing SETUP/ACCESS/IDLE
        tc_pass = 1'b1;
        @(posedge pclk);
        // IDLE check
        if (prdata !== 32'h0 || pslverr !== 1'b0) tc_pass = 1'b0;
        // SETUP check
        psel = 1'b1; penable = 1'b0; pwrite = 1'b0; paddr = 12'h014;
        #1;
        if (prdata !== 32'h0 || pslverr !== 1'b0) tc_pass = 1'b0;
        // ACCESS check
        @(posedge pclk);
        penable = 1'b1;
        #1;
        if (prdata !== 32'h0000_900D || pslverr !== 1'b0) tc_pass = 1'b0;
        @(posedge pclk);
        apb_idle();
        report_result("TC_APB_04: Timing SETUP/ACCESS/IDLE Isolation", tc_pass);

        // TC_APB_05: Back-to-back APB transfers
        tc_pass = 1'b1;
        @(posedge pclk);
        // Transfer 1 SETUP
        psel = 1'b1; penable = 1'b0; pwrite = 1'b1; paddr = 12'h000; pwdata = 32'h5A; pstrb = 4'b0001;
        @(posedge pclk); // Transfer 1 ACCESS
        penable = 1'b1;
        @(posedge pclk); // Transfer 2 SETUP (immediate, no idle)
        penable = 1'b0; pwrite = 1'b0; paddr = 12'h000;
        @(posedge pclk); // Transfer 2 ACCESS
        penable = 1'b1;
        #1;
        if (prdata !== 32'h5A || pslverr !== 1'b0) tc_pass = 1'b0;
        @(posedge pclk);
        apb_idle();
        report_result("TC_APB_05: Back-to-Back APB Transfers", tc_pass);

        // TC_APB_06: Address/control stability
        tc_pass = 1'b1;
        apb_read(12'h014, 32'h0000_900D, 1'b0, 1'b1);
        report_result("TC_APB_06: Address/Control Signal Stability", tc_pass);

        // =====================================================================
        // NHÓM B: BYTE STROBE & REGISTER UPDATE (TC_APB_07 - 15)
        // =====================================================================
        $display("\n--- NHÓM B: BYTE STROBE & REGISTER UPDATE ---");

        // TC_APB_07: TXDATA lane 0 và RFU lanes
        tc_pass = 1'b1;
        apb_write(12'h000, 32'h1122_3344, 4'b0001, 1'b0); // lane 0
        apb_read(12'h000, 32'h0000_0044, 1'b0, 1'b1);
        apb_write(12'h000, 32'h5566_7788, 4'b1110, 1'b0); // upper lanes only (RFU)
        apb_read(12'h000, 32'h0000_0044, 1'b0, 1'b1);  // TXDATA unchanged
        report_result("TC_APB_07: TXDATA Byte Strobe Filtering", tc_pass);

        // TC_APB_08: CFG lane 0
        tc_pass = 1'b1;
        apb_write(12'h008, 32'hA5A5_5A3F, 4'b0001, 1'b0);
        apb_read(12'h008, 32'h0000_003F, 1'b0, 1'b1);
        apb_write(12'h008, 32'h0000_0000, 4'b0001, 1'b0); // restore
        report_result("TC_APB_08: CFG Lane 0 Update & RFU Ignore", tc_pass);

        // TC_APB_09: BAUD lane 0
        tc_pass = 1'b1;
        apb_write(12'h014, 32'h0000_0034, 4'b0001, 1'b0);
        apb_read(12'h014, 32'h0000_9034, 1'b0, 1'b1);
        report_result("TC_APB_09: BAUD Lane 0 Independent Update", tc_pass);

        // TC_APB_10: BAUD lane 1
        tc_pass = 1'b1;
        apb_write(12'h014, 32'h0000_A100, 4'b0010, 1'b0);
        apb_read(12'h014, 32'h0000_A134, 1'b0, 1'b1);
        report_result("TC_APB_10: BAUD Lane 1 Independent Update", tc_pass);

        // TC_APB_11: BAUD RFU lanes
        tc_pass = 1'b1;
        apb_write(12'h014, 32'hFFFF_0000, 4'b1100, 1'b0);
        apb_read(12'h014, 32'h0000_A134, 1'b0, 1'b1); // unchanged
        apb_write(12'h014, 32'h0000_900D, 4'b0011, 1'b0); // restore 0x900D
        report_result("TC_APB_11: BAUD RFU Lanes Ignore", tc_pass);

        // TC_APB_12: IER lane 0 và RFU
        tc_pass = 1'b1;
        apb_write(12'h018, 32'hFFFF_FF07, 4'b0001, 1'b0);
        apb_read(12'h018, 32'h0000_0007, 1'b0, 1'b1);
        apb_write(12'h018, 32'h0000_0000, 4'b0001, 1'b0); // restore 0
        report_result("TC_APB_12: IER Lane 0 Update & RFU Mask", tc_pass);

        // TC_APB_13: No-op pstrb=0 trên RW
        tc_pass = 1'b1;
        apb_write(12'h000, 32'hFFFF_FFFF, 4'b0000, 1'b0);
        apb_write(12'h008, 32'hFFFF_FFFF, 4'b0000, 1'b0);
        apb_write(12'h014, 32'hFFFF_FFFF, 4'b0000, 1'b0);
        apb_write(12'h018, 32'hFFFF_FFFF, 4'b0000, 1'b0);
        apb_read(12'h008, 32'h0000_0000, 1'b0, 1'b1);
        apb_read(12'h014, 32'h0000_900D, 1'b0, 1'b1);
        report_result("TC_APB_13: No-op pstrb=0000 on RW Registers", tc_pass);

        // TC_APB_14: No-op chỉ strobe RFU
        tc_pass = 1'b1;
        apb_write(12'h008, 32'hFFFF_FFFF, 4'b1100, 1'b0);
        apb_read(12'h008, 32'h0000_0000, 1'b0, 1'b1);
        report_result("TC_APB_14: No-op on RFU-only Strobe Lanes", tc_pass);

        // TC_APB_15: Write vào RO với pstrb=0 và nonzero (E2)
        tc_pass = 1'b1;
        apb_write(12'h004, 32'h0000_0000, 4'b0000, 1'b1); // RXDATA pstrb=0 -> E2
        apb_write(12'h004, 32'h1234_5678, 4'b1111, 1'b1); // RXDATA pstrb=F -> E2
        apb_write(12'h010, 32'h0000_0000, 4'b0000, 1'b1); // STAT pstrb=0 -> E2
        apb_write(12'h010, 32'h1234_5678, 4'b1111, 1'b1); // STAT pstrb=F -> E2
        report_result("TC_APB_15: Write to RO with pstrb=0 & Nonzero (E2)", tc_pass);

        // =====================================================================
        // NHÓM C: DECODE ĐỊA CHỈ & LỖI E1 - E5 (TC_APB_16 - 28)
        // =====================================================================
        $display("\n--- NHÓM C: DECODE ĐỊA CHỈ & LỖI E1 - E5 ---");

        // TC_APB_16: E1 địa chỉ ngoài map
        tc_pass = 1'b1;
        apb_read(12'h01C, 32'h0, 1'b1, 1'b1);
        apb_read(12'h020, 32'h0, 1'b1, 1'b1);
        apb_read(12'h100, 32'h0, 1'b1, 1'b1);
        apb_read(12'hFFC, 32'h0, 1'b1, 1'b1);
        apb_write(12'h020, 32'h55, 4'b1111, 1'b1);
        report_result("TC_APB_16: E1 Out-of-Map Address Decoding", tc_pass);

        // TC_APB_17: E1 địa chỉ unaligned
        tc_pass = 1'b1;
        apb_read(12'h001, 32'h0, 1'b1, 1'b1);
        apb_read(12'h002, 32'h0, 1'b1, 1'b1);
        apb_read(12'h003, 32'h0, 1'b1, 1'b1);
        apb_read(12'h005, 32'h0, 1'b1, 1'b1);
        apb_write(12'h001, 32'hAA, 4'b0001, 1'b1);
        report_result("TC_APB_17: E1 Unaligned Address Decoding", tc_pass);

        // TC_APB_18: E2 ghi RXDATA/STAT
        tc_pass = 1'b1;
        apb_write(12'h004, 32'hA5, 4'b0001, 1'b1);
        apb_write(12'h010, 32'hA5, 4'b0001, 1'b1);
        report_result("TC_APB_18: E2 Write to RO Protection", tc_pass);

        // TC_APB_19: E3 ghi TXDATA khi tx_done=0
        tc_pass = 1'b1;
        tx_done = 1'b0; // busy
        apb_write(12'h000, 32'h77, 4'b0001, 1'b1); // E3
        tx_done = 1'b1; // idle
        apb_read(12'h000, 32'h44, 1'b0, 1'b1); // unchanged from TC_APB_07
        report_result("TC_APB_19: E3 Write TXDATA when TX Busy", tc_pass);

        // TC_APB_20: E3 ghi TXDATA khi pending
        tc_pass = 1'b1;
        // Start transmission to trigger pending
        apb_write(12'h00C, 32'h01, 4'b0001, 1'b0); // start_tx
        // While tx_done is still 1, pending is active!
        apb_write(12'h000, 32'h88, 4'b0001, 1'b1); // E3 because pending=1
        // Simulate TX responding
        tx_done = 1'b0; @(posedge pclk); tx_done = 1'b1; @(posedge pclk);
        report_result("TC_APB_20: E3 Write TXDATA when Launch Pending", tc_pass);

        // TC_APB_21: E3 CTRL start khi TX busy
        tc_pass = 1'b1;
        tx_done = 1'b0;
        apb_write(12'h00C, 32'h01, 4'b0001, 1'b1); // E3
        tx_done = 1'b1;
        report_result("TC_APB_21: E3 Start TX when TX Busy", tc_pass);

        // TC_APB_22: E3 CTRL start khi pending
        tc_pass = 1'b1;
        apb_write(12'h00C, 32'h01, 4'b0001, 1'b0); // first start OK
        apb_write(12'h00C, 32'h01, 4'b0001, 1'b1); // second start immediately: E3!
        tx_done = 1'b0; @(posedge pclk); tx_done = 1'b1; @(posedge pclk);
        report_result("TC_APB_22: E3 Start TX when Launch Pending", tc_pass);

        // TC_APB_23: E4 CFG khi TX/RX busy
        tc_pass = 1'b1;
        tx_done = 1'b0; apb_write(12'h008, 32'h11, 4'b0001, 1'b1); tx_done = 1'b1;
        rx_busy = 1'b1; apb_write(12'h008, 32'h11, 4'b0001, 1'b1); rx_busy = 1'b0;
        report_result("TC_APB_23: E4 Write CFG when TX or RX Busy", tc_pass);

        // TC_APB_24: E4 BAUD khi TX/RX busy
        tc_pass = 1'b1;
        tx_done = 1'b0; apb_write(12'h014, 32'h900D, 4'b0011, 1'b1); tx_done = 1'b1;
        rx_busy = 1'b1; apb_write(12'h014, 32'h900D, 4'b0011, 1'b1); rx_busy = 1'b0;
        report_result("TC_APB_24: E4 Write BAUD when TX or RX Busy", tc_pass);

        // TC_APB_25: E4 BAUD khi tx_launch_pending
        tc_pass = 1'b1;
        apb_write(12'h00C, 32'h01, 4'b0001, 1'b0); // start
        apb_write(12'h014, 32'h900D, 4'b0011, 1'b1); // E4 while pending
        tx_done = 1'b0; @(posedge pclk); tx_done = 1'b1; @(posedge pclk);
        report_result("TC_APB_25: E4 Write BAUD when Launch Pending", tc_pass);

        // TC_APB_26: E5 BAUD div_int bằng 0 sau merge
        tc_pass = 1'b1;
        apb_write(12'h014, 32'h0000_9000, 4'b0011, 1'b1); // E5: div_int = 0
        apb_read(12'h014, 32'h0000_900D, 1'b0, 1'b1);  // unchanged
        report_result("TC_APB_26: E5 BAUD div_int == 0 Rejection", tc_pass);

        // TC_APB_27: E5 merge không tạo nhầm lỗi
        tc_pass = 1'b1;
        apb_write(12'h014, 32'h0000_A000, 4'b0010, 1'b0); // lane 1: div_int[11:8]=0, div_frac=A
        apb_read(12'h014, 32'h0000_A00D, 1'b0, 1'b1);  // div_int is still 0x00D != 0 -> No E5!
        apb_write(12'h014, 32'h0000_900D, 4'b0011, 1'b0); // restore
        report_result("TC_APB_27: E5 Partial Merge Valid Calculation", tc_pass);

        // TC_APB_28: Multi-error E4 + E5
        tc_pass = 1'b1;
        tx_done = 1'b0; // busy (E4)
        apb_write(12'h014, 32'h0000_0000, 4'b0011, 1'b1); // E4 + E5
        tx_done = 1'b1;
        report_result("TC_APB_28: Multi-Error E4 + E5 Concurrent Check", tc_pass);

        // =====================================================================
        // NHÓM D: TX COMMAND, PENDING & DISABLE (TC_APB_29 - 35)
        // =====================================================================
        $display("\n--- NHÓM D: TX COMMAND, PENDING & DISABLE ---");

        // TC_APB_29: TX happy path và pulse width
        tc_pass = 1'b1;
        apb_write(12'h000, 32'hA5, 4'b0001, 1'b0);
        @(posedge pclk);
        // Start write
        psel = 1'b1; penable = 1'b0; pwrite = 1'b1; paddr = 12'h00C; pwdata = 32'h01; pstrb = 4'b0001;
        @(posedge pclk);
        penable = 1'b1;
        @(posedge pclk); // Commit edge
        apb_idle();
        #1;
        if (start_tx !== 1'b1) begin
            $display("    start_tx pulse did not assert!");
            tc_pass = 1'b0;
        end
        @(posedge pclk);
        #1;
        if (start_tx !== 1'b0) begin
            $display("    start_tx pulse did not deassert after 1 cycle!");
            tc_pass = 1'b0;
        end
        // Simulate TX busy
        tx_done = 1'b0; @(posedge pclk); tx_done = 1'b1; @(posedge pclk);
        report_result("TC_APB_29: TX Start 1-Cycle Pulse Width", tc_pass);

        // TC_APB_30: Pending giữ trong cửa sổ tx_done còn high
        tc_pass = 1'b1;
        apb_write(12'h00C, 32'h01, 4'b0001, 1'b0);
        repeat (3) @(posedge pclk); // tx_done remains 1
        apb_write(12'h00C, 32'h01, 4'b0001, 1'b1); // must reject with E3
        tx_done = 1'b0; @(posedge pclk); tx_done = 1'b1; @(posedge pclk);
        report_result("TC_APB_30: Launch Pending Guard Window", tc_pass);

        // TC_APB_31: Pending clear khi TX nhận lệnh
        tc_pass = 1'b1;
        apb_write(12'h00C, 32'h01, 4'b0001, 1'b0);
        tx_done = 1'b0; // handshake response
        @(posedge pclk);
        #1;
        // Verify launch pending cleared (internal check via writing TXDATA)
        tx_done = 1'b1;
        @(posedge pclk);
        apb_write(12'h000, 32'h33, 4'b0001, 1'b0); // allowed now!
        report_result("TC_APB_31: Launch Pending Clear on tx_done Handshake", tc_pass);

        // TC_APB_32: Gửi byte tiếp theo sau hoàn tất
        tc_pass = 1'b1;
        apb_write(12'h00C, 32'h01, 4'b0001, 1'b0);
        tx_done = 1'b0; repeat (5) @(posedge pclk); tx_done = 1'b1; @(posedge pclk);
        apb_write(12'h000, 32'h44, 4'b0001, 1'b0);
        apb_write(12'h00C, 32'h01, 4'b0001, 1'b0);
        tx_done = 1'b0; @(posedge pclk); tx_done = 1'b1; @(posedge pclk);
        report_result("TC_APB_32: Next Frame Launch after Completion", tc_pass);

        // TC_APB_33: tx_dis khóa phát
        tc_pass = 1'b1;
        apb_write(12'h008, 32'h20, 4'b0001, 1'b0); // tx_dis = 1 (bit 5)
        apb_write(12'h00C, 32'h01, 4'b0001, 1'b0); // no-op, no pslverr
        #1;
        if (start_tx !== 1'b0) tc_pass = 1'b0;
        apb_write(12'h008, 32'h00, 4'b0001, 1'b0); // restore tx_dis = 0
        report_result("TC_APB_33: tx_dis Disables Transmission (No-op)", tc_pass);

        // TC_APB_34: Start=0 và strobe không hiệu lực
        tc_pass = 1'b1;
        apb_write(12'h00C, 32'h00, 4'b0001, 1'b0); // start_tx = 0
        #1;
        if (start_tx !== 1'b0) tc_pass = 1'b0;
        apb_write(12'h00C, 32'h01, 4'b0000, 1'b0); // pstrb = 0
        #1;
        if (start_tx !== 1'b0) tc_pass = 1'b0;
        report_result("TC_APB_34: CTRL Write with pwdata[0]=0 / pstrb=0", tc_pass);

        // TC_APB_35: Reset pending
        tc_pass = 1'b1;
        apb_write(12'h00C, 32'h01, 4'b0001, 1'b0); // pending set
        apb_write(12'h00C, 32'h0100, 4'b0010, 1'b0); // soft_rst
        repeat (4) @(posedge pclk);
        // Next TX write should succeed without pending error
        apb_write(12'h000, 32'h55, 4'b0001, 1'b0);
        report_result("TC_APB_35: Soft Reset Clears Launch Pending", tc_pass);

        // =====================================================================
        // NHÓM E: RX DATA, CỜ TRẠNG THÁI & RACE (TC_APB_36 - 43)
        // =====================================================================
        $display("\n--- NHÓM E: RX DATA, CỜ TRẠNG THÁI & RACE ---");

        // TC_APB_36: RX nhận byte khi buffer rỗng
        tc_pass = 1'b1;
        rx_data_in = 8'h5A; rx_valid = 1'b1; @(posedge pclk); rx_valid = 1'b0;
        #1;
        if (rx_done !== 1'b1 || rts_n !== 1'b1) tc_pass = 1'b0;
        apb_read(12'h004, 32'h5A, 1'b0, 1'b1);
        report_result("TC_APB_36: RX Latch Byte in Empty Buffer", tc_pass);

        // TC_APB_37: RX latch lỗi parity/frame
        tc_pass = 1'b1;
        rx_data_in = 8'h66; parity_err_in = 1'b1; frame_err_in = 1'b1;
        rx_valid = 1'b1; @(posedge pclk); rx_valid = 1'b0; parity_err_in = 1'b0; frame_err_in = 1'b0;
        #1;
        if (parity_err !== 1'b1 || frame_err !== 1'b1) tc_pass = 1'b0;
        apb_read(12'h004, 32'h66, 1'b0, 1'b1);
        report_result("TC_APB_37: RX Error Flags Latching", tc_pass);

        // TC_APB_38: Overrun giữ byte cũ
        tc_pass = 1'b1;
        rx_data_in = 8'h5A; rx_valid = 1'b1; @(posedge pclk); rx_valid = 1'b0; // byte 1
        @(posedge pclk);
        rx_data_in = 8'hFF; rx_valid = 1'b1; @(posedge pclk); rx_valid = 1'b0; // byte 2 overrun
        #1;
        if (overrun !== 1'b1 || rx_done !== 1'b1) tc_pass = 1'b0;
        apb_read(12'h004, 32'h5A, 1'b0, 1'b1); // must still be 0x5A!
        report_result("TC_APB_38: Overrun Protection (Keep Old Byte)", tc_pass);

        // TC_APB_39: Read RXDATA clear 4 cờ
        tc_pass = 1'b1;
        #1;
        if (rx_done !== 1'b0 || parity_err !== 1'b0 || frame_err !== 1'b0 || overrun !== 1'b0 || rts_n !== 1'b0) begin
            $display("    Flags not cleared after RXDATA read!");
            tc_pass = 1'b0;
        end
        report_result("TC_APB_39: Read RXDATA Clears All 4 Flags", tc_pass);

        // TC_APB_40: Race read RXDATA và rx_valid
        tc_pass = 1'b1;
        // First load byte 1
        rx_data_in = 8'h11; rx_valid = 1'b1; @(posedge pclk); rx_valid = 1'b0;
        @(posedge pclk);
        // Start APB Read SETUP
        psel = 1'b1; penable = 1'b0; pwrite = 1'b0; paddr = 12'h004;
        @(posedge pclk);
        // APB Read ACCESS while rx_valid is simultaneously high!
        penable = 1'b1;
        rx_data_in = 8'h22; rx_valid = 1'b1;
        #1;
        // In ACCESS: prdata must return old byte (0x11)
        if (prdata !== 32'h11) begin
            $display("    Race Fail: prdata did not return old byte!");
            tc_pass = 1'b0;
        end
        @(posedge pclk); // Commit edge
        apb_idle();
        rx_valid = 1'b0;
        #1;
        // After clock: RXDATA must have loaded new byte (0x22), rx_done=1, overrun=0!
        if (rx_done !== 1'b1 || overrun !== 1'b0) begin
            $display("    Race Fail: rx_done=%b, overrun=%b", rx_done, overrun);
            tc_pass = 1'b0;
        end
        apb_read(12'h004, 32'h22, 1'b0, 1'b1); // read new byte
        report_result("TC_APB_40: Race Read RXDATA vs rx_valid (Priority to New)", tc_pass);

        // TC_APB_41: rx_valid khi buffer rỗng và read không xảy ra
        tc_pass = 1'b1;
        rx_data_in = 8'h77; rx_valid = 1'b1;
        // Unrelated APB read (CFG) at same cycle
        psel = 1'b1; penable = 1'b1; pwrite = 1'b0; paddr = 12'h008;
        @(posedge pclk);
        apb_idle(); rx_valid = 1'b0;
        apb_read(12'h004, 32'h77, 1'b0, 1'b1); // clears rx_done
        report_result("TC_APB_41: rx_valid with Unrelated APB Transfer", tc_pass);

        // TC_APB_42: rts_n theo rx_dis và rx_done
        tc_pass = 1'b1;
        // Branch 1: rx_dis=1, rx_done=0 -> rts_n=1
        apb_write(12'h008, 32'h40, 4'b0001, 1'b0); // rx_dis=1
        #1; if (rts_n !== 1'b1) tc_pass = 1'b0;
        // Branch 2: rx_dis=1, rx_done=1 -> rts_n=1
        rx_data_in = 8'h12; rx_valid = 1'b1; @(posedge pclk); rx_valid = 1'b0;
        #1; if (rts_n !== 1'b1) tc_pass = 1'b0;
        // Branch 3: rx_dis=0, rx_done=1 -> rts_n=1
        apb_write(12'h008, 32'h00, 4'b0001, 1'b0); // rx_dis=0
        #1; if (rts_n !== 1'b1) tc_pass = 1'b0;
        // Branch 4: rx_dis=0, rx_done=0 -> rts_n=0
        apb_read(12'h004, 32'h12, 1'b0, 1'b1); // clears rx_done
        #1; if (rts_n !== 1'b0) tc_pass = 1'b0;
        report_result("TC_APB_42: rts_n Handshake Truth Table (4 Cases)", tc_pass);

        // TC_APB_43: RX event trong soft reset
        tc_pass = 1'b1;
        apb_write(12'h00C, 32'h0100, 4'b0010, 1'b0); // soft_rst
        // During soft reset active:
        rx_data_in = 8'hE5; rx_valid = 1'b1; @(posedge pclk); rx_valid = 1'b0;
        repeat (3) @(posedge pclk);
        #1;
        if (rx_done !== 1'b0) tc_pass = 1'b0; // ignored
        report_result("TC_APB_43: RX Event Discarded during Soft Reset", tc_pass);

        // =====================================================================
        // NHÓM F: IRQ & SOFT RESET (TC_APB_44 - 53)
        // =====================================================================
        $display("\n--- NHÓM F: IRQ & SOFT RESET ---");

        // TC_APB_44: IRQ từng nguồn độc lập
        tc_pass = 1'b1;
        // tx_done_ie (bit 0)
        apb_write(12'h018, 32'h01, 4'b0001, 1'b0);
        repeat (2) @(posedge pclk);
        #1; if (irq !== 1'b1) tc_pass = 1'b0;
        apb_write(12'h018, 32'h00, 4'b0001, 1'b0); // disable
        repeat (2) @(posedge pclk);
        #1; if (irq !== 1'b0) tc_pass = 1'b0;

        // rx_done_ie (bit 1)
        apb_write(12'h018, 32'h02, 4'b0001, 1'b0);
        rx_data_in = 8'h88; rx_valid = 1'b1; @(posedge pclk); rx_valid = 1'b0;
        repeat (2) @(posedge pclk);
        #1; if (irq !== 1'b1) tc_pass = 1'b0;
        apb_read(12'h004, 32'h88, 1'b0, 1'b1); // clear rx_done
        repeat (2) @(posedge pclk);
        #1; if (irq !== 1'b0) tc_pass = 1'b0;
        report_result("TC_APB_44: Individual IRQ Sources Enable/Trigger", tc_pass);

        // TC_APB_45: IRQ nhiều nguồn đồng thời
        tc_pass = 1'b1;
        apb_write(12'h018, 32'h03, 4'b0001, 1'b0); // tx_done_ie + rx_done_ie
        rx_data_in = 8'h99; rx_valid = 1'b1; @(posedge pclk); rx_valid = 1'b0;
        repeat (2) @(posedge pclk);
        #1; if (irq !== 1'b1) tc_pass = 1'b0;
        apb_read(12'h004, 32'h99, 1'b0, 1'b1); // clear rx_done, but tx_done still active!
        repeat (2) @(posedge pclk);
        #1; if (irq !== 1'b1) tc_pass = 1'b0; // must still be 1!
        apb_write(12'h018, 32'h00, 4'b0001, 1'b0);
        repeat (2) @(posedge pclk);
        #1; if (irq !== 1'b0) tc_pass = 1'b0;
        report_result("TC_APB_45: Multiple Concurrent IRQ Sources", tc_pass);

        // TC_APB_46: IRQ disable và clear
        tc_pass = 1'b1;
        apb_write(12'h018, 32'h04, 4'b0001, 1'b0); // err_ie
        rx_data_in = 8'h13; parity_err_in = 1'b1; rx_valid = 1'b1; @(posedge pclk); rx_valid = 1'b0; parity_err_in = 1'b0;
        repeat (2) @(posedge pclk);
        #1; if (irq !== 1'b1) tc_pass = 1'b0;
        apb_read(12'h004, 32'h13, 1'b0, 1'b1); // clear flags
        repeat (2) @(posedge pclk);
        #1; if (irq !== 1'b0) tc_pass = 1'b0;
        apb_write(12'h018, 32'h00, 4'b0001, 1'b0);
        report_result("TC_APB_46: IRQ Disable and Clear through Read", tc_pass);

        // TC_APB_47: IRQ latency assert/deassert (Đúng 1 pclk)
        tc_pass = 1'b1;
        apb_write(12'h018, 32'h01, 4'b0001, 1'b0); // tx_done_ie (commit edge N)
        // IER[0] updated at edge N. IRQ is registered via 1-stage DFF, so it asserts at edge N+1!
        @(posedge pclk);
        #1;
        if (irq !== 1'b1) begin
            $display("    IRQ 1-cycle latency fail!");
            tc_pass = 1'b0;
        end
        apb_write(12'h018, 32'h00, 4'b0001, 1'b0); // disable IER (commit edge M)
        @(posedge pclk);
        #1;
        if (irq !== 1'b0) begin
            $display("    IRQ 1-cycle deassert latency fail!");
            tc_pass = 1'b0;
        end
        report_result("TC_APB_47: 1-Cycle DFF IRQ Registration Latency", tc_pass);

        // TC_APB_48: Soft reset pulse width và reset values
        tc_pass = 1'b1;
        apb_write(12'h000, 32'hA5, 4'b0001, 1'b0);
        apb_write(12'h008, 32'h3F, 4'b0001, 1'b0);
        apb_write(12'h014, 32'h1234, 4'b0011, 1'b0);
        apb_write(12'h00C, 32'h0100, 4'b0010, 1'b0); // trigger soft_rst
        #1;
        if (soft_rst !== 1'b1) begin $display("    soft_rst cycle 1 fail"); tc_pass = 1'b0; end
        @(posedge pclk); #1;
        if (soft_rst !== 1'b1) begin $display("    soft_rst cycle 2 fail"); tc_pass = 1'b0; end
        @(posedge pclk); #1;
        if (soft_rst !== 1'b0) begin $display("    soft_rst did not deassert at cycle 3!"); tc_pass = 1'b0; end
        apb_read(12'h008, 32'h00, 1'b0, 1'b1);
        apb_read(12'h014, 32'h0000_900D, 1'b0, 1'b1);
        report_result("TC_APB_48: Soft Reset 2-Cycle Pulse & Clear Values", tc_pass);

        // TC_APB_49: Soft reset ưu tiên E3 và start
        tc_pass = 1'b1;
        tx_done = 1'b0; // busy
        apb_write(12'h00C, 32'h0101, 4'b0011, 1'b0); // soft_rst + start_tx together
        #1;
        if (start_tx !== 1'b0) tc_pass = 1'b0;
        tx_done = 1'b1;
        repeat (3) @(posedge pclk);
        report_result("TC_APB_49: Soft Reset Priority over E3 & start_tx", tc_pass);

        // TC_APB_50: APB write trong thời gian soft reset
        tc_pass = 1'b1;
        apb_write(12'h00C, 32'h0100, 4'b0010, 1'b0); // trigger reset (soft_rst_cnt loaded with 2)
        // Immediately drive write in active reset window without extra idle cycles
        psel = 1'b1; penable = 1'b0; pwrite = 1'b1; paddr = 12'h008; pwdata = 32'h15; pstrb = 4'b0001;
        @(posedge pclk); // Cycle 1 (soft_rst_cnt = 2)
        penable = 1'b1;
        #1;
        if (soft_rst !== 1'b1 || pready !== 1'b1) tc_pass = 1'b0;
        @(posedge pclk); // Commit edge: Cycle 2 (soft_rst_cnt = 1 -> soft_rst_active is true!)
        apb_idle();
        repeat (2) @(posedge pclk); // Wait for reset to complete
        apb_read(12'h008, 32'h00, 1'b0, 1'b1); // Write must be ignored!
        report_result("TC_APB_50: APB Write Ignored during Active Soft Reset", tc_pass);

        // TC_APB_51: Soft reset ưu tiên RX read/rx_valid
        tc_pass = 1'b1;
        apb_write(12'h00C, 32'h0100, 4'b0010, 1'b0); // reset
        rx_data_in = 8'hBB; rx_valid = 1'b1; @(posedge pclk); rx_valid = 1'b0;
        repeat (3) @(posedge pclk);
        apb_read(12'h004, 32'h00, 1'b0, 1'b1); // reset wins
        report_result("TC_APB_51: Soft Reset Priority over RX Ingestion", tc_pass);

        // TC_APB_52: Soft reset hoàn tất và phục hồi
        tc_pass = 1'b1;
        apb_write(12'h00C, 32'h0100, 4'b0010, 1'b0);
        repeat (3) @(posedge pclk); // wait for reset completion
        // Normal write and read should work now
        apb_write(12'h008, 32'h07, 4'b0001, 1'b0);
        apb_read(12'h008, 32'h07, 1'b0, 1'b1);
        report_result("TC_APB_52: Full Peripheral Recovery after Soft Reset", tc_pass);

        // TC_APB_53: Soft reset không bị kéo dài/retrigger ngoài ý muốn
        tc_pass = 1'b1;
        apb_write(12'h00C, 32'h0100, 4'b0010, 1'b0);
        @(posedge pclk);
        // Retrigger
        apb_write(12'h00C, 32'h0100, 4'b0010, 1'b0);
        repeat (3) @(posedge pclk);
        #1;
        if (soft_rst !== 1'b0) tc_pass = 1'b0;
        report_result("TC_APB_53: Soft Reset Counter Boundary & Retrigger", tc_pass);

        // =====================================================================
        // FINAL SUMMARY
        // =====================================================================
        $display("\n==================================================================");
        $display("   FINAL TEST SUMMARY FOR APB_REGS                                ");
        $display("==================================================================");
        $display("   Total Passed: %0d", pass_count);
        $display("   Total Failed: %0d", fail_count);
        if (fail_count == 0) begin
            $display("   >>> ALL %0d TESTCASES PASSED PERFECTLY (100%% PASS)! <<<", pass_count);
        end else begin
            $display("   >>> VERIFICATION FAILED WITH %0d ERRORS! <<<", fail_count);
        end
        $display("==================================================================\n");

        $finish;
    end

endmodule
