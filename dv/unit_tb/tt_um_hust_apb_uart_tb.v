`timescale 1ns/1ps
// End-to-end tests use only Tiny Tapeout public pins and the specified frame.
module tt_um_hust_apb_uart_tb;
    `ifdef CI_WAVES
    initial begin
        $dumpfile("tt_um_hust_apb_uart_tb.vcd");
        $dumpvars(1, tt_um_hust_apb_uart_tb);
    end
    `endif
    reg clk=0;
    always #20 clk=~clk;
    reg rst_n=0, ena=1;
    reg rx=1, cts_n=0;
    reg spi_cs_n=1, spi_sclk=0, spi_mosi=0;
    reg [2:0] reserved=0;
    reg [7:0] uio_in=0;
    wire [7:0] ui_in={reserved,spi_mosi,spi_sclk,spi_cs_n,cts_n,rx};
    wire [7:0] uo_out,uio_out,uio_oe;
    wire spi_miso=uo_out[2];
    tt_um_hust_apb_uart dut (.ui_in(ui_in),.uo_out(uo_out),
        .uio_in(uio_in),.uio_out(uio_out),.uio_oe(uio_oe),
        .ena(ena),.clk(clk),.rst_n(rst_n));
    `include "spi_bfm.vh"
    integer checks=0, frames=0;
    reg [55:0] response;
    task check;
        input condition;
        input [511:0] message;
        begin
            checks=checks+1;
            if (condition !== 1'b1) $fatal(1,"%0s (time=%0t)",message,$time);
        end
    endtask
    task write_reg;
        input [3:0] index;
        input [31:0] data;
        input [7:0] status;
        reg [55:0] received;
        begin
            spi_frame({1'b1,3'b000,index},data,received); frames=frames+1;
            check(received === {48'd0,status},"Wrapper SPI write/status response");
        end
    endtask
    task read_reg;
        input [3:0] index;
        input [31:0] data;
        input [7:0] status;
        reg [55:0] received;
        begin
            spi_frame({4'd0,index},0,received); frames=frames+1;
            check(received === {16'd0,data,status},"Wrapper SPI register read/byte order");
        end
    endtask
    task send_rx;
        input [7:0] data;
        input parity_enable;
        input bad_parity;
        integer i;
        begin
            rx=0; #8680;
            for(i=0;i<8;i=i+1) begin rx=data[i]; #8680; end
            if(parity_enable) begin rx=(^data)^bad_parity; #8680; end
            rx=1; #8680;
            #1000;
        end
    endtask
    task expect_tx;
        input [7:0] data;
        integer i;
        begin
            @(negedge uo_out[0]);
            #4340; check(uo_out[0]===0,"TX start bit midpoint");
            for(i=0;i<8;i=i+1) begin
                #8680; check(uo_out[0]===data[i],"TX serialized data bit LSB first");
            end
            #8680; check(uo_out[0]===1,"TX stop bit");
            #8680; check(uo_out[3]===1,"TX done pin after stop bit");
        end
    endtask
    task hard_reset;
        begin
            rst_n=0; spi_cs_n=1; spi_sclk=0; spi_mosi=0; rx=1;
            #1;
            check(uo_out[0]===1 && uo_out[1]===1 && uo_out[2]===0,
                  "Reset TX idle, RTS not ready and MISO low");
            #139; rst_n=1; #301;
            check(uo_out===8'h09,"Reset released pin defaults");
        end
    endtask
    integer i;
    initial begin
        #41; hard_reset;
        check(uio_out===0 && uio_oe===0 && uo_out[7]===0,"Unused pins and absent DFT");
        read_reg(0,0,0); read_reg(1,0,0); read_reg(2,0,0);
        read_reg(3,0,0); read_reg(4,1,0); read_reg(5,32'h900D,0); read_reg(6,0,0);
        // Independent pin mapping and register masks; reserved input pins and
        // ena do not gate the core or change SPI behavior.
        reserved=7; uio_in=8'hA5; ena=0;
        write_reg(2,32'hFFFFFF83,0); read_reg(2,3,0);
        write_reg(5,32'hFFFFA00D,0); read_reg(5,32'hA00D,0);
        write_reg(5,32'h900D,0);
        write_reg(6,32'hFFFFFFF9,0); read_reg(6,1,0);
        check(uo_out[6]===1,"TX idle interrupt routed to UO6");
        write_reg(6,0,0); check(uo_out[6]===0,"IER clear deasserts IRQ");
        reserved=0; ena=1;
        write_reg(1,32'hFFFFFFFF,1); write_reg(4,0,1);
        for(i=7;i<16;i=i+1) begin read_reg(i,0,1); write_reg(i,32'hFFFFFFFF,1); end
        write_reg(5,0,1); read_reg(5,32'h900D,0);
        spi_frame(8'h92,32'h7F,response); frames=frames+1;
        check(response===56'h00000000000002,"Reserved command reports cmd_err only");
        read_reg(2,3,0);
        // CTS blocks launch completion while SPI/APB continue to operate.
        cts_n=1; #200;
        write_reg(0,32'hA6,0);
        fork
            begin write_reg(3,1,0); end
            begin
                #25000;
                check(uo_out[0]===1 && uo_out[3]===0,"CTS holds TX high with busy status");
            end
        join
        write_reg(0,32'h5A,1); // E3: busy even while CTS prevents transmission.
        write_reg(2,7,1);      // E4: changing frame config while busy.
        fork
            expect_tx(8'hA6);
            begin #317; cts_n=0; end
        join
        read_reg(4,1,0);
        // Good RX exposes unread-data status, RTS and level IRQ, then RXDATA
        // read clears both status and interrupt through the complete SPI path.
        write_reg(6,2,0);
        send_rx(8'h69,0,0);
        check(uo_out[4]===1 && uo_out[1]===1 && uo_out[5]===0 && uo_out[6]===1,
              "RX done/RTS/parity/IRQ pin mapping");
        read_reg(4,3,0); read_reg(1,32'h69,0);
        check(uo_out[4]===0 && uo_out[1]===0 && uo_out[6]===0,"RXDATA read clears flags/RTS/IRQ");
        // An RXDATA read takes effect after command byte, even if CS aborts.
        send_rx(8'h3C,0,0);
        spi_select; spi_shift({8'h01,48'd0},8,response); spi_deselect; #301;
        check(uo_out[4]===0 && uo_out[6]===0,"Aborted read preserves its APB side effect");
        // Parity pin is the stored status associated with unread RXDATA.
        write_reg(2,27,0); write_reg(6,4,0); // 8E1: parity_type=1 means even.
        send_rx(8'h96,1,1);
        check(uo_out[4]===1 && uo_out[5]===1 && uo_out[6]===1,"Bad parity/status/error IRQ pins");
        read_reg(4,7,0); read_reg(1,32'h96,0);
        check(uo_out[5]===0 && uo_out[6]===0,"Stored parity flag clears with RXDATA read");
        // First unread character survives overrun; STAT[7] and error IRQ set.
        write_reg(2,3,0);
        send_rx(8'h12,0,0); send_rx(8'h34,0,0);
        read_reg(4,32'h83,0); read_reg(1,32'h12,0); read_reg(4,1,0);
        // Incomplete write cannot change a register.
        spi_select; spi_shift({8'h82,8'd0,32'h0000007F,8'd0},47,response); spi_deselect;
        read_reg(2,3,0);
        // Soft reset travels through SPI; the bridge must still finish B6.
        write_reg(3,32'h100,0);
        read_reg(2,0,0); read_reg(5,32'h900D,0); read_reg(6,0,0);
        check(uo_out===8'h09,"Soft reset restores exposed status and serial pins");
        // Hardware reset in a partial SPI frame and fresh frame recovery.
        spi_select; spi_shift({8'h82,48'd0},25,response);
        hard_reset;
        read_reg(2,0,0);
        check(uio_oe===0 && uio_out===0 && uo_out[7]===0,"Unused outputs remain defined");
        if ($test$plusargs("INJECT_FAILURE")) check(0,"Intentional runner negative control");
        $display("SUMMARY wrapper checks=%0d errors=0 frames=%0d",checks,frames);
        $finish;
    end
    initial begin #10000000; $fatal(1,"Wrapper watchdog timeout"); end
endmodule
