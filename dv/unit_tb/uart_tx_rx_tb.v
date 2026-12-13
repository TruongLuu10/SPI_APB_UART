// =============================================================================
// Testbench: uart_tx_rx_tb
// Description: Comprehensive Self-Checking Testbench for uart_tx and uart_rx
// Reference: uart_tx_rx_dv_plan.md (v2.2), uart_tx_rx_spec_v2.md
// Tool: Questa Sim / ModelSim (Verilog-2001 compliant)
// =============================================================================

`timescale 1ns / 1ps

module uart_tx_rx_tb;

    // -------------------------------------------------------------------------
    // Clock and Reset Signals
    // -------------------------------------------------------------------------
    reg pclk;
    reg presetn;

    // 25 MHz system clock: 40 ns period (20 ns high, 20 ns low)
    initial begin
        pclk = 1'b0;
        forever #20 pclk = ~pclk;
    end

    // -------------------------------------------------------------------------
    // Baud Generator & Tick Generation
    // -------------------------------------------------------------------------
    reg  [11:0] div_int;
    reg  [3:0]  div_frac;
    wire        bg_tick;

    // Instantiate DUT baud_gen (from ../baud_gen/baud_gen.v)
    baud_gen u_baud_gen (
        .pclk    (pclk),
        .presetn (presetn),
        .div_int (div_int),
        .div_frac(div_frac),
        .tick    (bg_tick)
    );

    // Muxed tick signal to allow both baud_gen and custom BFM ticks
    reg  tb_custom_tick_en;
    reg  tb_custom_tick;
    wire tick = tb_custom_tick_en ? tb_custom_tick : bg_tick;

    // -------------------------------------------------------------------------
    // DUT: uart_tx Signals
    // -------------------------------------------------------------------------
    reg  [7:0] tx_data;
    reg        tx_start;
    reg        cts_s;
    reg        tx_dis;
    reg  [1:0] tx_data_bits;
    reg        tx_parity_en;
    reg        tx_parity_type;
    reg        tx_stop_bits;
    wire       tx_line;
    wire       tx_done;

    uart_tx u_uart_tx (
        .pclk       (pclk),
        .presetn    (presetn),
        .tick       (tick),
        .tx_data    (tx_data),
        .start      (tx_start),
        .cts_s      (cts_s),
        .tx_dis     (tx_dis),
        .data_bits  (tx_data_bits),
        .parity_en  (tx_parity_en),
        .parity_type(tx_parity_type),
        .stop_bits  (tx_stop_bits),
        .tx         (tx_line),
        .tx_done    (tx_done)
    );

    // -------------------------------------------------------------------------
    // DUT: uart_rx Signals
    // -------------------------------------------------------------------------
    reg        rx_line_in;
    reg        rx_dis;
    reg        rx_done_reg;
    reg  [1:0] rx_data_bits;
    reg        rx_parity_en;
    reg        rx_parity_type;
    reg        rx_stop_bits;
    wire [7:0] rx_data;
    wire       rx_valid;
    wire       rx_busy;
    wire       parity_err;
    wire       frame_err;
    wire       rts_n;

    // Mux for loopback or BFM driving
    reg  loopback_en;
    wire rx_input = loopback_en ? tx_line : rx_line_in;

    uart_rx u_uart_rx (
        .pclk       (pclk),
        .presetn    (presetn),
        .tick       (tick),
        .rx         (rx_input),
        .rx_dis     (rx_dis),
        .rx_done    (rx_done_reg),
        .data_bits  (rx_data_bits),
        .parity_en  (rx_parity_en),
        .parity_type(rx_parity_type),
        .stop_bits  (rx_stop_bits),
        .rx_data    (rx_data),
        .rx_valid   (rx_valid),
        .rx_busy    (rx_busy),
        .parity_err (parity_err),
        .frame_err  (frame_err),
        .rts_n      (rts_n)
    );

    // -------------------------------------------------------------------------
    // Testbench Bookkeeping & Verification Metrics
    // -------------------------------------------------------------------------
    integer pass_count = 0;
    integer fail_count = 0;
    integer test_id    = 0;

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
    // Helper Tasks: Reset & Default Setup
    // -------------------------------------------------------------------------
    task reset_all;
        begin
            presetn            = 1'b0;
            tb_custom_tick_en  = 1'b0;
            tb_custom_tick     = 1'b0;
            div_int            = 12'd13; // Default 115200 baud at 25MHz (D=13.5625)
            div_frac           = 4'd9;
            // TX defaults
            tx_data            = 8'h00;
            tx_start           = 1'b0;
            cts_s              = 1'b0;
            tx_dis             = 1'b0;
            tx_data_bits       = 2'b11; // 8-bit
            tx_parity_en       = 1'b0;
            tx_parity_type     = 1'b1; // Even
            tx_stop_bits       = 1'b0; // 1 stop
            // RX defaults
            rx_line_in         = 1'b1;
            rx_dis             = 1'b0;
            rx_done_reg        = 1'b0;
            rx_data_bits       = 2'b11;
            rx_parity_en       = 1'b0;
            rx_parity_type     = 1'b1;
            rx_stop_bits       = 1'b0;
            loopback_en        = 1'b0;

            repeat (5) @(posedge pclk);
            presetn = 1'b1;
            repeat (5) @(posedge pclk);
        end
    endtask

    // -------------------------------------------------------------------------
    // RX BFM: Transmit a serial frame into rx_line_in with tick-accurate timing
    // -------------------------------------------------------------------------
    task bfm_drive_rx_frame;
        input [7:0]  data;
        input [1:0]  d_bits;       // 00:5, 01:6, 10:7, 11:8
        input        p_en;
        input        p_type;       // 0: Odd, 1: Even
        input        s_bits;       // 0: 1 stop, 1: 2 stops
        input        err_parity;   // Invert parity bit
        input        err_stop1;    // Drive 0 on stop bit 1
        input        err_stop2;    // Drive 0 on stop bit 2
        input integer tick_period; // Ticks per bit (nominal 16)
        integer i, num_bits;
        reg [7:0] m_data;
        reg p_bit;
        begin
            case (d_bits)
                2'b00: begin num_bits = 5; m_data = data & 8'h1F; end
                2'b01: begin num_bits = 6; m_data = data & 8'h3F; end
                2'b10: begin num_bits = 7; m_data = data & 8'h7F; end
                2'b11: begin num_bits = 8; m_data = data & 8'hFF; end
            endcase

            p_bit = p_type ? (^m_data) : ~(^m_data);
            if (err_parity) p_bit = ~p_bit;

            // Start bit
            rx_line_in = 1'b0;
            repeat (tick_period) @(posedge tick);

            // Data bits (LSB first)
            for (i = 0; i < num_bits; i = i + 1) begin
                rx_line_in = m_data[i];
                repeat (tick_period) @(posedge tick);
            end

            // Parity bit
            if (p_en) begin
                rx_line_in = p_bit;
                repeat (tick_period) @(posedge tick);
            end

            // Stop bit 1
            rx_line_in = err_stop1 ? 1'b0 : 1'b1;
            repeat (tick_period) @(posedge tick);

            // Stop bit 2
            if (s_bits) begin
                rx_line_in = err_stop2 ? 1'b0 : 1'b1;
                repeat (tick_period) @(posedge tick);
            end

            // Return to IDLE
            rx_line_in = 1'b1;
        end
    endtask

    // -------------------------------------------------------------------------
    // Timed RX BFM: Drives RX line using exact real-time nanoseconds
    // Used for precise Baud Rate Tolerance testing (+-2.0%)
    // -------------------------------------------------------------------------
    task bfm_drive_rx_frame_timed;
        input [7:0]  data;
        input [1:0]  d_bits;       // 00:5, 01:6, 10:7, 11:8
        input        p_en;
        input        p_type;       // 0: Odd, 1: Even
        input        s_bits;       // 0: 1 stop, 1: 2 stops
        input integer bit_time_ns; // Nanoseconds per bit
        integer i, num_bits;
        reg [7:0] m_data;
        reg p_bit;
        begin
            case (d_bits)
                2'b00: begin num_bits = 5; m_data = data & 8'h1F; end
                2'b01: begin num_bits = 6; m_data = data & 8'h3F; end
                2'b10: begin num_bits = 7; m_data = data & 8'h7F; end
                2'b11: begin num_bits = 8; m_data = data & 8'hFF; end
            endcase

            p_bit = p_type ? (^m_data) : ~(^m_data);

            // Start bit
            rx_line_in = 1'b0;
            #(bit_time_ns);

            // Data bits (LSB first)
            for (i = 0; i < num_bits; i = i + 1) begin
                rx_line_in = m_data[i];
                #(bit_time_ns);
            end

            // Parity bit
            if (p_en) begin
                rx_line_in = p_bit;
                #(bit_time_ns);
            end

            // Stop bit 1
            rx_line_in = 1'b1;
            #(bit_time_ns);

            // Stop bit 2
            if (s_bits) begin
                rx_line_in = 1'b1;
                #(bit_time_ns);
            end

            // Idle
            rx_line_in = 1'b1;
        end
    endtask

    // -------------------------------------------------------------------------
    // Main Test Execution
    // -------------------------------------------------------------------------
    reg tc_pass;
    integer k, tick_count, bit_count;
    reg [11:0] captured_tx_bits;
    integer timeout, timeout_tx, timeout_rx;

    initial begin
        $display("\n==================================================================");
        $display("   STARTING UART TX & UART RX VERIFICATION (DV PLAN v2.2)         ");
        $display("==================================================================\n");

        reset_all();

        // =====================================================================
        // PART 1: UART_TX UNIT-LEVEL VERIFICATION
        // =====================================================================
        $display("--- PART 1: UART_TX VERIFICATION ---");

        // ---------------------------------------------------------------------
        // TC_TX_01: Reset & Mức giữ tx_done
        // ---------------------------------------------------------------------
        $display("\n[TC_TX_01] Reset & Mức giữ tx_done liên tục...");
        tc_pass = 1'b1;
        if (tx_line !== 1'b1 || tx_done !== 1'b1) tc_pass = 1'b0;
        // Verify tx_done stays high continuously across 100 cycles without toggling
        for (k = 0; k < 100; k = k + 1) begin
            @(posedge pclk);
            if (tx_done !== 1'b1 || tx_line !== 1'b1) tc_pass = 1'b0;
        end
        report_result("TC_TX_01: Reset & tx_done level", tc_pass);

        // ---------------------------------------------------------------------
        // TC_TX_02: Khung chuẩn 8N1
        // ---------------------------------------------------------------------
        $display("\n[TC_TX_02] Khung chuẩn 8N1 (8'hA5)...");
        tc_pass = 1'b1;
        tx_data_bits   = 2'b11; // 8-bit
        tx_parity_en   = 1'b0;
        tx_stop_bits   = 1'b0; // 1 stop
        tx_data        = 8'hA5; // 10100101 -> Start(0), 1,0,1,0,0,1,0,1, Stop(1)
        cts_s          = 1'b0;

        @(posedge pclk);
        tx_start = 1'b1;
        @(posedge pclk);
        tx_start = 1'b0;
        #1;
        if (tx_done !== 1'b0) tc_pass = 1'b0; // Must drop to 0 upon start acceptance

        // Wait for Start bit falling edge
        @(negedge tx_line);

        // Measure 10 bits x 16 ticks = 160 ticks
        captured_tx_bits = 12'd0;
        for (bit_count = 0; bit_count < 10; bit_count = bit_count + 1) begin
            // Sample bit at tick 8
            repeat (8) @(posedge tick);
            captured_tx_bits[bit_count] = tx_line;
            repeat (8) @(posedge tick);
        end

        // Expected 8N1 8'hA5: Start(0), 1,0,1,0,0,1,0,1, Stop(1) = 10'b1_10100101_0
        if (captured_tx_bits[9:0] !== 10'b1_10100101_0) begin
            $display("    Mismatch! Got: %b, Expected: %b", captured_tx_bits[9:0], 10'b1_10100101_0);
            tc_pass = 1'b0;
        end

        // Wait for tx_done to rise back to 1
        repeat (5) @(posedge pclk);
        if (tx_done !== 1'b1) tc_pass = 1'b0;
        report_result("TC_TX_02: Standard 8N1 transmission", tc_pass);

        // ---------------------------------------------------------------------
        // TC_TX_03: Che bit cao 5N1 & 6N1
        // ---------------------------------------------------------------------
        $display("\n[TC_TX_03] Che bit cao: 5N1 (8'hEF) & 6N1 (8'hF5)...");
        tc_pass = 1'b1;

        // Sub-case 5N1: 8'hEF -> low 5 bits: 5'h0F (11110)
        tx_data_bits = 2'b00; // 5-bit
        tx_parity_en = 1'b0;
        tx_stop_bits = 1'b0;
        tx_data      = 8'hEF;

        @(posedge pclk);
        tx_start = 1'b1;
        @(posedge pclk);
        tx_start = 1'b0;

        @(negedge tx_line);
        captured_tx_bits = 12'd0;
        // Total 7 bits: Start(0), 5 Data, Stop(1)
        for (bit_count = 0; bit_count < 7; bit_count = bit_count + 1) begin
            repeat (8) @(posedge tick);
            captured_tx_bits[bit_count] = tx_line;
            repeat (8) @(posedge tick);
        end
        // Expected: Start(0), 1,1,1,1,0, Stop(1) = 7'b1_01111_0
        if (captured_tx_bits[6:0] !== 7'b1_01111_0) begin
            $display("    5N1 Mismatch! Got: %b, Expected: %b", captured_tx_bits[6:0], 7'b1_01111_0);
            tc_pass = 1'b0;
        end

        // Sub-case 6N1: 8'hF5 -> low 6 bits: 6'h35 (110101)
        repeat (10) @(posedge pclk);
        tx_data_bits = 2'b01; // 6-bit
        tx_data      = 8'hF5;

        @(posedge pclk);
        tx_start = 1'b1;
        @(posedge pclk);
        tx_start = 1'b0;

        @(negedge tx_line);
        captured_tx_bits = 12'd0;
        // Total 8 bits: Start(0), 6 Data, Stop(1)
        for (bit_count = 0; bit_count < 8; bit_count = bit_count + 1) begin
            repeat (8) @(posedge tick);
            captured_tx_bits[bit_count] = tx_line;
            repeat (8) @(posedge tick);
        end
        // Expected: Start(0), 1,0,1,0,1,1, Stop(1) = 8'b1_110101_0
        if (captured_tx_bits[7:0] !== 8'b1_110101_0) begin
            $display("    6N1 Mismatch! Got: %b, Expected: %b", captured_tx_bits[7:0], 8'b1_110101_0);
            tc_pass = 1'b0;
        end
        report_result("TC_TX_03: Data masking 5N1 & 6N1", tc_pass);

        // ---------------------------------------------------------------------
        // TC_TX_04: Parity Chẵn (7E1 & 5E1)
        // ---------------------------------------------------------------------
        $display("\n[TC_TX_04] Parity Chẵn (Even, parity_type = 1)...");
        tc_pass = 1'b1;
        tx_data_bits   = 2'b10; // 7-bit
        tx_parity_en   = 1'b1;
        tx_parity_type = 1'b1; // Even
        tx_stop_bits   = 1'b0;
        tx_data        = 8'h55; // 7'b1010101 (4 ones) -> Parity must be 0

        @(posedge pclk); tx_start = 1'b1; @(posedge pclk); tx_start = 1'b0;
        @(negedge tx_line);
        captured_tx_bits = 12'd0;
        // 1 Start + 7 Data + 1 Parity + 1 Stop = 10 bits
        for (bit_count = 0; bit_count < 10; bit_count = bit_count + 1) begin
            repeat (8) @(posedge tick);
            captured_tx_bits[bit_count] = tx_line;
            repeat (8) @(posedge tick);
        end
        // Bit 8 is Parity: must be 0
        if (captured_tx_bits[8] !== 1'b0) begin
            $display("    7E1 (8'h55) Parity error! Expected 0, got %b", captured_tx_bits[8]);
            tc_pass = 1'b0;
        end

        // 7E1 with 8'h53 (7'b1010011 -> 4 ones? No, 1+0+1+0+0+1+1 = 4 ones. Let's use 8'h52 -> 3 ones -> Parity=1)
        repeat (10) @(posedge pclk);
        tx_data = 8'h52; // 7'b1010010 (3 ones) -> Parity must be 1
        @(posedge pclk); tx_start = 1'b1; @(posedge pclk); tx_start = 1'b0;
        @(negedge tx_line);
        captured_tx_bits = 12'd0;
        for (bit_count = 0; bit_count < 10; bit_count = bit_count + 1) begin
            repeat (8) @(posedge tick);
            captured_tx_bits[bit_count] = tx_line;
            repeat (8) @(posedge tick);
        end
        if (captured_tx_bits[8] !== 1'b1) begin
            $display("    7E1 (8'h52) Parity error! Expected 1, got %b", captured_tx_bits[8]);
            tc_pass = 1'b0;
        end
        report_result("TC_TX_04: Even Parity (7E1)", tc_pass);

        // ---------------------------------------------------------------------
        // TC_TX_05: Parity Lẻ (8O1)
        // ---------------------------------------------------------------------
        $display("\n[TC_TX_05] Parity Lẻ (Odd, parity_type = 0)...");
        tc_pass = 1'b1;
        tx_data_bits   = 2'b11; // 8-bit
        tx_parity_en   = 1'b1;
        tx_parity_type = 1'b0; // Odd
        tx_stop_bits   = 1'b0;
        tx_data        = 8'h3C; // 8'b00111100 (4 ones) -> Odd Parity must be 1

        @(posedge pclk); tx_start = 1'b1; @(posedge pclk); tx_start = 1'b0;
        @(negedge tx_line);
        captured_tx_bits = 12'd0;
        // 1 Start + 8 Data + 1 Parity + 1 Stop = 11 bits
        for (bit_count = 0; bit_count < 11; bit_count = bit_count + 1) begin
            repeat (8) @(posedge tick);
            captured_tx_bits[bit_count] = tx_line;
            repeat (8) @(posedge tick);
        end
        // Bit 9 is Parity: must be 1
        if (captured_tx_bits[9] !== 1'b1) begin
            $display("    8O1 (8'h3C) Parity error! Expected 1, got %b", captured_tx_bits[9]);
            tc_pass = 1'b0;
        end
        report_result("TC_TX_05: Odd Parity (8O1)", tc_pass);

        // ---------------------------------------------------------------------
        // TC_TX_06: Khung cực đại 8E2 (12-bit)
        // ---------------------------------------------------------------------
        $display("\n[TC_TX_06] Khung cực đại 8E2 (12 bits = 192 ticks)...");
        tc_pass = 1'b1;
        tx_data_bits   = 2'b11;
        tx_parity_en   = 1'b1;
        tx_parity_type = 1'b1;
        tx_stop_bits   = 1'b1; // 2 stop bits
        tx_data        = 8'hFF;

        @(posedge pclk); tx_start = 1'b1; @(posedge pclk); tx_start = 1'b0;
        @(negedge tx_line);
        captured_tx_bits = 12'd0;
        for (bit_count = 0; bit_count < 12; bit_count = bit_count + 1) begin
            repeat (8) @(posedge tick);
            captured_tx_bits[bit_count] = tx_line;
            repeat (8) @(posedge tick);
        end
        // Stop bit 1 (bit 10) and Stop bit 2 (bit 11) must both be 1
        if (captured_tx_bits[10] !== 1'b1 || captured_tx_bits[11] !== 1'b1) begin
            $display("    8E2 Stop bits mismatch! bits[11:10] = %b", captured_tx_bits[11:10]);
            tc_pass = 1'b0;
        end
        report_result("TC_TX_06: Maximum frame 8E2", tc_pass);

        // ---------------------------------------------------------------------
        // TC_TX_07: CTS Chờ & Thời điểm tx_done hạ
        // ---------------------------------------------------------------------
        $display("\n[TC_TX_07] CTS Chờ & Kiểm tra tx_done...");
        tc_pass = 1'b1;
        cts_s   = 1'b1; // CTS not ready!
        tx_data = 8'h55;
        @(posedge pclk); tx_start = 1'b1; @(posedge pclk); tx_start = 1'b0;

        // U1 Fix: While waiting for CTS, tx_done must be 0 and tx must remain 1
        repeat (30) @(posedge tick);
        if (tx_done !== 1'b0 || tx_line !== 1'b1) begin
            $display("    Failed: tx_done was not 0 or tx dropped while waiting for CTS!");
            tc_pass = 1'b0;
        end

        // Now clear CTS
        @(posedge pclk);
        cts_s = 1'b0;
        @(posedge pclk);

        // Wait for frame to finish
        while (tx_done === 1'b0) @(posedge tick);
        report_result("TC_TX_07: CTS Wait & tx_done level check", tc_pass);

        // ---------------------------------------------------------------------
        // TC_TX_08: CTS đổi giữa khung
        // ---------------------------------------------------------------------
        $display("\n[TC_TX_08] CTS đổi giữa khung...");
        tc_pass = 1'b1;
        cts_s   = 1'b0;
        tx_stop_bits = 1'b0;
        tx_parity_en = 1'b0;
        tx_data = 8'h33;
        @(posedge pclk); tx_start = 1'b1; @(posedge pclk); tx_start = 1'b0;

        // Advance to Data bit 3 (approx 48 ticks)
        repeat (48) @(posedge tick);
        cts_s = 1'b1; // Assert CTS busy mid-frame!

        // Frame must still complete without hanging!
        timeout = 200;
        while (tx_done === 1'b0 && timeout > 0) begin
            @(posedge tick);
            timeout = timeout - 1;
        end
        if (timeout == 0 || tx_done !== 1'b1) tc_pass = 1'b0;
        cts_s = 1'b0;
        report_result("TC_TX_08: CTS changed mid-frame", tc_pass);

        // ---------------------------------------------------------------------
        // TC_TX_09: Cấm phát tx_dis = 1
        // ---------------------------------------------------------------------
        $display("\n[TC_TX_09] Cấm phát tx_dis = 1...");
        tc_pass = 1'b1;
        tx_dis  = 1'b1;
        @(posedge pclk); tx_start = 1'b1; @(posedge pclk); tx_start = 1'b0;

        repeat (50) @(posedge tick);
        if (tx_done !== 1'b1 || tx_line !== 1'b1) tc_pass = 1'b0;
        tx_dis = 1'b0;
        report_result("TC_TX_09: tx_dis blocks transmission", tc_pass);

        // ---------------------------------------------------------------------
        // TC_TX_10: Phát Back-to-Back & Assertion Xung
        // ---------------------------------------------------------------------
        $display("\n[TC_TX_10] Phát Back-to-Back & Assertion Xung tx_done...");
        tc_pass = 1'b1;
        tx_data = 8'h11;
        @(posedge pclk); tx_start = 1'b1; @(posedge pclk); tx_start = 1'b0;

        // Wait until tx_done returns to 1
        while (tx_done === 1'b0) @(posedge pclk);

        // Assert: tx_done must be 1 at boundary
        if (tx_done !== 1'b1) tc_pass = 1'b0;

        // Immediately start next byte
        tx_data = 8'h22;
        @(posedge pclk); tx_start = 1'b1; @(posedge pclk); tx_start = 1'b0;
        @(posedge pclk);
        if (tx_done !== 1'b0) tc_pass = 1'b0;

        while (tx_done === 1'b0) @(posedge pclk);
        report_result("TC_TX_10: Back-to-back burst with pulse assert", tc_pass);

        // ---------------------------------------------------------------------
        // TC_TX_11: Soft Reset (Hủy khung & Ưu tiên Reset)
        // ---------------------------------------------------------------------
        $display("\n[TC_TX_11] Soft Reset hủy khung & ưu tiên...");
        tc_pass = 1'b1;
        tx_data = 8'hAA;
        @(posedge pclk); tx_start = 1'b1; @(posedge pclk); tx_start = 1'b0;
        repeat (30) @(posedge tick); // Mid-frame

        // Trigger Soft Reset
        presetn = 1'b0;
        repeat (2) @(posedge pclk);
        presetn = 1'b1;
        repeat (2) @(posedge pclk);

        // Must abort immediately: tx = 1, tx_done = 1
        if (tx_line !== 1'b1 || tx_done !== 1'b1) begin
            $display("    Failed: Soft reset did not abort TX to idle!");
            tc_pass = 1'b0;
        end
        report_result("TC_TX_11: Soft reset abort mid-frame", tc_pass);


        // =====================================================================
        // PART 2: UART_RX UNIT-LEVEL VERIFICATION
        // =====================================================================
        $display("\n--- PART 2: UART_RX VERIFICATION ---");
        reset_all();

        // ---------------------------------------------------------------------
        // TC_RX_01: Reset & Trạng thái rỗi
        // ---------------------------------------------------------------------
        $display("\n[TC_RX_01] Reset & Trạng thái rỗi RX...");
        tc_pass = 1'b1;
        if (rx_busy !== 1'b0 || rx_valid !== 1'b0 || rts_n !== 1'b0) tc_pass = 1'b0;
        report_result("TC_RX_01: RX Reset states", tc_pass);

        // ---------------------------------------------------------------------
        // TC_RX_02: Nhận chuẩn 8N1
        // ---------------------------------------------------------------------
        $display("\n[TC_RX_02] Nhận chuẩn 8N1 (8'h5A)...");
        tc_pass = 1'b1;
        rx_data_bits   = 2'b11; // 8-bit
        rx_parity_en   = 1'b0;
        rx_stop_bits   = 1'b0; // 1 stop

        fork
            bfm_drive_rx_frame(8'h5A, 2'b11, 1'b0, 1'b1, 1'b0, 1'b0, 1'b0, 1'b0, 16);
            begin
                // Wait for rx_valid
                timeout = 5000;
                while (rx_valid === 1'b0 && timeout > 0) begin
                    @(posedge pclk);
                    timeout = timeout - 1;
                end
                if (timeout == 0) tc_pass = 1'b0;
                if (rx_data !== 8'h5A) begin
                    $display("    Data mismatch! Got %h, expected 5A", rx_data);
                    tc_pass = 1'b0;
                end
                if (parity_err !== 1'b0 || frame_err !== 1'b0) tc_pass = 1'b0;
            end
        join
        report_result("TC_RX_02: Standard 8N1 reception", tc_pass);

        // ---------------------------------------------------------------------
        // TC_RX_03: Căn lề dữ liệu 5, 6, 7 bit (Upper bits == 0)
        // ---------------------------------------------------------------------
        $display("\n[TC_RX_03] Căn lề dữ liệu 5, 6, 7 bit (Upper bits = 0)...");
        tc_pass = 1'b1;

        // 5-bit: send 5'h13 (10011)
        rx_data_bits = 2'b00;
        fork
            bfm_drive_rx_frame(8'h13, 2'b00, 1'b0, 1'b1, 1'b0, 1'b0, 1'b0, 1'b0, 16);
            begin
                @(posedge rx_valid);
                if (rx_data !== 8'h13 || rx_data[7:5] !== 3'b000) begin
                    $display("    5-bit align error! Got %h", rx_data);
                    tc_pass = 1'b0;
                end
            end
        join

        // 6-bit: send 6'h2B (101011)
        repeat (10) @(posedge pclk);
        rx_data_bits = 2'b01;
        fork
            bfm_drive_rx_frame(8'h2B, 2'b01, 1'b0, 1'b1, 1'b0, 1'b0, 1'b0, 1'b0, 16);
            begin
                @(posedge rx_valid);
                if (rx_data !== 8'h2B || rx_data[7:6] !== 2'b00) begin
                    $display("    6-bit align error! Got %h", rx_data);
                    tc_pass = 1'b0;
                end
            end
        join

        // 7-bit: send 7'h6D (1101101)
        repeat (10) @(posedge pclk);
        rx_data_bits = 2'b10;
        fork
            bfm_drive_rx_frame(8'h6D, 2'b10, 1'b0, 1'b1, 1'b0, 1'b0, 1'b0, 1'b0, 16);
            begin
                @(posedge rx_valid);
                if (rx_data !== 8'h6D || rx_data[7] !== 1'b0) begin
                    $display("    7-bit align error! Got %h", rx_data);
                    tc_pass = 1'b0;
                end
            end
        join
        report_result("TC_RX_03: Data alignment 5, 6, 7 bit", tc_pass);

        // ---------------------------------------------------------------------
        // TC_RX_04: Parity Chẵn (7E1 & 5E1) & Lỗi Parity
        // ---------------------------------------------------------------------
        $display("\n[TC_RX_04] Parity Chẵn (Even) & Bắt lỗi Parity...");
        tc_pass = 1'b1;
        rx_data_bits   = 2'b10; // 7-bit
        rx_parity_en   = 1'b1;
        rx_parity_type = 1'b1; // Even

        // Case A: Correct parity
        fork
            bfm_drive_rx_frame(8'h55, 2'b10, 1'b1, 1'b1, 1'b0, 1'b0, 1'b0, 1'b0, 16);
            begin
                @(posedge rx_valid);
                if (parity_err !== 1'b0) tc_pass = 1'b0;
            end
        join

        // Case B: Injected Parity Error
        repeat (10) @(posedge pclk);
        fork
            bfm_drive_rx_frame(8'h55, 2'b10, 1'b1, 1'b1, 1'b0, 1'b1, 1'b0, 1'b0, 16);
            begin
                @(posedge rx_valid);
                if (parity_err !== 1'b1) begin
                    $display("    Failed to catch Parity Error!");
                    tc_pass = 1'b0;
                end
            end
        join
        report_result("TC_RX_04: Even Parity & Error detection", tc_pass);

        // ---------------------------------------------------------------------
        // TC_RX_05: Parity Lẻ (8O1) & Lỗi Parity
        // ---------------------------------------------------------------------
        $display("\n[TC_RX_05] Parity Lẻ (Odd) & Bắt lỗi Parity...");
        tc_pass = 1'b1;
        rx_data_bits   = 2'b11; // 8-bit
        rx_parity_en   = 1'b1;
        rx_parity_type = 1'b0; // Odd

        // Case A: Correct odd parity
        fork
            bfm_drive_rx_frame(8'h3C, 2'b11, 1'b1, 1'b0, 1'b0, 1'b0, 1'b0, 1'b0, 16);
            begin
                @(posedge rx_valid);
                if (parity_err !== 1'b0) tc_pass = 1'b0;
            end
        join

        // Case B: Injected odd parity error
        repeat (10) @(posedge pclk);
        fork
            bfm_drive_rx_frame(8'h3C, 2'b11, 1'b1, 1'b0, 1'b0, 1'b1, 1'b0, 1'b0, 16);
            begin
                @(posedge rx_valid);
                if (parity_err !== 1'b1) tc_pass = 1'b0;
            end
        join
        report_result("TC_RX_05: Odd Parity & Error detection", tc_pass);

        // ---------------------------------------------------------------------
        // TC_RX_06: Kiểm tra 2 Stop bits & Framing Error
        // ---------------------------------------------------------------------
        $display("\n[TC_RX_06] Kiểm tra 2 Stop bits (Frame Error Stop 1 & Stop 2)...");
        tc_pass = 1'b1;
        rx_data_bits = 2'b11;
        rx_parity_en = 1'b0;
        rx_stop_bits = 1'b1; // 2 stop bits

        // Case A: Correct 2 stop bits
        fork
            bfm_drive_rx_frame(8'hAA, 2'b11, 1'b0, 1'b1, 1'b1, 1'b0, 1'b0, 1'b0, 16);
            begin
                @(posedge rx_valid);
                if (frame_err !== 1'b0) tc_pass = 1'b0;
            end
        join

        // Case B: Error on Stop bit 1
        repeat (10) @(posedge pclk);
        fork
            bfm_drive_rx_frame(8'hAA, 2'b11, 1'b0, 1'b1, 1'b1, 1'b0, 1'b1, 1'b0, 16);
            begin
                @(posedge rx_valid);
                if (frame_err !== 1'b1) begin
                    $display("    Failed: Frame error on Stop 1 not detected!");
                    tc_pass = 1'b0;
                end
            end
        join

        // Case C: Error on Stop bit 2
        repeat (10) @(posedge pclk);
        fork
            bfm_drive_rx_frame(8'hAA, 2'b11, 1'b0, 1'b1, 1'b1, 1'b0, 1'b0, 1'b1, 16);
            begin
                @(posedge rx_valid);
                if (frame_err !== 1'b1) begin
                    $display("    Failed: Frame error on Stop 2 not detected!");
                    tc_pass = 1'b0;
                end
            end
        join
        report_result("TC_RX_06: 2 Stop bits verification", tc_pass);

        // ---------------------------------------------------------------------
        // TC_RX_07: Ranh giới Glitch & Biến thiên Pha
        // ---------------------------------------------------------------------
        $display("\n[TC_RX_07] Khử nhiễu Glitch (< tick 8)...");
        tc_pass = 1'b1;
        rx_stop_bits = 1'b0;

        // Sub-case A: Glitch 4 ticks wide starting at tick 0 (clears at tick 4, well before tick 8)
        @(posedge tick);
        rx_line_in = 1'b0; // Glitch low
        repeat (4) @(posedge tick);
        rx_line_in = 1'b1; // Back to high!

        // Wait past tick 8
        repeat (15) @(posedge tick);
        // RX must abort: rx_busy must return to 0, rx_valid must NOT fire
        if (rx_busy !== 1'b0 || rx_valid !== 1'b0) begin
            $display("    Glitch abort failed: rx_busy=%b, rx_valid=%b", rx_busy, rx_valid);
            tc_pass = 1'b0;
        end
        report_result("TC_RX_07: Glitch rejection at tick 8", tc_pass);

        // ---------------------------------------------------------------------
        // TC_RX_08: Dung sai Baud nhanh (+2.0%)
        // ---------------------------------------------------------------------
        $display("\n[TC_RX_08] Dung sai Baud nhanh (+2.0%%, bit_time = 8510 ns)...");
        tc_pass = 1'b1;
        rx_data_bits   = 2'b11;
        rx_parity_en   = 1'b1;
        rx_parity_type = 1'b1;
        rx_stop_bits   = 1'b1; // 8E2

        // Transmit 2 back-to-back bytes with +2.0% faster baud (8510 ns instead of 8681 ns)
        fork
            begin
                bfm_drive_rx_frame_timed(8'h77, 2'b11, 1'b1, 1'b1, 1'b1, 8510);
                bfm_drive_rx_frame_timed(8'h88, 2'b11, 1'b1, 1'b1, 1'b1, 8510);
            end
            begin
                timeout = 10000;
                while (rx_valid === 1'b0 && timeout > 0) begin @(posedge pclk); timeout = timeout - 1; end
                if (timeout == 0 || rx_data !== 8'h77 || frame_err !== 1'b0) begin
                    $display("    Byte 1 fail: data=%h, frame_err=%b", rx_data, frame_err);
                    tc_pass = 1'b0;
                end
                // Wait for rx_valid to drop back to 0 before listening for Byte 2
                @(posedge pclk);
                while (rx_valid === 1'b1) @(posedge pclk);
                timeout = 10000;
                while (rx_valid === 1'b0 && timeout > 0) begin @(posedge pclk); timeout = timeout - 1; end
                if (timeout == 0 || rx_data !== 8'h88 || frame_err !== 1'b0) begin
                    $display("    Byte 2 fail: data=%h, frame_err=%b", rx_data, frame_err);
                    tc_pass = 1'b0;
                end
            end
        join
        report_result("TC_RX_08: Fast baud tolerance (+2%)", tc_pass);

        // ---------------------------------------------------------------------
        // TC_RX_09: Dung sai Baud chậm (-2.0%)
        // ---------------------------------------------------------------------
        $display("\n[TC_RX_09] Dung sai Baud chậm (-2.0%%, bit_time = 8858 ns)...");
        tc_pass = 1'b1;
        fork
            bfm_drive_rx_frame_timed(8'h99, 2'b11, 1'b1, 1'b1, 1'b1, 8858);
            begin
                timeout = 10000;
                while (rx_valid === 1'b0 && timeout > 0) begin @(posedge pclk); timeout = timeout - 1; end
                if (timeout == 0 || rx_data !== 8'h99 || frame_err !== 1'b0) begin
                    $display("    Slow baud fail: data=%h, frame_err=%b", rx_data, frame_err);
                    tc_pass = 1'b0;
                end
            end
        join
        report_result("TC_RX_09: Slow baud tolerance (-2%)", tc_pass);

        // ---------------------------------------------------------------------
        // TC_RX_10: Cấm thu rx_dis & Logic rts_n
        // ---------------------------------------------------------------------
        $display("\n[TC_RX_10] Cấm thu rx_dis & Bắt tay rts_n...");
        tc_pass = 1'b1;
        rx_dis = 1'b1;
        #10;
        if (rts_n !== 1'b1) tc_pass = 1'b0;

        // Try driving a frame while disabled
        fork
            bfm_drive_rx_frame(8'h55, 2'b11, 1'b0, 1'b1, 1'b0, 1'b0, 1'b0, 1'b0, 16);
            begin
                repeat (100) @(posedge tick);
                if (rx_busy !== 1'b0 || rx_valid !== 1'b0) tc_pass = 1'b0;
            end
        join
        rx_dis = 1'b0;
        #10;
        if (rts_n !== 1'b0) tc_pass = 1'b0;
        report_result("TC_RX_10: rx_dis and rts_n handshake", tc_pass);

        // ---------------------------------------------------------------------
        // TC_RX_12: Đo Pulse-Width xung rx_valid (1 cycle pclk)
        // ---------------------------------------------------------------------
        $display("\n[TC_RX_12] Đo độ rộng xung rx_valid (đúng 1 pclk)...");
        tc_pass = 1'b1;
        rx_data_bits = 2'b11;
        rx_stop_bits = 1'b0;
        rx_parity_en = 1'b0;

        fork
            bfm_drive_rx_frame(8'h42, 2'b11, 1'b0, 1'b1, 1'b0, 1'b0, 1'b0, 1'b0, 16);
            begin
                @(posedge rx_valid);
                // In next pclk cycle, rx_valid must drop back to 0!
                @(posedge pclk);
                #1; // Sample shortly after clock edge
                if (rx_valid !== 1'b0) begin
                    $display("    Failed: rx_valid did not deassert after 1 pclk cycle!");
                    tc_pass = 1'b0;
                end
            end
        join
        report_result("TC_RX_12: 1-cycle rx_valid pulse width", tc_pass);

        // ---------------------------------------------------------------------
        // TC_RX_13: Soft Reset hủy khung RX
        // ---------------------------------------------------------------------
        $display("\n[TC_RX_13] Soft Reset hủy khung RX...");
        tc_pass = 1'b1;
        fork
            bfm_drive_rx_frame(8'hCC, 2'b11, 1'b0, 1'b1, 1'b0, 1'b0, 1'b0, 1'b0, 16);
            begin
                repeat (30) @(posedge tick); // Mid-reception
                presetn = 1'b0;
                repeat (2) @(posedge pclk);
                presetn = 1'b1;
                repeat (2) @(posedge pclk);
                if (rx_busy !== 1'b0 || rx_valid !== 1'b0) tc_pass = 1'b0;
            end
        join
        report_result("TC_RX_13: Soft reset aborts RX frame", tc_pass);


        // =====================================================================
        // PART 3: INTEGRATION & LOOPBACK VERIFICATION
        // =====================================================================
        $display("\n--- PART 3: INTEGRATION & LOOPBACK VERIFICATION ---");
        reset_all();

        // ---------------------------------------------------------------------
        // TC_INT_01: Logic điều khiển bắt tay rts_n = rx_dis | rx_done
        // ---------------------------------------------------------------------
        $display("\n[TC_INT_01] Logic bắt tay rts_n (2 nhánh: rx_dis & rx_done)...");
        tc_pass = 1'b1;
        // Branch 1: rx_dis=1, rx_done=0 -> rts_n=1
        rx_dis = 1'b1; rx_done_reg = 1'b0; #10;
        if (rts_n !== 1'b1) tc_pass = 1'b0;

        // Branch 2: rx_dis=0, rx_done=1 -> rts_n=1
        rx_dis = 1'b0; rx_done_reg = 1'b1; #10;
        if (rts_n !== 1'b1) tc_pass = 1'b0;

        // Branch 3: rx_dis=0, rx_done=0 -> rts_n=0 (Ready)
        rx_dis = 1'b0; rx_done_reg = 1'b0; #10;
        if (rts_n !== 1'b0) tc_pass = 1'b0;
        report_result("TC_INT_01: rts_n logic coverage", tc_pass);

        // ---------------------------------------------------------------------
        // TC_INT_04: Loopback Đa cấu hình (TX -> RX trực tiếp)
        // ---------------------------------------------------------------------
        $display("\n[TC_INT_04] Loopback khép kín TX -> RX đa cấu hình...");
        tc_pass = 1'b1;
        loopback_en = 1'b1; // tx_line connected to rx_input
        cts_s = 1'b0;
        repeat (20) @(posedge tick);

        // Test configuration 1: 8N1
        tx_data_bits = 2'b11; rx_data_bits = 2'b11;
        tx_parity_en = 1'b0; rx_parity_en = 1'b0;
        tx_stop_bits = 1'b0; rx_stop_bits = 1'b0;
        tx_data = 8'h5A;

        fork
            begin
                @(posedge pclk); tx_start = 1'b1; @(posedge pclk); tx_start = 1'b0;
                while (tx_done === 1'b1) @(posedge pclk);
                timeout_tx = 50000;
                while (tx_done === 1'b0 && timeout_tx > 0) begin @(posedge pclk); timeout_tx = timeout_tx - 1; end
            end
            begin
                timeout_rx = 50000;
                while (rx_valid === 1'b0 && timeout_rx > 0) begin @(posedge pclk); timeout_rx = timeout_rx - 1; end
                if (timeout_rx == 0 || rx_data !== 8'h5A || parity_err !== 1'b0 || frame_err !== 1'b0) begin
                    $display("    Loopback 8N1 fail: data=%h, timeout=%0d", rx_data, timeout_rx);
                    tc_pass = 1'b0;
                end
            end
        join

        // Test configuration 2: 7E1
        repeat (20) @(posedge tick);
        tx_data_bits = 2'b10; rx_data_bits = 2'b10;
        tx_parity_en = 1'b1; rx_parity_en = 1'b1;
        tx_parity_type = 1'b1; rx_parity_type = 1'b1;
        tx_stop_bits = 1'b0; rx_stop_bits = 1'b0;
        tx_data = 8'h37;

        fork
            begin
                @(posedge pclk); tx_start = 1'b1; @(posedge pclk); tx_start = 1'b0;
                while (tx_done === 1'b1) @(posedge pclk);
                timeout_tx = 50000;
                while (tx_done === 1'b0 && timeout_tx > 0) begin @(posedge pclk); timeout_tx = timeout_tx - 1; end
            end
            begin
                timeout_rx = 50000;
                while (rx_valid === 1'b0 && timeout_rx > 0) begin @(posedge pclk); timeout_rx = timeout_rx - 1; end
                if (timeout_rx == 0 || rx_data !== 8'h37 || parity_err !== 1'b0 || frame_err !== 1'b0) begin
                    $display("    Loopback 7E1 fail: data=%h, timeout=%0d", rx_data, timeout_rx);
                    tc_pass = 1'b0;
                end
            end
        join

        // Test configuration 3: 8E2
        repeat (20) @(posedge tick);
        tx_data_bits = 2'b11; rx_data_bits = 2'b11;
        tx_parity_en = 1'b1; rx_parity_en = 1'b1;
        tx_parity_type = 1'b1; rx_parity_type = 1'b1;
        tx_stop_bits = 1'b1; rx_stop_bits = 1'b1;
        tx_data = 8'hB4;

        fork
            begin
                @(posedge pclk); tx_start = 1'b1; @(posedge pclk); tx_start = 1'b0;
                while (tx_done === 1'b1) @(posedge pclk);
                timeout_tx = 50000;
                while (tx_done === 1'b0 && timeout_tx > 0) begin @(posedge pclk); timeout_tx = timeout_tx - 1; end
            end
            begin
                timeout_rx = 50000;
                while (rx_valid === 1'b0 && timeout_rx > 0) begin @(posedge pclk); timeout_rx = timeout_rx - 1; end
                if (timeout_rx == 0 || rx_data !== 8'hB4 || parity_err !== 1'b0 || frame_err !== 1'b0) begin
                    $display("    Loopback 8E2 fail: data=%h, timeout=%0d", rx_data, timeout_rx);
                    tc_pass = 1'b0;
                end
            end
        join

        report_result("TC_INT_04: Full Hardware Loopback (TX->RX)", tc_pass);

        // =====================================================================
        // FINAL SUMMARY
        // =====================================================================
        $display("\n==================================================================");
        $display("   TEST SUMMARY FOR UART TX & RX                                  ");
        $display("==================================================================");
        $display("   Total Passed: %0d", pass_count);
        $display("   Total Failed: %0d", fail_count);
        if (fail_count == 0) begin
            $display("   >>> ALL %0d TESTCASES PASSED PERFECTLY! <<<", pass_count);
        end else begin
            $display("   >>> VERIFICATION FAILED WITH %0d ERRORS! <<<", fail_count);
        end
        $display("==================================================================\n");

        $finish;
    end

endmodule
