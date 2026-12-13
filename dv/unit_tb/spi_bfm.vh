// Included inside a testbench. Public SPI pins only. Time unit: ns.
// Required nets/variables: spi_cs_n, spi_sclk, spi_mosi, spi_miso.
integer spi_half = 200; // Maximum specified SCLK = 2.5 MHz at 25 MHz pclk.
task spi_select;
    begin
        spi_sclk = 0; spi_mosi = 0; spi_cs_n = 0;
        #(spi_half);
    end
endtask
task spi_bit;
    input value;
    output sampled;
    begin
        spi_mosi = value;
        #(spi_half); spi_sclk = 1;
        #1; sampled = spi_miso;
        #(spi_half-1); spi_sclk = 0;
    end
endtask
task spi_shift;
    input [55:0] outgoing;
    input integer count;
    output [55:0] incoming;
    integer b;
    reg sample;
    begin
        incoming = 0;
        for (b = 55; b >= 56-count; b = b-1) begin
            spi_bit(outgoing[b], sample);
            incoming[b] = sample;
        end
    end
endtask
task spi_deselect;
    begin
        spi_cs_n = 1;
        #1;
        if (spi_miso !== 0) $fatal(1, "MISO must be zero immediately after CS rises");
        #(spi_half); spi_mosi = 0;
    end
endtask
task spi_frame;
    input [7:0] command;
    input [31:0] data;
    output [55:0] response;
    begin
        spi_select;
        spi_shift({command, 8'h00, data, 8'h00}, 56, response);
        spi_deselect;
    end
endtask
