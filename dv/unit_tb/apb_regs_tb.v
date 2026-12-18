`timescale 1ns / 1ps

module apb_regs_tb;

    reg         pclk;
    reg         presetn;

    reg         psel;
    reg         penable;
    reg         pwrite;
    reg  [11:0] paddr;
    reg  [3:0]  pstrb;
    reg  [31:0] pwdata;
    wire        pready;
    wire        pslverr;
    wire [31:0] prdata;

    wire [7:0]  tx_data;
    wire        start_tx;
    reg         tx_done;

    reg  [7:0]  rx_data_in;
    reg         rx_valid;
    reg         rx_busy;
    reg         parity_err_in;
    reg         frame_err_in;

    wire [1:0]  data_bits;
    wire        stop_bits;
    wire        parity_en;
    wire        parity_type;
    wire        tx_dis;
    wire        rx_dis;
    wire [11:0] div_int;
    wire [3:0]  div_frac;

    wire        rx_done;
    wire        parity_err;
    wire        frame_err;
    wire        overrun;
    wire        rts_n;
    wire        irq;
    wire        soft_rst;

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
        .rx_start_pending(1'b0),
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

    // Drive on falling edges so inputs are stable at the DUT sampling edge.
    initial pclk = 1'b0;
    always #20 pclk = ~pclk;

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

            @(negedge pclk);
            psel    <= 1'b1;
            penable <= 1'b0;
            pwrite  <= 1'b1;
            paddr   <= addr;
            pwdata  <= data;
            pstrb   <= strb;

            @(negedge pclk);
            penable <= 1'b1;
            #1;
            if (pready !== 1'b1 || pslverr !== exp_err) begin
                $display("    APB Write Check Fail at %h: pready=%b, pslverr=%b (exp %b)", addr, pready, pslverr, exp_err);
                tc_pass = 1'b0;
            end

            @(negedge pclk);
            apb_idle();
        end
    endtask

    task apb_read;
        input [11:0] addr;
        input [31:0] exp_data;
        input        exp_err;
        input        check_data;
        begin

            @(negedge pclk);
            psel    <= 1'b1;
            penable <= 1'b0;
            pwrite  <= 1'b0;
            paddr   <= addr;
            pstrb   <= 4'b0000;

            @(negedge pclk);
            penable <= 1'b1;
            #1;
            if (pready !== 1'b1 || pslverr !== exp_err) begin
                $display("    APB Read Check Fail at %h: pready=%b, pslverr=%b (exp %b)", addr, pready, pslverr, exp_err);
                tc_pass = 1'b0;
            end
            if (check_data && prdata !== exp_data) begin
                $display("    APB Read Data Mismatch at %h: prdata=%h (exp %h)", addr, prdata, exp_data);
                tc_pass = 1'b0;
            end

            @(negedge pclk);
            apb_idle();
        end
    endtask

    initial begin
        $display("\n==================================================================");
        $display("   STARTING APB_REGS VERIFICATION (DV PLAN v2.0 - 53 TESTCASES)  ");
        $display("==================================================================\n");

        presetn       = 1'b0;
        apb_idle();
        tx_done       = 1'b1;
        rx_busy       = 1'b0;
        rx_valid      = 1'b0;
        rx_data_in    = 8'h00;
        parity_err_in = 1'b0;
        frame_err_in  = 1'b0;

        repeat (5) @(negedge pclk);
        presetn = 1'b1;
        repeat (5) @(negedge pclk);

        $display("--- NHÓM A: RESET, REGISTER MAP & APB PROTOCOL ---");

        tc_pass = 1'b1;
        presetn = 1'b0;
        repeat (3) @(negedge pclk);
        presetn = 1'b1;
        @(posedge pclk); // Sample after the reset-release hold clears.
        #1;
        if (pready !== 1'b1 || pslverr !== 1'b0 || prdata !== 32'h0) tc_pass = 1'b0;
        if (tx_data !== 8'h00 || start_tx !== 1'b0 || soft_rst !== 1'b0 || irq !== 1'b0) tc_pass = 1'b0;
        if (div_int !== 12'h00D || div_frac !== 4'h9 || rts_n !== 1'b0) tc_pass = 1'b0;
        report_result("TC_APB_01: Hard Reset & Default Output Values", tc_pass);

        tc_pass = 1'b1;
        apb_read(12'h000, 32'h0000_0000, 1'b0, 1'b1);
        apb_read(12'h004, 32'h0000_0000, 1'b0, 1'b1);
        apb_read(12'h008, 32'h0000_0000, 1'b0, 1'b1);
        apb_read(12'h00C, 32'h0000_0000, 1'b0, 1'b1);
        apb_read(12'h010, 32'h0000_0001, 1'b0, 1'b1);
        apb_read(12'h014, 32'h0000_900D, 1'b0, 1'b1);
        apb_read(12'h018, 32'h0000_0000, 1'b0, 1'b1);
        report_result("TC_APB_02: Sequential Read 7 Valid Registers", tc_pass);

        tc_pass = 1'b1;
        apb_write(12'h008, 32'hFFFF_FF13, 4'b1111, 1'b0);
        apb_read(12'h008, 32'h0000_0013, 1'b0, 1'b1);
        apb_write(12'h008, 32'h0000_0000, 4'b1111, 1'b0);
        report_result("TC_APB_03: RFU Read-Zero Integrity", tc_pass);

        tc_pass = 1'b1;
        @(negedge pclk);

        if (prdata !== 32'h0 || pslverr !== 1'b0) tc_pass = 1'b0;

        psel = 1'b1; penable = 1'b0; pwrite = 1'b0; paddr = 12'h014;
        #1;
        if (prdata !== 32'h0 || pslverr !== 1'b0) tc_pass = 1'b0;

        @(negedge pclk);
        penable = 1'b1;
        #1;
        if (prdata !== 32'h0000_900D || pslverr !== 1'b0) tc_pass = 1'b0;
        @(negedge pclk);
        apb_idle();
        report_result("TC_APB_04: Timing SETUP/ACCESS/IDLE Isolation", tc_pass);

        tc_pass = 1'b1;
        @(negedge pclk);

        psel = 1'b1; penable = 1'b0; pwrite = 1'b1; paddr = 12'h000; pwdata = 32'h5A; pstrb = 4'b0001;
        @(negedge pclk);
        penable = 1'b1;
        @(negedge pclk);
        penable = 1'b0; pwrite = 1'b0; paddr = 12'h000;
        @(negedge pclk);
        penable = 1'b1;
        #1;
        if (prdata !== 32'h5A || pslverr !== 1'b0) tc_pass = 1'b0;
        @(negedge pclk);
        apb_idle();
        report_result("TC_APB_05: Back-to-Back APB Transfers", tc_pass);

        tc_pass = 1'b1;
        apb_read(12'h014, 32'h0000_900D, 1'b0, 1'b1);
        report_result("TC_APB_06: Address/Control Signal Stability", tc_pass);

        $display("\n--- NHÓM B: BYTE STROBE & REGISTER UPDATE ---");

        tc_pass = 1'b1;
        apb_write(12'h000, 32'h1122_3344, 4'b0001, 1'b0);
        apb_read(12'h000, 32'h0000_0044, 1'b0, 1'b1);
        apb_write(12'h000, 32'h5566_7788, 4'b1110, 1'b0);
        apb_read(12'h000, 32'h0000_0044, 1'b0, 1'b1);
        report_result("TC_APB_07: TXDATA Byte Strobe Filtering", tc_pass);

        tc_pass = 1'b1;
        apb_write(12'h008, 32'hA5A5_5A3F, 4'b0001, 1'b0);
        apb_read(12'h008, 32'h0000_003F, 1'b0, 1'b1);
        apb_write(12'h008, 32'h0000_0000, 4'b0001, 1'b0);
        report_result("TC_APB_08: CFG Lane 0 Update & RFU Ignore", tc_pass);

        tc_pass = 1'b1;
        apb_write(12'h014, 32'h0000_0034, 4'b0001, 1'b0);
        apb_read(12'h014, 32'h0000_9034, 1'b0, 1'b1);
        report_result("TC_APB_09: BAUD Lane 0 Independent Update", tc_pass);

        tc_pass = 1'b1;
        apb_write(12'h014, 32'h0000_A100, 4'b0010, 1'b0);
        apb_read(12'h014, 32'h0000_A134, 1'b0, 1'b1);
        report_result("TC_APB_10: BAUD Lane 1 Independent Update", tc_pass);

        tc_pass = 1'b1;
        apb_write(12'h014, 32'hFFFF_0000, 4'b1100, 1'b0);
        apb_read(12'h014, 32'h0000_A134, 1'b0, 1'b1);
        apb_write(12'h014, 32'h0000_900D, 4'b0011, 1'b0);
        report_result("TC_APB_11: BAUD RFU Lanes Ignore", tc_pass);

        tc_pass = 1'b1;
        apb_write(12'h018, 32'hFFFF_FF07, 4'b0001, 1'b0);
        apb_read(12'h018, 32'h0000_0007, 1'b0, 1'b1);
        apb_write(12'h018, 32'h0000_0000, 4'b0001, 1'b0);
        report_result("TC_APB_12: IER Lane 0 Update & RFU Mask", tc_pass);

        tc_pass = 1'b1;
        apb_write(12'h000, 32'hFFFF_FFFF, 4'b0000, 1'b0);
        apb_write(12'h008, 32'hFFFF_FFFF, 4'b0000, 1'b0);
        apb_write(12'h014, 32'hFFFF_FFFF, 4'b0000, 1'b0);
        apb_write(12'h018, 32'hFFFF_FFFF, 4'b0000, 1'b0);
        apb_read(12'h008, 32'h0000_0000, 1'b0, 1'b1);
        apb_read(12'h014, 32'h0000_900D, 1'b0, 1'b1);
        report_result("TC_APB_13: No-op pstrb=0000 on RW Registers", tc_pass);

        tc_pass = 1'b1;
        apb_write(12'h008, 32'hFFFF_FFFF, 4'b1100, 1'b0);
        apb_read(12'h008, 32'h0000_0000, 1'b0, 1'b1);
        report_result("TC_APB_14: No-op on RFU-only Strobe Lanes", tc_pass);

        tc_pass = 1'b1;
        apb_write(12'h004, 32'h0000_0000, 4'b0000, 1'b1);
        apb_write(12'h004, 32'h1234_5678, 4'b1111, 1'b1);
        apb_write(12'h010, 32'h0000_0000, 4'b0000, 1'b1);
        apb_write(12'h010, 32'h1234_5678, 4'b1111, 1'b1);
        report_result("TC_APB_15: Write to RO with pstrb=0 & Nonzero (E2)", tc_pass);

        $display("\n--- NHÓM C: DECODE ĐỊA CHỈ & LỖI E1 - E5 ---");

        tc_pass = 1'b1;
        apb_read(12'h01C, 32'h0, 1'b1, 1'b1);
        apb_read(12'h020, 32'h0, 1'b1, 1'b1);
        apb_read(12'h100, 32'h0, 1'b1, 1'b1);
        apb_read(12'hFFC, 32'h0, 1'b1, 1'b1);
        apb_write(12'h020, 32'h55, 4'b1111, 1'b1);
        report_result("TC_APB_16: E1 Out-of-Map Address Decoding", tc_pass);

        tc_pass = 1'b1;
        apb_read(12'h001, 32'h0, 1'b1, 1'b1);
        apb_read(12'h002, 32'h0, 1'b1, 1'b1);
        apb_read(12'h003, 32'h0, 1'b1, 1'b1);
        apb_read(12'h005, 32'h0, 1'b1, 1'b1);
        apb_write(12'h001, 32'hAA, 4'b0001, 1'b1);
        report_result("TC_APB_17: E1 Unaligned Address Decoding", tc_pass);

        tc_pass = 1'b1;
        apb_write(12'h004, 32'hA5, 4'b0001, 1'b1);
        apb_write(12'h010, 32'hA5, 4'b0001, 1'b1);
        report_result("TC_APB_18: E2 Write to RO Protection", tc_pass);

        tc_pass = 1'b1;
        tx_done = 1'b0;
        apb_write(12'h000, 32'h77, 4'b0001, 1'b1);
        tx_done = 1'b1;
        apb_read(12'h000, 32'h44, 1'b0, 1'b1);
        report_result("TC_APB_19: E3 Write TXDATA when TX Busy", tc_pass);

        tc_pass = 1'b1;

        apb_write(12'h00C, 32'h01, 4'b0001, 1'b0);

        apb_write(12'h000, 32'h88, 4'b0001, 1'b1);

        tx_done = 1'b0; @(negedge pclk); tx_done = 1'b1; @(negedge pclk);
        report_result("TC_APB_20: E3 Write TXDATA when Launch Pending", tc_pass);

        tc_pass = 1'b1;
        tx_done = 1'b0;
        apb_write(12'h00C, 32'h01, 4'b0001, 1'b1);
        tx_done = 1'b1;
        report_result("TC_APB_21: E3 Start TX when TX Busy", tc_pass);

        tc_pass = 1'b1;
        apb_write(12'h00C, 32'h01, 4'b0001, 1'b0);
        apb_write(12'h00C, 32'h01, 4'b0001, 1'b1);
        tx_done = 1'b0; @(negedge pclk); tx_done = 1'b1; @(negedge pclk);
        report_result("TC_APB_22: E3 Start TX when Launch Pending", tc_pass);

        tc_pass = 1'b1;
        tx_done = 1'b0; apb_write(12'h008, 32'h11, 4'b0001, 1'b1); tx_done = 1'b1;
        rx_busy = 1'b1; apb_write(12'h008, 32'h11, 4'b0001, 1'b1); rx_busy = 1'b0;
        report_result("TC_APB_23: E4 Write CFG when TX or RX Busy", tc_pass);

        tc_pass = 1'b1;
        tx_done = 1'b0; apb_write(12'h014, 32'h900D, 4'b0011, 1'b1); tx_done = 1'b1;
        rx_busy = 1'b1; apb_write(12'h014, 32'h900D, 4'b0011, 1'b1); rx_busy = 1'b0;
        report_result("TC_APB_24: E4 Write BAUD when TX or RX Busy", tc_pass);

        tc_pass = 1'b1;
        apb_write(12'h00C, 32'h01, 4'b0001, 1'b0);
        apb_write(12'h014, 32'h900D, 4'b0011, 1'b1);
        tx_done = 1'b0; @(negedge pclk); tx_done = 1'b1; @(negedge pclk);
        report_result("TC_APB_25: E4 Write BAUD when Launch Pending", tc_pass);

        tc_pass = 1'b1;
        apb_write(12'h014, 32'h0000_9000, 4'b0011, 1'b1);
        apb_read(12'h014, 32'h0000_900D, 1'b0, 1'b1);
        report_result("TC_APB_26: E5 BAUD div_int == 0 Rejection", tc_pass);

        tc_pass = 1'b1;
        apb_write(12'h014, 32'h0000_A000, 4'b0010, 1'b0);
        apb_read(12'h014, 32'h0000_A00D, 1'b0, 1'b1);
        apb_write(12'h014, 32'h0000_900D, 4'b0011, 1'b0);
        report_result("TC_APB_27: E5 Partial Merge Valid Calculation", tc_pass);

        tc_pass = 1'b1;
        tx_done = 1'b0;
        apb_write(12'h014, 32'h0000_0000, 4'b0011, 1'b1);
        tx_done = 1'b1;
        report_result("TC_APB_28: Multi-Error E4 + E5 Concurrent Check", tc_pass);

        $display("\n--- NHÓM D: TX COMMAND, PENDING & DISABLE ---");

        tc_pass = 1'b1;
        apb_write(12'h000, 32'hA5, 4'b0001, 1'b0);
        @(negedge pclk);

        psel = 1'b1; penable = 1'b0; pwrite = 1'b1; paddr = 12'h00C; pwdata = 32'h01; pstrb = 4'b0001;
        @(negedge pclk);
        penable = 1'b1;
        @(negedge pclk);
        apb_idle();
        #1;
        if (start_tx !== 1'b1) begin
            $display("    start_tx pulse did not assert!");
            tc_pass = 1'b0;
        end
        @(negedge pclk);
        #1;
        if (start_tx !== 1'b0) begin
            $display("    start_tx pulse did not deassert after 1 cycle!");
            tc_pass = 1'b0;
        end

        tx_done = 1'b0; @(negedge pclk); tx_done = 1'b1; @(negedge pclk);
        report_result("TC_APB_29: TX Start 1-Cycle Pulse Width", tc_pass);

        tc_pass = 1'b1;
        apb_write(12'h00C, 32'h01, 4'b0001, 1'b0);
        repeat (3) @(negedge pclk);
        apb_write(12'h00C, 32'h01, 4'b0001, 1'b1);
        tx_done = 1'b0; @(negedge pclk); tx_done = 1'b1; @(negedge pclk);
        report_result("TC_APB_30: Launch Pending Guard Window", tc_pass);

        tc_pass = 1'b1;
        apb_write(12'h00C, 32'h01, 4'b0001, 1'b0);
        tx_done = 1'b0;
        @(negedge pclk);
        #1;

        tx_done = 1'b1;
        @(negedge pclk);
        apb_write(12'h000, 32'h33, 4'b0001, 1'b0);
        report_result("TC_APB_31: Launch Pending Clear on tx_done Handshake", tc_pass);

        tc_pass = 1'b1;
        apb_write(12'h00C, 32'h01, 4'b0001, 1'b0);
        tx_done = 1'b0; repeat (5) @(negedge pclk); tx_done = 1'b1; @(negedge pclk);
        apb_write(12'h000, 32'h44, 4'b0001, 1'b0);
        apb_write(12'h00C, 32'h01, 4'b0001, 1'b0);
        tx_done = 1'b0; @(negedge pclk); tx_done = 1'b1; @(negedge pclk);
        report_result("TC_APB_32: Next Frame Launch after Completion", tc_pass);

        tc_pass = 1'b1;
        apb_write(12'h008, 32'h20, 4'b0001, 1'b0);
        apb_write(12'h00C, 32'h01, 4'b0001, 1'b0);
        #1;
        if (start_tx !== 1'b0) tc_pass = 1'b0;
        apb_write(12'h008, 32'h00, 4'b0001, 1'b0);
        report_result("TC_APB_33: tx_dis Disables Transmission (No-op)", tc_pass);

        tc_pass = 1'b1;
        apb_write(12'h00C, 32'h00, 4'b0001, 1'b0);
        #1;
        if (start_tx !== 1'b0) tc_pass = 1'b0;
        apb_write(12'h00C, 32'h01, 4'b0000, 1'b0);
        #1;
        if (start_tx !== 1'b0) tc_pass = 1'b0;
        report_result("TC_APB_34: CTRL Write with pwdata[0]=0 / pstrb=0", tc_pass);

        tc_pass = 1'b1;
        apb_write(12'h00C, 32'h01, 4'b0001, 1'b0);
        apb_write(12'h00C, 32'h0100, 4'b0010, 1'b0);
        repeat (4) @(negedge pclk);

        apb_write(12'h000, 32'h55, 4'b0001, 1'b0);
        report_result("TC_APB_35: Soft Reset Clears Launch Pending", tc_pass);

        $display("\n--- NHÓM E: RX DATA, CỜ TRẠNG THÁI & RACE ---");

        tc_pass = 1'b1;
        rx_data_in = 8'h5A; rx_valid = 1'b1; @(negedge pclk); rx_valid = 1'b0;
        #1;
        if (rx_done !== 1'b1 || rts_n !== 1'b1) tc_pass = 1'b0;
        apb_read(12'h004, 32'h5A, 1'b0, 1'b1);
        report_result("TC_APB_36: RX Latch Byte in Empty Buffer", tc_pass);

        tc_pass = 1'b1;
        rx_data_in = 8'h66; parity_err_in = 1'b1; frame_err_in = 1'b1;
        rx_valid = 1'b1; @(negedge pclk); rx_valid = 1'b0; parity_err_in = 1'b0; frame_err_in = 1'b0;
        #1;
        if (parity_err !== 1'b1 || frame_err !== 1'b1) tc_pass = 1'b0;
        apb_read(12'h004, 32'h66, 1'b0, 1'b1);
        report_result("TC_APB_37: RX Error Flags Latching", tc_pass);

        tc_pass = 1'b1;
        rx_data_in = 8'h5A; rx_valid = 1'b1; @(negedge pclk); rx_valid = 1'b0;
        @(negedge pclk);
        rx_data_in = 8'hFF; rx_valid = 1'b1; @(negedge pclk); rx_valid = 1'b0;
        #1;
        if (overrun !== 1'b1 || rx_done !== 1'b1) tc_pass = 1'b0;
        apb_read(12'h004, 32'h5A, 1'b0, 1'b1);
        report_result("TC_APB_38: Overrun Protection (Keep Old Byte)", tc_pass);

        tc_pass = 1'b1;
        #1;
        if (rx_done !== 1'b0 || parity_err !== 1'b0 || frame_err !== 1'b0 || overrun !== 1'b0 || rts_n !== 1'b0) begin
            $display("    Flags not cleared after RXDATA read!");
            tc_pass = 1'b0;
        end
        report_result("TC_APB_39: Read RXDATA Clears All 4 Flags", tc_pass);

        tc_pass = 1'b1;

        rx_data_in = 8'h11; rx_valid = 1'b1; @(negedge pclk); rx_valid = 1'b0;
        @(negedge pclk);

        psel = 1'b1; penable = 1'b0; pwrite = 1'b0; paddr = 12'h004;
        @(negedge pclk);

        penable = 1'b1;
        rx_data_in = 8'h22; rx_valid = 1'b1;
        #1;

        if (prdata !== 32'h11) begin
            $display("    Race Fail: prdata did not return old byte!");
            tc_pass = 1'b0;
        end
        @(negedge pclk);
        apb_idle();
        rx_valid = 1'b0;
        #1;

        if (rx_done !== 1'b1 || overrun !== 1'b0) begin
            $display("    Race Fail: rx_done=%b, overrun=%b", rx_done, overrun);
            tc_pass = 1'b0;
        end
        apb_read(12'h004, 32'h22, 1'b0, 1'b1);
        report_result("TC_APB_40: Race Read RXDATA vs rx_valid (Priority to New)", tc_pass);

        tc_pass = 1'b1;
        rx_data_in = 8'h77; rx_valid = 1'b1;

        psel = 1'b1; penable = 1'b1; pwrite = 1'b0; paddr = 12'h008;
        @(negedge pclk);
        apb_idle(); rx_valid = 1'b0;
        apb_read(12'h004, 32'h77, 1'b0, 1'b1);
        report_result("TC_APB_41: rx_valid with Unrelated APB Transfer", tc_pass);

        tc_pass = 1'b1;

        apb_write(12'h008, 32'h40, 4'b0001, 1'b0);
        #1; if (rts_n !== 1'b1) tc_pass = 1'b0;

        rx_data_in = 8'h12; rx_valid = 1'b1; @(negedge pclk); rx_valid = 1'b0;
        #1; if (rts_n !== 1'b1) tc_pass = 1'b0;

        apb_write(12'h008, 32'h00, 4'b0001, 1'b0);
        #1; if (rts_n !== 1'b1) tc_pass = 1'b0;

        apb_read(12'h004, 32'h12, 1'b0, 1'b1);
        #1; if (rts_n !== 1'b0) tc_pass = 1'b0;
        report_result("TC_APB_42: rts_n Handshake Truth Table (4 Cases)", tc_pass);

        tc_pass = 1'b1;
        apb_write(12'h00C, 32'h0100, 4'b0010, 1'b0);

        rx_data_in = 8'hE5; rx_valid = 1'b1; @(negedge pclk); rx_valid = 1'b0;
        repeat (3) @(negedge pclk);
        #1;
        if (rx_done !== 1'b0) tc_pass = 1'b0;
        report_result("TC_APB_43: RX Event Discarded during Soft Reset", tc_pass);

        $display("\n--- NHÓM F: IRQ & SOFT RESET ---");

        tc_pass = 1'b1;

        apb_write(12'h018, 32'h01, 4'b0001, 1'b0);
        repeat (2) @(negedge pclk);
        #1; if (irq !== 1'b1) tc_pass = 1'b0;
        apb_write(12'h018, 32'h00, 4'b0001, 1'b0);
        repeat (2) @(negedge pclk);
        #1; if (irq !== 1'b0) tc_pass = 1'b0;

        apb_write(12'h018, 32'h02, 4'b0001, 1'b0);
        rx_data_in = 8'h88; rx_valid = 1'b1; @(negedge pclk); rx_valid = 1'b0;
        repeat (2) @(negedge pclk);
        #1; if (irq !== 1'b1) tc_pass = 1'b0;
        apb_read(12'h004, 32'h88, 1'b0, 1'b1);
        repeat (2) @(negedge pclk);
        #1; if (irq !== 1'b0) tc_pass = 1'b0;
        report_result("TC_APB_44: Individual IRQ Sources Enable/Trigger", tc_pass);

        tc_pass = 1'b1;
        apb_write(12'h018, 32'h03, 4'b0001, 1'b0);
        rx_data_in = 8'h99; rx_valid = 1'b1; @(negedge pclk); rx_valid = 1'b0;
        repeat (2) @(negedge pclk);
        #1; if (irq !== 1'b1) tc_pass = 1'b0;
        apb_read(12'h004, 32'h99, 1'b0, 1'b1);
        repeat (2) @(negedge pclk);
        #1; if (irq !== 1'b1) tc_pass = 1'b0;
        apb_write(12'h018, 32'h00, 4'b0001, 1'b0);
        repeat (2) @(negedge pclk);
        #1; if (irq !== 1'b0) tc_pass = 1'b0;
        report_result("TC_APB_45: Multiple Concurrent IRQ Sources", tc_pass);

        tc_pass = 1'b1;
        apb_write(12'h018, 32'h04, 4'b0001, 1'b0);
        rx_data_in = 8'h13; parity_err_in = 1'b1; rx_valid = 1'b1; @(negedge pclk); rx_valid = 1'b0; parity_err_in = 1'b0;
        repeat (2) @(negedge pclk);
        #1; if (irq !== 1'b1) tc_pass = 1'b0;
        apb_read(12'h004, 32'h13, 1'b0, 1'b1);
        repeat (2) @(negedge pclk);
        #1; if (irq !== 1'b0) tc_pass = 1'b0;
        apb_write(12'h018, 32'h00, 4'b0001, 1'b0);
        report_result("TC_APB_46: IRQ Disable and Clear through Read", tc_pass);

        tc_pass = 1'b1;
        apb_write(12'h018, 32'h01, 4'b0001, 1'b0);

        @(negedge pclk);
        #1;
        if (irq !== 1'b1) begin
            $display("    IRQ 1-cycle latency fail!");
            tc_pass = 1'b0;
        end
        apb_write(12'h018, 32'h00, 4'b0001, 1'b0);
        @(negedge pclk);
        #1;
        if (irq !== 1'b0) begin
            $display("    IRQ 1-cycle deassert latency fail!");
            tc_pass = 1'b0;
        end
        report_result("TC_APB_47: 1-Cycle DFF IRQ Registration Latency", tc_pass);

        tc_pass = 1'b1;
        apb_write(12'h000, 32'hA5, 4'b0001, 1'b0);
        apb_write(12'h008, 32'h3F, 4'b0001, 1'b0);
        apb_write(12'h014, 32'h1234, 4'b0011, 1'b0);
        apb_write(12'h00C, 32'h0100, 4'b0010, 1'b0);
        #1;
        if (soft_rst !== 1'b1) begin $display("    soft_rst cycle 1 fail"); tc_pass = 1'b0; end
        @(negedge pclk); #1;
        if (soft_rst !== 1'b1) begin $display("    soft_rst cycle 2 fail"); tc_pass = 1'b0; end
        @(negedge pclk); #1;
        if (soft_rst !== 1'b0) begin $display("    soft_rst did not deassert at cycle 3!"); tc_pass = 1'b0; end
        apb_read(12'h008, 32'h00, 1'b0, 1'b1);
        apb_read(12'h014, 32'h0000_900D, 1'b0, 1'b1);
        report_result("TC_APB_48: Soft Reset 2-Cycle Pulse & Clear Values", tc_pass);

        tc_pass = 1'b1;
        tx_done = 1'b0;
        apb_write(12'h00C, 32'h0101, 4'b0011, 1'b0);
        #1;
        if (start_tx !== 1'b0) tc_pass = 1'b0;
        tx_done = 1'b1;
        repeat (3) @(negedge pclk);
        report_result("TC_APB_49: Soft Reset Priority over E3 & start_tx", tc_pass);

        tc_pass = 1'b1;
        apb_write(12'h00C, 32'h0100, 4'b0010, 1'b0);

        psel = 1'b1; penable = 1'b0; pwrite = 1'b1; paddr = 12'h008; pwdata = 32'h15; pstrb = 4'b0001;
        @(negedge pclk);
        penable = 1'b1;
        #1;
        if (soft_rst !== 1'b1 || pready !== 1'b1) tc_pass = 1'b0;
        @(negedge pclk);
        apb_idle();
        repeat (2) @(negedge pclk);
        apb_read(12'h008, 32'h00, 1'b0, 1'b1);
        report_result("TC_APB_50: APB Write Ignored during Active Soft Reset", tc_pass);

        tc_pass = 1'b1;
        apb_write(12'h00C, 32'h0100, 4'b0010, 1'b0);
        rx_data_in = 8'hBB; rx_valid = 1'b1; @(negedge pclk); rx_valid = 1'b0;
        repeat (3) @(negedge pclk);
        apb_read(12'h004, 32'h00, 1'b0, 1'b1);
        report_result("TC_APB_51: Soft Reset Priority over RX Ingestion", tc_pass);

        tc_pass = 1'b1;
        apb_write(12'h00C, 32'h0100, 4'b0010, 1'b0);
        repeat (3) @(negedge pclk);

        apb_write(12'h008, 32'h07, 4'b0001, 1'b0);
        apb_read(12'h008, 32'h07, 1'b0, 1'b1);
        report_result("TC_APB_52: Full Peripheral Recovery after Soft Reset", tc_pass);

        tc_pass = 1'b1;
        apb_write(12'h00C, 32'h0100, 4'b0010, 1'b0);
        @(negedge pclk);

        apb_write(12'h00C, 32'h0100, 4'b0010, 1'b0);
        repeat (3) @(negedge pclk);
        #1;
        if (soft_rst !== 1'b0) tc_pass = 1'b0;
        report_result("TC_APB_53: Soft Reset Counter Boundary & Retrigger", tc_pass);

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
