`timescale 1ns/1ps

// =============================================================================
// Project:     HUST ET4030 - ASIC Design Project
// Module Name: apb_uart_tb
// Description: Comprehensive Top-Level Verification Testbench for apb_uart
// Standard:    AMBA APB4 (Arm IHI 0024C), Spec v1.1 / DV Plan v2.0
// Target:      Tiny Tapeout Sky130A (f_pclk = 25 MHz, T = 40 ns)
// =============================================================================

module apb_uart_tb;

    // -------------------------------------------------------------------------
    // 1. CLOCK & RESET SIGNALS
    // -------------------------------------------------------------------------
    reg         pclk;
    reg         presetn;

    // APB4 Interface
    reg  [11:0] paddr;
    reg         psel;
    reg         penable;
    reg         pwrite;
    reg  [3:0]  pstrb;
    reg  [31:0] pwdata;
    wire        pready;
    wire [31:0] prdata;
    wire        pslverr;

    // UART Peripheral Interface
    reg         rx;
    wire        tx;
    reg         cts_n;
    wire        rts_n;
    wire        irq;

    // Loopback control (when 1, connects tx to rx)
    reg         loopback_en;
    wire        rx_in = loopback_en ? tx : rx;

    // -------------------------------------------------------------------------
    // 2. DUT INSTANTIATION (apb_uart Top-Level Core)
    // -------------------------------------------------------------------------
    apb_uart u_dut (
        .pclk       (pclk),
        .presetn    (presetn),
        .paddr      (paddr),
        .psel       (psel),
        .penable    (penable),
        .pwrite     (pwrite),
        .pwdata     (pwdata),
        .pstrb      (pstrb),
        .pready     (pready),
        .prdata     (prdata),
        .pslverr    (pslverr),
        .rx         (rx_in),
        .tx         (tx),
        .cts_n      (cts_n),
        .rts_n      (rts_n),
        .irq        (irq)
    );

    // -------------------------------------------------------------------------
    // 3. CLOCK GENERATION (25 MHz -> T = 40 ns)
    // -------------------------------------------------------------------------
    initial pclk = 1'b0;
    always #20 pclk = ~pclk;

    // -------------------------------------------------------------------------
    // 4. REGISTER ADDRESS MAP (4-byte aligned)
    // -------------------------------------------------------------------------
    localparam ADDR_TXDATA = 12'h000;
    localparam ADDR_RXDATA = 12'h004;
    localparam ADDR_CFG    = 12'h008;
    localparam ADDR_CTRL   = 12'h00C;
    localparam ADDR_STAT   = 12'h010;
    localparam ADDR_BAUD   = 12'h014;
    localparam ADDR_IER    = 12'h018;

    // -------------------------------------------------------------------------
    // 5. TEST BENCH GLOBAL TRACKERS & SCOREBOARD
    // -------------------------------------------------------------------------
    integer total_tests  = 0;
    integer total_passed = 0;
    integer total_failed = 0;
    reg tc_pass;
    reg sample_pready;
    reg sample_pslverr;

    task report_result;
        input [127:0] tc_id;
        input [255:0] tc_desc;
        input         pass_status;
        begin
            total_tests = total_tests + 1;
            if (pass_status) begin
                total_passed = total_passed + 1;
                $display("  -> [PASS] %0s: %0s", tc_id, tc_desc);
            end else begin
                total_failed = total_failed + 1;
                $display("  -> [FAIL] %0s: %0s", tc_id, tc_desc);
            end
        end
    endtask

    // -------------------------------------------------------------------------
    // 6. APB4 BUS BFM TASKS
    // -------------------------------------------------------------------------
    // Poll only the public APB status register; bounded to avoid deadlock.
    task wait_rx_done;
        reg [31:0] status;
        integer attempts;
        begin
            status = 0;
            attempts = 0;
            while (!status[1] && attempts < 20000) begin
                apb_read(ADDR_STAT, 0, 0, 0, status);
                attempts = attempts + 1;
            end
            if (!status[1]) $fatal(1, "RX status poll timed out");
        end
    endtask

    task apb_write;
        input [11:0] addr;
        input [31:0] data;
        input [3:0]  strb;
        input        exp_err;
        begin
            @(negedge pclk);
            paddr   = addr;
            pwrite  = 1'b1;
            pstrb   = strb;
            pwdata  = data;
            psel    = 1'b1;
            penable = 1'b0;

            @(negedge pclk);
            penable = 1'b1;

            @(posedge pclk);
            // Sample bus response at ACCESS clock edge before register update (NBA)
            sample_pready  = pready;
            sample_pslverr = pslverr;
            #1;
            if (sample_pready !== 1'b1) begin
                $display("    [ERROR] APB Write pready != 1 at addr %h", addr);
                tc_pass = 1'b0;
            end
            if (sample_pslverr !== exp_err) begin
                $display("    [ERROR] APB Write pslverr mismatch at addr %h: exp=%b act=%b pready=%b",
                    addr, exp_err, sample_pslverr, sample_pready);
                tc_pass = 1'b0;
            end

            @(negedge pclk);
            psel    = 1'b0;
            penable = 1'b0;
            pwrite  = 1'b0;
            pstrb   = 4'h0;
        end
    endtask

    task apb_read;
        input  [11:0] addr;
        input  [31:0] exp_data;
        input         exp_err;
        input         check_data;
        output [31:0] rdata;
        begin
            @(negedge pclk);
            paddr   = addr;
            pwrite  = 1'b0;
            pstrb   = 4'h0;
            psel    = 1'b1;
            penable = 1'b0;

            @(negedge pclk);
            penable = 1'b1;

            @(posedge pclk);
            rdata          = prdata;
            sample_pready  = pready;
            sample_pslverr = pslverr;
            #1;
            if (sample_pready !== 1'b1) begin
                $display("    [ERROR] APB Read pready != 1 at addr %h", addr);
                tc_pass = 1'b0;
            end
            if (sample_pslverr !== exp_err) begin
                $display("    [ERROR] APB Read pslverr mismatch at addr %h: exp=%b act=%b", addr, exp_err, sample_pslverr);
                tc_pass = 1'b0;
            end
            if (check_data && (rdata !== exp_data)) begin
                $display("    [ERROR] APB Read data mismatch at addr %h: exp=%h act=%h", addr, exp_data, rdata);
                tc_pass = 1'b0;
            end

            @(negedge pclk);
            psel    = 1'b0;
            penable = 1'b0;
            pwrite  = 1'b0;
        end
    endtask

    // -------------------------------------------------------------------------
    // 7. UART DRIVER & MONITOR TASKS
    // -------------------------------------------------------------------------
    task uart_send_frame;
        input [7:0]   data;
        input integer n_bits;
        input integer par_mode;       // 0: None, 1: Odd, 2: Even
        input integer stop_bits;      // 1 or 2
        input real    bit_period_ns;  // bit period in ns
        input         invert_par;     // 1 to force parity error
        input         corrupt_stop1;  // 1 to force stop1 = 0
        input         corrupt_stop2;  // 1 to force stop2 = 0
        integer j;
        reg p;
        begin
            // Start bit
            rx = 1'b0;
            #(bit_period_ns);

            // Data bits (LSB first)
            p = 1'b0;
            for (j = 0; j < n_bits; j = j + 1) begin
                rx = data[j];
                p = p ^ data[j];
                #(bit_period_ns);
            end

            // Parity bit
            if (par_mode != 0) begin
                p = (par_mode == 2) ? p : ~p;
                if (invert_par) rx = ~p;
                else rx = p;
                #(bit_period_ns);
            end

            // Stop bit 1
            if (corrupt_stop1) rx = 1'b0;
            else rx = 1'b1;
            #(bit_period_ns);

            // Stop bit 2
            if (stop_bits == 2) begin
                if (corrupt_stop2) rx = 1'b0;
                else rx = 1'b1;
                #(bit_period_ns);
            end

            // Return to IDLE
            rx = 1'b1;
        end
    endtask

    task uart_capture_tx;
        input  integer n_bits;
        input  integer par_mode;      // 0: None, 1: Odd, 2: Even
        input  integer stop_bits;     // 1 or 2
        input  real    bit_period_ns;
        output [7:0]   cap_data;
        output         par_ok;
        output         stop_ok;
        integer j;
        reg p;
        begin
            cap_data = 8'h00;
            par_ok = 1'b1;
            stop_ok = 1'b1;

            // Wait for Start bit falling edge
            @(negedge tx);

            // Advance to middle of bit 0
            #(bit_period_ns * 1.5);

            // Sample Data bits
            p = 1'b0;
            for (j = 0; j < n_bits; j = j + 1) begin
                cap_data[j] = tx;
                p = p ^ tx;
                if (j < n_bits - 1) #(bit_period_ns);
            end

            // Sample Parity bit
            if (par_mode != 0) begin
                #(bit_period_ns);
                p = (par_mode == 2) ? p : ~p;
                if (tx !== p) par_ok = 1'b0;
            end

            // Sample Stop bit 1
            #(bit_period_ns);
            if (tx !== 1'b1) stop_ok = 1'b0;

            // Sample Stop bit 2
            if (stop_bits == 2) begin
                #(bit_period_ns);
                if (tx !== 1'b1) stop_ok = 1'b0;
            end

            // Wait for remaining half of stop bit plus safety margin so tx_done returns to 1 (IDLE)
            #(bit_period_ns * 0.7);
            repeat (4) @(negedge pclk);
        end
    endtask

    // Helper task to compute CFG register value
    function [6:0] make_cfg;
        input integer n_bits;     // 5, 6, 7, 8
        input integer stop_bits;  // 1, 2
        input integer par_mode;   // 0: None, 1: Odd, 2: Even
        input         tx_dis;
        input         rx_dis;
        reg [1:0] db;
        reg       sb;
        reg       pe;
        reg       pm;
        begin
            db = n_bits - 5;
            sb = (stop_bits == 2) ? 1'b1 : 1'b0;
            pe = (par_mode != 0) ? 1'b1 : 1'b0;
            pm = (par_mode == 2) ? 1'b1 : 1'b0;
            make_cfg = {rx_dis, tx_dis, pm, pe, sb, db};
        end
    endfunction

    // -------------------------------------------------------------------------
    // 8. MAIN TESTBENCH EXECUTION
    // -------------------------------------------------------------------------
    reg [31:0] rd;
    reg [7:0]  cap_byte;
    reg        cap_par_ok;
    reg        cap_stop_ok;
    time       t0, t1;
    real       measured_ns;
    integer    k, bit_len, p_mode, s_bits;

    initial begin
        // Signal Initialization
        presetn     = 1'b0;
        psel        = 1'b0;
        penable     = 1'b0;
        pwrite      = 1'b0;
        paddr       = 12'h000;
        pstrb       = 4'h0;
        pwdata      = 32'h0000_0000;
        rx          = 1'b1;
        cts_n       = 1'b0;
        loopback_en = 1'b0;

        $display("\n==================================================================");
        $display("   STARTING APB_UART TOP-LEVEL VERIFICATION (DV PLAN v2.0)        ");
        $display("   Target: Sky130A / Tiny Tapeout (pclk = 25 MHz, T = 40 ns)     ");
        $display("==================================================================\n");

        // =====================================================================
        // TC_TOP_01: Hard Reset & Default Output Values (SPEC-01 Checked)
        // =====================================================================
        tc_pass = 1'b1;
        #7; presetn = 1'b0;
        repeat (4) @(negedge pclk);
        if (tx !== 1'b1) tc_pass = 1'b0;
        if (irq !== 1'b0) tc_pass = 1'b0;
        if (pready !== 1'b1 || pslverr !== 1'b0) tc_pass = 1'b0;
        if (rts_n !== 1'b1) begin
            $display("    [ERROR] rts_n during hard reset != 1 (act=%b)", rts_n);
            tc_pass = 1'b0;
        end
        presetn = 1'b1;
        repeat (4) @(negedge pclk);
        // After reset deassertion with empty buffer & rx enabled, rts_n drops to 0 (Ready)
        if (rts_n !== 1'b0) begin
            $display("    [ERROR] rts_n after reset deassertion != 0 (act=%b)", rts_n);
            tc_pass = 1'b0;
        end
        report_result("TC_TOP_01", "Hard Reset & rts_n=1 held, deassert to 0", tc_pass);

        // =====================================================================
        // TC_TOP_02: Default Values of All 7 Registers (Read via APB)
        // =====================================================================
        tc_pass = 1'b1;
        apb_read(ADDR_TXDATA, 32'h0000_0000, 1'b0, 1'b1, rd);
        apb_read(ADDR_RXDATA, 32'h0000_0000, 1'b0, 1'b1, rd);
        apb_read(ADDR_CFG,    32'h0000_0000, 1'b0, 1'b1, rd); // Default is 5N1
        apb_read(ADDR_CTRL,   32'h0000_0000, 1'b0, 1'b1, rd);
        apb_read(ADDR_STAT,   32'h0000_0001, 1'b0, 1'b1, rd); // tx_done = 1
        apb_read(ADDR_BAUD,   32'h0000_900D, 1'b0, 1'b1, rd); // 115200 bps
        apb_read(ADDR_IER,    32'h0000_0000, 1'b0, 1'b1, rd);
        // Verify reading STAT does NOT clear flags
        apb_read(ADDR_STAT,   32'h0000_0001, 1'b0, 1'b1, rd);
        report_result("TC_TOP_02", "Default Values of All 7 Registers (CFG=5N1, BAUD=900D)", tc_pass);

        // =====================================================================
        // TC_TOP_03: RFU Bits & Command Bit Auto-Clear
        // =====================================================================
        tc_pass = 1'b1;
        // TXDATA: write 32'hFFFF_FFA5, read back 32'h0000_00A5
        apb_write(ADDR_TXDATA, 32'hFFFF_FFA5, 4'hF, 1'b0);
        apb_read(ADDR_TXDATA,  32'h0000_00A5, 1'b0, 1'b1, rd);
        // CFG: write 32'hFFFF_FF03, read back 32'h0000_0003
        apb_write(ADDR_CFG,    32'hFFFF_FF03, 4'hF, 1'b0);
        apb_read(ADDR_CFG,     32'h0000_0003, 1'b0, 1'b1, rd);
        // BAUD: write 32'hFFFF_900D, read back 32'h0000_900D
        apb_write(ADDR_BAUD,   32'hFFFF_900D, 4'hF, 1'b0);
        apb_read(ADDR_BAUD,    32'h0000_900D, 1'b0, 1'b1, rd);
        // IER: write 32'hFFFF_0007, read back 32'h0000_0007
        apb_write(ADDR_IER,    32'hFFFF_0007, 4'hF, 1'b0);
        apb_read(ADDR_IER,     32'h0000_0007, 1'b0, 1'b1, rd);
        apb_write(ADDR_IER,    32'h0000_0000, 4'hF, 1'b0); // restore IER=0
        // CTRL: write 0, reads back 0
        apb_write(ADDR_CTRL,   32'h0000_0000, 4'hF, 1'b0);
        apb_read(ADDR_CTRL,    32'h0000_0000, 1'b0, 1'b1, rd);
        report_result("TC_TOP_03", "RFU Bits Read-Zero & Command Self-Clear", tc_pass);

        // =====================================================================
        // TC_TOP_04: Standard 8N1 Transmission at 115200 (Exact Start Bit Timing)
        // =====================================================================
        tc_pass = 1'b1;
        apb_write(ADDR_CFG,    32'h0000_0003, 4'h1, 1'b0); // 8N1
        apb_write(ADDR_BAUD,   32'h0000_900D, 4'h3, 1'b0); // 115200 bps
        apb_write(ADDR_TXDATA, 32'h0000_00A5, 4'h1, 1'b0); // 0xA5 (bit 0 = 1)
        apb_write(ADDR_CTRL,   32'h0000_0001, 4'h1, 1'b0); // start_tx

        // Measure start bit width: from falling edge to rising edge (bit 0 is 1)
        @(negedge tx); t0 = $time;
        @(posedge tx); t1 = $time;
        measured_ns = t1 - t0;
        if (measured_ns != 8680) begin
            $display("    [ERROR] Start bit width = %0d ns (expected 8680 ns)", measured_ns);
            tc_pass = 1'b0;
        end
        // Wait until transmission completes
        repeat (12) #(8680);
        apb_read(ADDR_STAT, 32'h0000_0001, 1'b0, 1'b1, rd); // tx_done = 1
        report_result("TC_TOP_04", "Standard 8N1 TX @ 115200 with Exact 8680 ns Start Bit", tc_pass);

        // =====================================================================
        // TC_TOP_05: TX Data Bit Lengths (5, 6, 7, 8 bits)
        // =====================================================================
        tc_pass = 1'b1;
        // 5-bit: CFG=0x00, TXDATA=0xFF -> only 5 bits sent (5'b11111)
        apb_write(ADDR_CFG, 32'h0000_0000, 4'h1, 1'b0);
        apb_write(ADDR_TXDATA, 32'h0000_00FF, 4'h1, 1'b0);
        fork
            apb_write(ADDR_CTRL, 32'h0000_0001, 4'h1, 1'b0);
            uart_capture_tx(5, 0, 1, 8680.0, cap_byte, cap_par_ok, cap_stop_ok);
        join
        if (cap_byte !== 8'h1F || !cap_stop_ok) begin
            $display("    [ERROR] 5N1 TX mismatch: cap=%h stop=%b", cap_byte, cap_stop_ok);
            tc_pass = 1'b0;
        end
        // 6-bit: CFG=0x01, TXDATA=0xF5 -> only 6 bits sent (6'b110101 = 0x35)
        apb_write(ADDR_CFG, 32'h0000_0001, 4'h1, 1'b0);
        apb_write(ADDR_TXDATA, 32'h0000_00F5, 4'h1, 1'b0);
        fork
            apb_write(ADDR_CTRL, 32'h0000_0001, 4'h1, 1'b0);
            uart_capture_tx(6, 0, 1, 8680.0, cap_byte, cap_par_ok, cap_stop_ok);
        join
        if (cap_byte !== 8'h35 || !cap_stop_ok) begin
            $display("    [ERROR] 6N1 TX mismatch: cap=%h stop=%b", cap_byte, cap_stop_ok);
            tc_pass = 1'b0;
        end
        // 7-bit: CFG=0x02, TXDATA=0xEF -> only 7 bits sent (7'b1101111 = 0x6F)
        apb_write(ADDR_CFG, 32'h0000_0002, 4'h1, 1'b0);
        apb_write(ADDR_TXDATA, 32'h0000_00EF, 4'h1, 1'b0);
        fork
            apb_write(ADDR_CTRL, 32'h0000_0001, 4'h1, 1'b0);
            uart_capture_tx(7, 0, 1, 8680.0, cap_byte, cap_par_ok, cap_stop_ok);
        join
        if (cap_byte !== 8'h6F || !cap_stop_ok) begin
            $display("    [ERROR] 7N1 TX mismatch: cap=%h stop=%b", cap_byte, cap_stop_ok);
            tc_pass = 1'b0;
        end
        report_result("TC_TOP_05", "TX Data Length Masking (5, 6, 7-bit)", tc_pass);

        // =====================================================================
        // TC_TOP_06: TX Parity (Even 7E1=0x1A & Odd 8O1=0x0B)
        // =====================================================================
        tc_pass = 1'b1;
        // 7E1: CFG = 0x1A, data = 0x35 (0110101, 4 ones -> parity bit = 0)
        apb_write(ADDR_CFG, 32'h0000_001A, 4'h1, 1'b0);
        apb_write(ADDR_TXDATA, 32'h0000_0035, 4'h1, 1'b0);
        fork
            apb_write(ADDR_CTRL, 32'h0000_0001, 4'h1, 1'b0);
            uart_capture_tx(7, 2, 1, 8680.0, cap_byte, cap_par_ok, cap_stop_ok);
        join
        if (cap_byte !== 8'h35 || !cap_par_ok || !cap_stop_ok) tc_pass = 1'b0;

        // 8O1: CFG = 0x0B, data = 0xA5 (10100101, 4 ones -> odd parity = 1)
        apb_write(ADDR_CFG, 32'h0000_000B, 4'h1, 1'b0);
        apb_write(ADDR_TXDATA, 32'h0000_00A5, 4'h1, 1'b0);
        fork
            apb_write(ADDR_CTRL, 32'h0000_0001, 4'h1, 1'b0);
            uart_capture_tx(8, 1, 1, 8680.0, cap_byte, cap_par_ok, cap_stop_ok);
        join
        if (cap_byte !== 8'hA5 || !cap_par_ok || !cap_stop_ok) tc_pass = 1'b0;
        report_result("TC_TOP_06", "TX Parity Even (7E1=0x1A) & Odd (8O1=0x0B)", tc_pass);

        // =====================================================================
        // TC_TOP_07: TX 2 Stop Bits (8E2 = 0x1F)
        // =====================================================================
        tc_pass = 1'b1;
        apb_write(ADDR_CFG, 32'h0000_001F, 4'h1, 1'b0); // 8E2
        apb_write(ADDR_TXDATA, 32'h0000_0055, 4'h1, 1'b0);
        fork
            apb_write(ADDR_CTRL, 32'h0000_0001, 4'h1, 1'b0);
            uart_capture_tx(8, 2, 2, 8680.0, cap_byte, cap_par_ok, cap_stop_ok);
        join
        if (cap_byte !== 8'h55 || !cap_par_ok || !cap_stop_ok) tc_pass = 1'b0;
        report_result("TC_TOP_07", "TX 2 Stop Bits Verification (8E2=0x1F)", tc_pass);

        // =====================================================================
        // TC_TOP_08: Back-to-Back TX Transmission (3 Consecutive Bytes)
        // =====================================================================
        tc_pass = 1'b1;
        apb_write(ADDR_CFG, 32'h0000_0003, 4'h1, 1'b0); // 8N1
        // Byte 1
        apb_write(ADDR_TXDATA, 32'h0000_0011, 4'h1, 1'b0);
        fork
            apb_write(ADDR_CTRL, 32'h0000_0001, 4'h1, 1'b0);
            uart_capture_tx(8, 0, 1, 8680.0, cap_byte, cap_par_ok, cap_stop_ok);
        join
        if (cap_byte !== 8'h11) tc_pass = 1'b0;
        // Byte 2
        apb_write(ADDR_TXDATA, 32'h0000_0022, 4'h1, 1'b0);
        fork
            apb_write(ADDR_CTRL, 32'h0000_0001, 4'h1, 1'b0);
            uart_capture_tx(8, 0, 1, 8680.0, cap_byte, cap_par_ok, cap_stop_ok);
        join
        if (cap_byte !== 8'h22) tc_pass = 1'b0;
        // Byte 3
        apb_write(ADDR_TXDATA, 32'h0000_0033, 4'h1, 1'b0);
        fork
            apb_write(ADDR_CTRL, 32'h0000_0001, 4'h1, 1'b0);
            uart_capture_tx(8, 0, 1, 8680.0, cap_byte, cap_par_ok, cap_stop_ok);
        join
        if (cap_byte !== 8'h33) tc_pass = 1'b0;
        report_result("TC_TOP_08", "Back-to-Back Sequential TX Transmission", tc_pass);

        // =====================================================================
        // TC_TOP_09: Standard 8N1 RX Reception
        // =====================================================================
        tc_pass = 1'b1;
        apb_write(ADDR_CFG, 32'h0000_0003, 4'h1, 1'b0); // 8N1
        uart_send_frame(8'h5A, 8, 0, 1, 8680.0, 0, 0, 0);
        repeat (4) @(negedge pclk);
        // Verify STAT rx_done = 1
        apb_read(ADDR_STAT, 32'h0000_0003, 1'b0, 1'b1, rd); // tx_done=1, rx_done=1
        // Read RXDATA
        apb_read(ADDR_RXDATA, 32'h0000_005A, 1'b0, 1'b1, rd);
        // Verify reading RXDATA cleared rx_done
        apb_read(ADDR_STAT, 32'h0000_0001, 1'b0, 1'b1, rd);
        report_result("TC_TOP_09", "Standard 8N1 RX Reception & Flag Auto-Clear", tc_pass);

        // =====================================================================
        // TC_TOP_10: RX Data Bit Lengths (5, 6, 7-bit with Zero Padding)
        // =====================================================================
        tc_pass = 1'b1;
        // 5-bit: send 5'b10101 (0x15)
        apb_write(ADDR_CFG, 32'h0000_0000, 4'h1, 1'b0);
        uart_send_frame(8'h15, 5, 0, 1, 8680.0, 0, 0, 0);
        repeat (4) @(negedge pclk);
        apb_read(ADDR_RXDATA, 32'h0000_0015, 1'b0, 1'b1, rd);

        // 6-bit: send 6'b110011 (0x33)
        apb_write(ADDR_CFG, 32'h0000_0001, 4'h1, 1'b0);
        uart_send_frame(8'h33, 6, 0, 1, 8680.0, 0, 0, 0);
        repeat (4) @(negedge pclk);
        apb_read(ADDR_RXDATA, 32'h0000_0033, 1'b0, 1'b1, rd);

        // 7-bit: send 7'b1010101 (0x55)
        apb_write(ADDR_CFG, 32'h0000_0002, 4'h1, 1'b0);
        uart_send_frame(8'h55, 7, 0, 1, 8680.0, 0, 0, 0);
        repeat (4) @(negedge pclk);
        apb_read(ADDR_RXDATA, 32'h0000_0055, 1'b0, 1'b1, rd);
        report_result("TC_TOP_10", "RX Data Bit Length Zero-Padding (5, 6, 7-bit)", tc_pass);

        // =====================================================================
        // TC_TOP_11: RX 1 vs 2 Stop Bits
        // =====================================================================
        tc_pass = 1'b1;
        // 2 Stop bits: CFG = 8N2 = 0x07
        apb_write(ADDR_CFG, 32'h0000_0007, 4'h1, 1'b0);
        uart_send_frame(8'h99, 8, 0, 2, 8680.0, 0, 0, 0);
        repeat (4) @(negedge pclk);
        apb_read(ADDR_RXDATA, 32'h0000_0099, 1'b0, 1'b1, rd);
        report_result("TC_TOP_11", "RX 2 Stop Bits Verification (8N2)", tc_pass);

        // =====================================================================
        // TC_TOP_12: RX Consecutive Frames (Burst Without Gap)
        // =====================================================================
        tc_pass = 1'b1;
        apb_write(ADDR_CFG, 32'h0000_0003, 4'h1, 1'b0); // 8N1
        fork
            begin
                uart_send_frame(8'h12, 8, 0, 1, 8680.0, 0, 0, 0);
                uart_send_frame(8'h34, 8, 0, 1, 8680.0, 0, 0, 0);
                uart_send_frame(8'h56, 8, 0, 1, 8680.0, 0, 0, 0);
            end
            begin
                // Read frame 1
                wait_rx_done;
                apb_read(ADDR_RXDATA, 32'h0000_0012, 1'b0, 1'b1, rd);
                // Read frame 2
                wait_rx_done;
                apb_read(ADDR_RXDATA, 32'h0000_0034, 1'b0, 1'b1, rd);
                // Read frame 3
                wait_rx_done;
                apb_read(ADDR_RXDATA, 32'h0000_0056, 1'b0, 1'b1, rd);
            end
        join
        report_result("TC_TOP_12", "RX Burst Back-to-Back Frames (No Inter-Frame Gap)", tc_pass);

        // =====================================================================
        // TC_TOP_13: RX Baud Rate Tolerance (+-2%)
        // =====================================================================
        tc_pass = 1'b1;
        // Fast (+2% -> 8510 ns)
        uart_send_frame(8'h69, 8, 0, 1, 8510.0, 0, 0, 0);
        repeat (4) @(negedge pclk);
        apb_read(ADDR_RXDATA, 32'h0000_0069, 1'b0, 1'b1, rd);

        // Slow (-2% -> 8858 ns)
        uart_send_frame(8'h96, 8, 0, 1, 8858.0, 0, 0, 0);
        repeat (4) @(negedge pclk);
        apb_read(ADDR_RXDATA, 32'h0000_0096, 1'b0, 1'b1, rd);
        report_result("TC_TOP_13", "RX Baud Rate Tolerance (+-2.0% Clock Offset)", tc_pass);

        // =====================================================================
        // TC_TOP_14: RX Parity Error Detection & Clear
        // =====================================================================
        tc_pass = 1'b1;
        apb_write(ADDR_CFG, 32'h0000_001B, 4'h1, 1'b0); // 8E1 (CFG=0x1B)
        // Send with inverted parity
        uart_send_frame(8'hA5, 8, 2, 1, 8680.0, 1, 0, 0);
        repeat (4) @(negedge pclk);
        // STAT bit 2 = parity_err, bit 1 = rx_done, bit 0 = tx_done -> 32'h07
        apb_read(ADDR_STAT, 32'h0000_0007, 1'b0, 1'b1, rd);
        // Reading RXDATA returns byte and clears error flags
        apb_read(ADDR_RXDATA, 32'h0000_00A5, 1'b0, 1'b1, rd);
        apb_read(ADDR_STAT, 32'h0000_0001, 1'b0, 1'b1, rd);
        report_result("TC_TOP_14", "RX Parity Error Detection & Clearing", tc_pass);

        // =====================================================================
        // TC_TOP_15: RX Frame Error on Stop 1
        // =====================================================================
        tc_pass = 1'b1;
        apb_write(ADDR_CFG, 32'h0000_0003, 4'h1, 1'b0); // 8N1
        // Send frame with stop1 corrupted to 0
        uart_send_frame(8'h77, 8, 0, 1, 8680.0, 0, 1, 0);
        repeat (4) @(negedge pclk);
        // STAT bit 6 = frame_err (0x40), bit 1 = rx_done (0x02), bit 0 = tx_done (0x01) -> 0x43
        apb_read(ADDR_STAT, 32'h0000_0043, 1'b0, 1'b1, rd);
        apb_read(ADDR_RXDATA, 32'h0000_0077, 1'b0, 1'b1, rd);
        // Subsequent good frame recovers cleanly
        uart_send_frame(8'h88, 8, 0, 1, 8680.0, 0, 0, 0);
        repeat (4) @(negedge pclk);
        apb_read(ADDR_RXDATA, 32'h0000_0088, 1'b0, 1'b1, rd);
        report_result("TC_TOP_15", "RX Frame Error on Stop 1 & Clean Recovery", tc_pass);

        // =====================================================================
        // TC_TOP_16: RX Frame Error on Stop 2 (8N2)
        // =====================================================================
        tc_pass = 1'b1;
        apb_write(ADDR_CFG, 32'h0000_0007, 4'h1, 1'b0); // 8N2
        // Send with stop1=1, stop2=0
        uart_send_frame(8'hCC, 8, 0, 2, 8680.0, 0, 0, 1);
        repeat (4) @(negedge pclk);
        apb_read(ADDR_STAT, 32'h0000_0043, 1'b0, 1'b1, rd);
        apb_read(ADDR_RXDATA, 32'h0000_00CC, 1'b0, 1'b1, rd);
        report_result("TC_TOP_16", "RX Frame Error on Stop 2 (8N2)", tc_pass);

        // =====================================================================
        // TC_TOP_17: RX Overrun Error (Keep Old Byte)
        // =====================================================================
        tc_pass = 1'b1;
        apb_write(ADDR_CFG, 32'h0000_0003, 4'h1, 1'b0); // 8N1
        // Send byte A
        uart_send_frame(8'hAA, 8, 0, 1, 8680.0, 0, 0, 0);
        repeat (4) @(negedge pclk);
        // Do NOT read RXDATA, send byte B
        uart_send_frame(8'hBB, 8, 0, 1, 8680.0, 0, 0, 0);
        repeat (4) @(negedge pclk);
        // STAT bit 7 = overrun (0x80), rx_done (0x02), tx_done (0x01) -> 0x83
        apb_read(ADDR_STAT, 32'h0000_0083, 1'b0, 1'b1, rd);
        // Reading RXDATA preserves byte A (old byte)
        apb_read(ADDR_RXDATA, 32'h0000_00AA, 1'b0, 1'b1, rd);
        // Error cleared
        apb_read(ADDR_STAT, 32'h0000_0001, 1'b0, 1'b1, rd);
        report_result("TC_TOP_17", "RX Overrun Handling & Buffer Preservation", tc_pass);

        // =====================================================================
        // TC_TOP_18: RX Glitch Rejection (< 0.4 bit width)
        // =====================================================================
        tc_pass = 1'b1;
        // Inject narrow 3-cycle glitch (120 ns)
        rx = 1'b0;
        repeat (3) @(negedge pclk);
        rx = 1'b1;
        // Wait at least 1 bit time for receiver to filter glitch at tick 8 and return to IDLE
        #(8680);
        repeat (4) @(negedge pclk);
        // Verify STAT is clean (no false rx_done)
        apb_read(ADDR_STAT, 32'h0000_0001, 1'b0, 1'b1, rd);
        // Follow with valid frame
        uart_send_frame(8'hEE, 8, 0, 1, 8680.0, 0, 0, 0);
        repeat (4) @(negedge pclk);
        apb_read(ADDR_RXDATA, 32'h0000_00EE, 1'b0, 1'b1, rd);
        report_result("TC_TOP_18", "RX Glitch Rejection on Idle Line", tc_pass);

        // =====================================================================
        // TC_TOP_19: CTS Flow Control (Wait CTS High)
        // =====================================================================
        tc_pass = 1'b1;
        cts_n = 1'b1; // Deassert CTS (active-low -> not ready)
        repeat (4) @(negedge pclk);
        apb_write(ADDR_TXDATA, 32'h0000_0033, 4'h1, 1'b0);
        apb_write(ADDR_CTRL,   32'h0000_0001, 4'h1, 1'b0); // start_tx
        repeat (10) @(negedge pclk);
        // Line tx must remain high (not transmitting)
        if (tx !== 1'b1) tc_pass = 1'b0;
        // STAT[0] tx_done must be 0 (busy / pending)
        apb_read(ADDR_STAT, 32'h0000_0000, 1'b0, 1'b1, rd);
        // APB write to TXDATA must fail with E3
        apb_write(ADDR_TXDATA, 32'h0000_0055, 4'h1, 1'b1);
        report_result("TC_TOP_19", "CTS Hardware Flow Control Block & E3 Protection", tc_pass);

        // =====================================================================
        // TC_TOP_20: CTS Release Transmission
        // =====================================================================
        tc_pass = 1'b1;
        fork
            begin
                #100; cts_n = 1'b0; // Release CTS
            end
            begin
                uart_capture_tx(8, 0, 1, 8680.0, cap_byte, cap_par_ok, cap_stop_ok);
            end
        join
        if (cap_byte !== 8'h33) tc_pass = 1'b0;
        repeat (4) @(negedge pclk);
        apb_read(ADDR_STAT, 32'h0000_0001, 1'b0, 1'b1, rd);
        report_result("TC_TOP_20", "CTS Release & 2FF Synchronizer Handshake", tc_pass);

        // =====================================================================
        // TC_TOP_21: CTS Asserted Mid-Frame (Current Frame Uninterrupted)
        // =====================================================================
        tc_pass = 1'b1;
        apb_write(ADDR_TXDATA, 32'h0000_0055, 4'h1, 1'b0);
        fork
            begin
                apb_write(ADDR_CTRL, 32'h0000_0001, 4'h1, 1'b0);
            end
            begin
                @(negedge tx); // Start bit falls
                #(8680 * 2);   // Mid-data
                cts_n = 1'b1;  // Assert CTS high
            end
            begin
                uart_capture_tx(8, 0, 1, 8680.0, cap_byte, cap_par_ok, cap_stop_ok);
            end
        join
        if (cap_byte !== 8'h55 || !cap_stop_ok) tc_pass = 1'b0;
        cts_n = 1'b0; // Restore CTS
        repeat (4) @(negedge pclk);
        report_result("TC_TOP_21", "CTS Asserted Mid-Frame (No Truncation)", tc_pass);

        // =====================================================================
        // TC_TOP_22: RTS Hardware Flow Control
        // =====================================================================
        tc_pass = 1'b1;
        // Buffer empty & rx enabled -> rts_n = 0
        if (rts_n !== 1'b0) tc_pass = 1'b0;
        // Receive byte -> rx_done=1 -> rts_n = 1
        uart_send_frame(8'h44, 8, 0, 1, 8680.0, 0, 0, 0);
        repeat (4) @(negedge pclk);
        if (rts_n !== 1'b1) tc_pass = 1'b0;
        // Read byte -> buffer empty -> rts_n = 0
        apb_read(ADDR_RXDATA, 32'h0000_0044, 1'b0, 1'b1, rd);
        if (rts_n !== 1'b0) tc_pass = 1'b0;
        // Disable RX (CFG bit 6 = 1) -> rts_n = 1
        apb_write(ADDR_CFG, 32'h0000_0043, 4'h1, 1'b0);
        if (rts_n !== 1'b1) tc_pass = 1'b0;
        // Re-enable RX -> rts_n = 0
        apb_write(ADDR_CFG, 32'h0000_0003, 4'h1, 1'b0);
        if (rts_n !== 1'b0) tc_pass = 1'b0;
        report_result("TC_TOP_22", "RTS Handshake Output (rx_done & rx_dis Gating)", tc_pass);

        // =====================================================================
        // TC_TOP_23: TX Interrupt (Level-Sensitive)
        // =====================================================================
        tc_pass = 1'b1;
        // Enable TX IRQ (IER bit 0 = 1)
        apb_write(ADDR_IER, 32'h0000_0001, 4'h1, 1'b0);
        repeat (3) @(negedge pclk);
        if (irq !== 1'b1) tc_pass = 1'b0; // tx_done is 1 -> irq must be 1
        // Start TX -> tx_done becomes 0 -> irq drops to 0
        apb_write(ADDR_TXDATA, 32'h0000_0012, 4'h1, 1'b0);
        apb_write(ADDR_CTRL,   32'h0000_0001, 4'h1, 1'b0);
        repeat (4) @(negedge pclk);
        if (irq !== 1'b0) tc_pass = 1'b0;
        // Wait completion -> irq rises to 1
        repeat (12) #(8680);
        repeat (4) @(negedge pclk);
        if (irq !== 1'b1) tc_pass = 1'b0;
        apb_write(ADDR_IER, 32'h0000_0000, 4'h1, 1'b0); // Disable IRQ
        repeat (3) @(negedge pclk);
        if (irq !== 1'b0) tc_pass = 1'b0;
        report_result("TC_TOP_23", "TX Level Interrupt Assertion & Deassertion", tc_pass);

        // =====================================================================
        // TC_TOP_24: RX Interrupt (Level-Sensitive)
        // =====================================================================
        tc_pass = 1'b1;
        apb_write(ADDR_IER, 32'h0000_0002, 4'h1, 1'b0); // Enable RX IRQ
        if (irq !== 1'b0) tc_pass = 1'b0;
        uart_send_frame(8'h7E, 8, 0, 1, 8680.0, 0, 0, 0);
        repeat (4) @(negedge pclk);
        if (irq !== 1'b1) tc_pass = 1'b0; // rx_done=1 -> irq=1
        // Reading STAT does NOT clear IRQ
        apb_read(ADDR_STAT, 32'h0000_0003, 1'b0, 1'b1, rd);
        if (irq !== 1'b1) tc_pass = 1'b0;
        // Reading RXDATA clears rx_done -> irq=0 within 2 cycles
        apb_read(ADDR_RXDATA, 32'h0000_007E, 1'b0, 1'b1, rd);
        repeat (2) @(negedge pclk);
        if (irq !== 1'b0) tc_pass = 1'b0;
        apb_write(ADDR_IER, 32'h0000_0000, 4'h1, 1'b0);
        report_result("TC_TOP_24", "RX Level Interrupt & Auto-Deassertion on Read", tc_pass);

        // =====================================================================
        // TC_TOP_25: Error Interrupt (Parity, Frame, Overrun)
        // =====================================================================
        tc_pass = 1'b1;
        apb_write(ADDR_IER, 32'h0000_0004, 4'h1, 1'b0); // Enable Error IRQ
        // 1. Parity error
        apb_write(ADDR_CFG, 32'h0000_001B, 4'h1, 1'b0); // 8E1
        uart_send_frame(8'hA5, 8, 2, 1, 8680.0, 1, 0, 0);
        repeat (4) @(negedge pclk);
        if (irq !== 1'b1) tc_pass = 1'b0;
        apb_read(ADDR_RXDATA, 32'h0000_00A5, 1'b0, 1'b1, rd);
        repeat (2) @(negedge pclk);
        if (irq !== 1'b0) tc_pass = 1'b0;

        // 2. Frame error
        apb_write(ADDR_CFG, 32'h0000_0003, 4'h1, 1'b0); // 8N1
        uart_send_frame(8'h11, 8, 0, 1, 8680.0, 0, 1, 0);
        repeat (4) @(negedge pclk);
        if (irq !== 1'b1) tc_pass = 1'b0;
        apb_read(ADDR_RXDATA, 32'h0000_0011, 1'b0, 1'b1, rd);
        repeat (2) @(negedge pclk);
        if (irq !== 1'b0) tc_pass = 1'b0;

        apb_write(ADDR_IER, 32'h0000_0000, 4'h1, 1'b0);
        report_result("TC_TOP_25", "Error Level Interrupt for Parity/Frame Errors", tc_pass);

        // =====================================================================
        // TC_TOP_26: Multi-Source IRQ Masking & Arbitration
        // =====================================================================
        tc_pass = 1'b1;
        // Enable both TX and RX IRQ: IER = 0x03
        apb_write(ADDR_IER, 32'h0000_0003, 4'h1, 1'b0);
        repeat (2) @(negedge pclk);
        // TX is idle -> irq=1
        if (irq !== 1'b1) tc_pass = 1'b0;
        // Disable TX IRQ, keep RX IRQ -> IER = 0x02
        apb_write(ADDR_IER, 32'h0000_0002, 4'h1, 1'b0);
        repeat (2) @(negedge pclk);
        if (irq !== 1'b0) tc_pass = 1'b0;
        // Receive byte -> rx_done=1 -> irq=1
        uart_send_frame(8'h33, 8, 0, 1, 8680.0, 0, 0, 0);
        repeat (4) @(negedge pclk);
        if (irq !== 1'b1) tc_pass = 1'b0;
        // Re-enable TX IRQ -> IER = 0x03 (both sources active)
        apb_write(ADDR_IER, 32'h0000_0003, 4'h1, 1'b0);
        repeat (2) @(negedge pclk);
        if (irq !== 1'b1) tc_pass = 1'b0;
        // Read RXDATA -> rx_done clears, but TX idle remains -> irq stays 1!
        apb_read(ADDR_RXDATA, 32'h0000_0033, 1'b0, 1'b1, rd);
        repeat (2) @(negedge pclk);
        if (irq !== 1'b1) tc_pass = 1'b0;
        apb_write(ADDR_IER, 32'h0000_0000, 4'h1, 1'b0);
        repeat (2) @(negedge pclk);
        if (irq !== 1'b0) tc_pass = 1'b0;
        report_result("TC_TOP_26", "Multi-Source IRQ Masking & Persistence", tc_pass);

        // =====================================================================
        // TC_TOP_27: Soft Reset During Active TX
        // =====================================================================
        tc_pass = 1'b1;
        apb_write(ADDR_CFG,    32'h0000_0003, 4'h1, 1'b0);
        apb_write(ADDR_TXDATA, 32'h0000_00A5, 4'h1, 1'b0);
        apb_write(ADDR_CTRL,   32'h0000_0001, 4'h1, 1'b0);
        @(negedge tx); // wait until TX starts
        #(8680 * 2);   // mid-frame
        // Issue Soft Reset: CTRL bit 8 = 1 (pstrb = 4'b0011)
        apb_write(ADDR_CTRL,   32'h0000_0100, 4'h3, 1'b0);
        #1;
        if (tx !== 1'b1) tc_pass = 1'b0; // Line aborted immediately to 1
        repeat (3) @(negedge pclk);
        // Verify registers reset to defaults
        apb_read(ADDR_CFG,  32'h0000_0000, 1'b0, 1'b1, rd);
        apb_read(ADDR_STAT, 32'h0000_0001, 1'b0, 1'b1, rd);
        apb_read(ADDR_BAUD, 32'h0000_900D, 1'b0, 1'b1, rd);
        report_result("TC_TOP_27", "Soft Reset Frame Abort During Active TX", tc_pass);

        // =====================================================================
        // TC_TOP_28: Soft Reset During Error State
        // =====================================================================
        tc_pass = 1'b1;
        apb_write(ADDR_CFG, 32'h0000_001B, 4'h1, 1'b0);
        uart_send_frame(8'h55, 8, 2, 1, 8680.0, 1, 0, 0); // Parity error
        repeat (4) @(negedge pclk);
        apb_read(ADDR_STAT, 32'h0000_0007, 1'b0, 1'b1, rd);
        // Issue Soft Reset
        apb_write(ADDR_CTRL, 32'h0000_0100, 4'h3, 1'b0);
        repeat (3) @(negedge pclk);
        apb_read(ADDR_STAT, 32'h0000_0001, 1'b0, 1'b1, rd); // Flags wiped
        report_result("TC_TOP_28", "Soft Reset Clears Pending Error Flags", tc_pass);

        // =====================================================================
        // TC_TOP_29: Soft Reset Priority Over Start TX (Concurrent CTRL = 0x101)
        // =====================================================================
        tc_pass = 1'b1;
        apb_write(ADDR_CFG,    32'h0000_0003, 4'h1, 1'b0);
        apb_write(ADDR_TXDATA, 32'h0000_0055, 4'h1, 1'b0);
        // Write CTRL with soft_rst (bit 8) AND start_tx (bit 0) simultaneously
        apb_write(ADDR_CTRL,   32'h0000_0101, 4'h3, 1'b0); // No error expected!
        #1;
        if (tx !== 1'b1) tc_pass = 1'b0; // No transmission started
        repeat (3) @(negedge pclk);
        if (tx !== 1'b1) tc_pass = 1'b0;
        // Bus recovers by cycle 3
        apb_read(ADDR_STAT, 32'h0000_0001, 1'b0, 1'b1, rd);
        report_result("TC_TOP_29", "Soft Reset Priority Over Concurrent start_tx", tc_pass);

        // =====================================================================
        // TC_TOP_30: Full Loopback (TX -> RX)
        // =====================================================================
        tc_pass = 1'b1;
        loopback_en = 1'b1;
        apb_write(ADDR_CFG,    32'h0000_0003, 4'h1, 1'b0); // 8N1
        apb_write(ADDR_TXDATA, 32'h0000_004B, 4'h1, 1'b0);
        apb_write(ADDR_CTRL,   32'h0000_0001, 4'h1, 1'b0);
        // Wait for loopback to complete
        repeat (12) #(8680);
        repeat (4) @(negedge pclk);
        apb_read(ADDR_RXDATA, 32'h0000_004B, 1'b0, 1'b1, rd);
        loopback_en = 1'b0;
        report_result("TC_TOP_30", "Closed-Loop External Loopback (TX -> RX)", tc_pass);

        // =====================================================================
        // TC_TOP_31: 7 Mandatory Baud Rates Verification
        // =====================================================================
        tc_pass = 1'b1;
        // Test 115200 (Q=217, 8680 ns)
        apb_write(ADDR_BAUD, 32'h0000_900D, 4'h3, 1'b0);
        apb_write(ADDR_TXDATA, 32'h0000_00A5, 4'h1, 1'b0);
        apb_write(ADDR_CTRL, 32'h0000_0001, 4'h1, 1'b0);
        @(negedge tx); t0 = $time; @(posedge tx); t1 = $time;
        if ((t1 - t0) != 8680) tc_pass = 1'b0;
        repeat (12) #(8680);

        // Test 57600 (BAUD=0x201B, Q=434, 17360 ns)
        apb_write(ADDR_BAUD, 32'h0000_201B, 4'h3, 1'b0);
        apb_write(ADDR_TXDATA, 32'h0000_00A5, 4'h1, 1'b0);
        apb_write(ADDR_CTRL, 32'h0000_0001, 4'h1, 1'b0);
        @(negedge tx); t0 = $time; @(posedge tx); t1 = $time;
        if ((t1 - t0) != 17360) tc_pass = 1'b0;
        repeat (12) #(17360);

        // Test 38400 (BAUD=0xB028, Q=651, 26040 ns)
        apb_write(ADDR_BAUD, 32'h0000_B028, 4'h3, 1'b0);
        apb_write(ADDR_TXDATA, 32'h0000_00A5, 4'h1, 1'b0);
        apb_write(ADDR_CTRL, 32'h0000_0001, 4'h1, 1'b0);
        @(negedge tx); t0 = $time; @(posedge tx); t1 = $time;
        if ((t1 - t0) != 26040) tc_pass = 1'b0;
        repeat (12) #(26040);

        // Test 19200 (BAUD=0x6051, Q=1302, 52080 ns)
        apb_write(ADDR_BAUD, 32'h0000_6051, 4'h3, 1'b0);
        apb_write(ADDR_TXDATA, 32'h0000_00A5, 4'h1, 1'b0);
        apb_write(ADDR_CTRL, 32'h0000_0001, 4'h1, 1'b0);
        @(negedge tx); t0 = $time; @(posedge tx); t1 = $time;
        if ((t1 - t0) != 52080) tc_pass = 1'b0;
        repeat (12) #(52080);

        // Test 9600 (BAUD=0xC0A2, Q=2604, 104160 ns)
        apb_write(ADDR_BAUD, 32'h0000_C0A2, 4'h3, 1'b0);
        apb_write(ADDR_TXDATA, 32'h0000_00A5, 4'h1, 1'b0);
        apb_write(ADDR_CTRL, 32'h0000_0001, 4'h1, 1'b0);
        @(negedge tx); t0 = $time; @(posedge tx); t1 = $time;
        if ((t1 - t0) != 104160) tc_pass = 1'b0;
        repeat (12) #(104160);

        // Restore BAUD = 0x900D
        apb_write(ADDR_BAUD, 32'h0000_900D, 4'h3, 1'b0);
        report_result("TC_TOP_31", "Mandatory Baud Rates Verification (Exact Bit Times)", tc_pass);

        // =====================================================================
        // TC_TOP_32: High Baud Rates Verification (230400, 460800, 921600)
        // =====================================================================
        tc_pass = 1'b1;
        // 230400 (BAUD = 0xD006, Q=109, 4360 ns)
        apb_write(ADDR_BAUD, 32'h0000_D006, 4'h3, 1'b0);
        apb_write(ADDR_TXDATA, 32'h0000_00A5, 4'h1, 1'b0);
        apb_write(ADDR_CTRL, 32'h0000_0001, 4'h1, 1'b0);
        @(negedge tx); t0 = $time; @(posedge tx); t1 = $time;
        if ((t1 - t0) != 4360) tc_pass = 1'b0;
        repeat (12) #(4360);

        // 460800 (BAUD = 0x6003, Q=54, 2160 ns)
        apb_write(ADDR_BAUD, 32'h0000_6003, 4'h3, 1'b0);
        apb_write(ADDR_TXDATA, 32'h0000_00A5, 4'h1, 1'b0);
        apb_write(ADDR_CTRL, 32'h0000_0001, 4'h1, 1'b0);
        @(negedge tx); t0 = $time; @(posedge tx); t1 = $time;
        if ((t1 - t0) != 2160) tc_pass = 1'b0;
        repeat (12) #(2160);

        // 921600 (BAUD = 0xB001, Q=27, 1080 ns)
        apb_write(ADDR_BAUD, 32'h0000_B001, 4'h3, 1'b0);
        apb_write(ADDR_TXDATA, 32'h0000_00A5, 4'h1, 1'b0);
        apb_write(ADDR_CTRL, 32'h0000_0001, 4'h1, 1'b0);
        @(negedge tx); t0 = $time; @(posedge tx); t1 = $time;
        if ((t1 - t0) != 1080) tc_pass = 1'b0;
        repeat (12) #(1080);

        apb_write(ADDR_BAUD, 32'h0000_900D, 4'h3, 1'b0);
        report_result("TC_TOP_32", "High Baud Rates Verification (Up to 921,600 bps)", tc_pass);

        // =====================================================================
        // TC_TOP_33: Multi-Configuration Frame Matrix (24 Combinations Loopback)
        // =====================================================================
        tc_pass = 1'b1;
        loopback_en = 1'b1;
        for (bit_len = 5; bit_len <= 8; bit_len = bit_len + 1) begin
            for (p_mode = 0; p_mode <= 2; p_mode = p_mode + 1) begin
                for (s_bits = 1; s_bits <= 2; s_bits = s_bits + 1) begin
                    apb_write(ADDR_CFG, {25'd0, make_cfg(bit_len, s_bits, p_mode, 1'b0, 1'b0)}, 4'h1, 1'b0);
                    apb_write(ADDR_TXDATA, 32'h0000_0055, 4'h1, 1'b0);
                    apb_write(ADDR_CTRL, 32'h0000_0001, 4'h1, 1'b0);
                    repeat (14) #(8680);
                    repeat (4) @(negedge pclk);
                    apb_read(ADDR_RXDATA, 0, 1'b0, 1'b0, rd);
                    case (bit_len)
                        5: if (rd[7:0] !== 8'h15) tc_pass = 1'b0;
                        6: if (rd[7:0] !== 8'h15) tc_pass = 1'b0;
                        7: if (rd[7:0] !== 8'h55) tc_pass = 1'b0;
                        8: if (rd[7:0] !== 8'h55) tc_pass = 1'b0;
                    endcase
                end
            end
        end
        loopback_en = 1'b0;
        report_result("TC_TOP_33", "24 UART Frame Configurations Coverage Matrix", tc_pass);

        // =====================================================================
        // TC_TOP_34: APB Protocol Errors E1 & E2
        // =====================================================================
        tc_pass = 1'b1;
        // E1: Unaligned address (paddr = 0x001)
        apb_read(12'h001, 0, 1'b1, 1'b0, rd);
        apb_write(12'h002, 32'h1234, 4'hF, 1'b1);
        // E1: Out of range address (paddr = 0x040)
        apb_read(12'h040, 0, 1'b1, 1'b0, rd);
        apb_write(12'h100, 32'h5678, 4'hF, 1'b1);
        // E2: Write to RO registers
        apb_write(ADDR_RXDATA, 32'hFFFF_FFFF, 4'hF, 1'b1);
        apb_write(ADDR_STAT,   32'hFFFF_FFFF, 4'hF, 1'b1);
        report_result("TC_TOP_34", "APB Errors E1 (Unaligned/Unmapped) & E2 (Write to RO)", tc_pass);

        // =====================================================================
        // TC_TOP_35: APB Protocol Errors E3 & E4
        // =====================================================================
        tc_pass = 1'b1;
        apb_write(ADDR_CFG,    32'h0000_0003, 4'h1, 1'b0);
        apb_write(ADDR_TXDATA, 32'h0000_00A5, 4'h1, 1'b0);
        apb_write(ADDR_CTRL,   32'h0000_0001, 4'h1, 1'b0); // Start TX
        @(negedge pclk);
        // While busy:
        // E3: Write TXDATA or start_tx
        apb_write(ADDR_TXDATA, 32'h0000_0055, 4'h1, 1'b1);
        apb_write(ADDR_CTRL,   32'h0000_0001, 4'h1, 1'b1);
        // E4: Write CFG or BAUD
        apb_write(ADDR_CFG,    32'h0000_0000, 4'h1, 1'b1);
        apb_write(ADDR_BAUD,   32'h0000_128B, 4'h3, 1'b1);
        repeat (12) #(8680);
        report_result("TC_TOP_35", "APB Errors E3 (TX Busy) & E4 (CFG/BAUD Busy)", tc_pass);

        // =====================================================================
        // TC_TOP_36: APB Protocol Error E5 (Illegal div_int == 0 on Merge)
        // =====================================================================
        tc_pass = 1'b1;
        // Current BAUD = 0x900D (div_int = 13, div_frac = 9)
        // Strobe byte 0 with 0 -> sets div_int[7:0] to 0, since div_int[11:8]=0, new div_int=0 -> E5!
        apb_write(ADDR_BAUD, 32'h0000_0000, 4'h1, 1'b1);
        // Verify BAUD was not changed
        apb_read(ADDR_BAUD, 32'h0000_900D, 1'b0, 1'b1, rd);

        // Now set BAUD = 0x910D (div_int = 0x10D)
        apb_write(ADDR_BAUD, 32'h0000_910D, 4'h3, 1'b0);
        // Strobe byte 0 with 0 -> new BAUD = 0x9100 (div_int = 0x100 != 0) -> Valid!
        apb_write(ADDR_BAUD, 32'h0000_0000, 4'h1, 1'b0);
        apb_read(ADDR_BAUD, 32'h0000_9100, 1'b0, 1'b1, rd);
        // Restore default
        apb_write(ADDR_BAUD, 32'h0000_900D, 4'h3, 1'b0);
        report_result("TC_TOP_36", "APB Error E5 (div_int=0 Rejection on Byte Strobe Merge)", tc_pass);

        // =====================================================================
        // FINAL SUMMARY REPORT
        // =====================================================================
        $display("\n==================================================================");
        $display("   FINAL TOP-LEVEL VERIFICATION REPORT FOR apb_uart               ");
        $display("==================================================================");
        $display("   Total Test Groups Executed : %0d", total_tests);
        $display("   Total Passed               : %0d", total_passed);
        $display("   Total Failed               : %0d", total_failed);
        if (total_failed == 0) begin
            $display("   >>> ALL 36 TOP-LEVEL TESTCASES PASSED PERFECTLY (100%%)! <<<");
        end else begin
            $display("   >>> VERIFICATION FAILED WITH %0d ERRORS! <<<", total_failed);
            $fatal(1, "Top-level verification encountered failures");
        end
        $display("==================================================================\n");

        $finish;
    end

    // Watchdog Timer (200 ms simulation time)
    initial begin
        #200_000_000;
        $fatal(1, "WATCHDOG TIMEOUT: Simulation exceeded 200 ms!");
    end

endmodule
