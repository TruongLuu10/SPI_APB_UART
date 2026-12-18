`timescale 1ns/1ps
// Black-box transport checks derived from specification section 9.
module spi2apb_tb;
    `ifdef CI_WAVES
    initial begin
        $dumpfile("spi2apb_tb.vcd");
        $dumpvars(1, spi2apb_tb);
    end
    `endif
    reg pclk = 0;
    always #20 pclk = ~pclk;
    reg presetn = 0;
    reg spi_cs_n = 1, spi_sclk = 0, spi_mosi = 0;
    wire spi_miso, psel, penable, pwrite;
    wire [11:0] paddr;
    wire [3:0] pstrb;
    wire [31:0] pwdata;
    reg pready = 1;
    wire pslverr = paddr > 12'h018;
    // Independent slave model: address-dependent asymmetric read data.
    wire [31:0] prdata = 32'hA1B2C3D4 ^ {20'd0, paddr};
    spi2apb dut (.pclk(pclk), .presetn(presetn), .spi_cs_n(spi_cs_n),
        .spi_sclk(spi_sclk), .spi_mosi(spi_mosi), .spi_miso(spi_miso),
        .psel(psel), .penable(penable), .pwrite(pwrite), .paddr(paddr),
        .pstrb(pstrb), .pwdata(pwdata), .pready(pready),
        .pslverr(pslverr), .prdata(prdata));
    `include "spi_bfm.vh"

    integer checks = 0, transfers = 0, setups = 0;
    integer expected_transfers = 0;
    reg [11:0] expected_addr;
    reg expected_write;
    reg [31:0] expected_data;
    reg [48:0] previous_payload;
    reg was_setup = 0, was_waiting = 0;
    task check;
        input condition;
        input [511:0] message;
        begin
            checks = checks + 1;
            if (condition !== 1'b1) $fatal(1, "%0s (time=%0t)", message, $time);
        end
    endtask
    always @(posedge pclk) begin
        if (!presetn) begin
            was_setup = 0; was_waiting = 0;
        end else begin
            check(!penable || psel, "PENABLE requires PSEL");
            if (was_setup || was_waiting) begin
                check(psel && penable, "SETUP/wait must progress to ACCESS");
                check({pwrite,paddr,pstrb,pwdata} === previous_payload,
                      "APB payload changed from SETUP or during wait");
            end
            if (psel && !penable) setups = setups + 1;
            if (psel && penable && pready) begin
                transfers = transfers + 1;
                check(transfers <= expected_transfers, "Unexpected/repeated APB transfer");
                check(paddr === expected_addr, "APB address must equal index times four");
                check(pwrite === expected_write, "APB direction mismatch");
                check(pstrb === (expected_write ? 4'hF : 4'h0), "APB byte strobe mismatch");
                if (pwrite) check(pwdata === expected_data, "APB write word/last bit mismatch");
            end
            previous_payload = {pwrite,paddr,pstrb,pwdata};
            was_setup = psel && !penable;
            was_waiting = psel && penable && !pready;
        end
    end
    task expect_request;
        input wr;
        input [3:0] index;
        input [31:0] data;
        begin
            expected_transfers = expected_transfers + 1;
            expected_write = wr; expected_addr = {6'd0,index,2'b00};
            expected_data = data;
        end
    endtask
    task response_check;
        input [55:0] actual;
        input [31:0] data;
        input [7:0] status;
        begin
            check(actual === {16'd0,data,status}, "SPI response data/turnaround/status mismatch");
            check(transfers == expected_transfers, "Missing APB transfer");
        end
    endtask
    reg [55:0] response, outgoing;
    reg sample;
    integer i, j, k, before_count;
    initial begin
        #131; presetn = 1; #173;
        check(spi_miso === 0 && psel === 0, "Reset/idle outputs");
        // All sixteen addresses, both directions. Non-register indexes are
        // APB errors, never transport command errors.
        for (i=0; i<16; i=i+1) begin
            spi_half = 200 + (i%3)*37;
            expect_request(0, i, 0);
            spi_frame(i, 0, response);
            response_check(response, 32'hA1B2C3D4 ^ (i*4), i>6 ? 1 : 0);
            expect_request(1, i, 32'h89ABCDE1 ^ i);
            spi_frame(8'h80 | i, 32'h89ABCDE1 ^ i, response);
            response_check(response, 0, i>6 ? 1 : 0);
        end
        // Every nonzero reserved-field encoding, with read and write commands.
        for (i=1; i<8; i=i+1)
            for (j=0; j<2; j=j+1) begin
                spi_frame((i<<4)|(j<<7)|2, 32'hFFFFFFFF, response);
                response_check(response, 0, 2);
            end
        spi_half = 200;
        // Word boundary patterns, last bit zero/one, and different asynchronous
        // phases at the maximum permitted SCLK rate.
        for (i=0;i<8;i=i+1) begin
            case(i%4)
                0: expected_data=32'h00000000;
                1: expected_data=32'hFFFFFFFF;
                2: expected_data=32'hAAAAAAAA;
                3: expected_data=32'h55555555;
            endcase
            #5;
            expect_request(1,0,expected_data);
            spi_frame(8'h80,expected_data,response);
            response_check(response,0,0);
        end
        // Truncate at every bit boundary. The specified commit points are
        // the eighth sample for read and the 48th sample for write.
        for (j=0; j<2; j=j+1) begin
            for (i=0; i<56; i=i+1) begin
                if ((!j && i>=8) || (j && i>=48)) expect_request(j, 2, 32'h13579BDF);
                outgoing = {j ? 8'h82 : 8'h02, 8'h00,32'h13579BDF,8'h00};
                spi_select;
                spi_shift(outgoing, i, response);
                spi_deselect;
                #301;
                check(transfers == expected_transfers, "CS abort violates APB commit boundary");
                check(!psel, "Committed APB must complete despite CS abort");
            end
        end
        // Observe public APB during command/turnaround/data, not just at end.
        expect_request(0, 0, 0);
        spi_select; spi_shift(56'd0, 8, response); #180;
        check(transfers == expected_transfers, "Read must start after command byte");
        spi_deselect;
        before_count = transfers;
        spi_select; spi_shift({8'h80,8'h00,32'hDEADBEEF,8'h00},47,response); #180;
        check(transfers == before_count && !psel, "Write must wait for all 32 data bits");
        expect_request(1,0,32'hDEADBEEF);
        spi_bit(1'b1,sample); spi_deselect; #301;
        check(transfers == expected_transfers, "Last write bit/CS commit");
        // Bounded APB stall fits inside turnaround; stable ACCESS is checked
        // by the independent bus monitor. Not a claim of unbounded SPI stalls.
        expect_request(0,3,0); pready=0;
        fork
            spi_frame(8'h03,0,response);
            begin wait(psel && penable); repeat(3) @(negedge pclk); pready=1; end
        join
        response_check(response,32'hA1B2C3D8,0);
        // Once 56 bits have been consumed, clocks cannot create another frame.
        expect_request(0,1,0); spi_select;
        spi_shift({8'h01,48'd0},56,response);
        response_check(response,32'hA1B2C3D0,0);
        for (k=0;k<64;k=k+1) spi_bit(1,sample);
        spi_deselect;
        check(transfers == expected_transfers, "Extra clocks require a new CS assertion");
        // Reset during a partial command and during a stalled ACCESS.
        spi_select; spi_shift({8'h80,48'd0},5,response);
        #17; presetn=0; #1;
        check(spi_miso===0 && psel===0, "Asynchronous reset must clear bridge outputs");
        spi_deselect; #100; presetn=1; #300;
        pready=0; expect_request(0,0,0);
        spi_select; spi_shift(0,8,response); #180;
        check(psel && penable, "APB stall reached before reset");
        #17; presetn=0; #1; check(!psel && !penable, "Reset cancels active APB");
        // This reset intentionally cancels the pending expected transaction.
        expected_transfers=expected_transfers-1;
        spi_deselect; #100; pready=1; presetn=1; #300;
        expect_request(0,0,0); spi_frame(0,0,response);
        response_check(response,32'hA1B2C3D4,0);
        check(setups == transfers+1, "One SETUP per completed or reset-cancelled transfer");
        if ($test$plusargs("INJECT_FAILURE")) check(0,"Intentional runner negative control");
        $display("SUMMARY bridge checks=%0d errors=0 transfers=%0d",checks,transfers);
        $finish;
    end
    initial begin #20000000; $fatal(1,"Bridge watchdog timeout"); end
endmodule
