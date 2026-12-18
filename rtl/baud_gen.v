module baud_gen (
    input  wire        pclk,
    input  wire        presetn,
    input  wire [11:0] div_int,
    input  wire [3:0]  div_frac,
    output reg         tick
);

    reg [11:0] cnt;
    reg [3:0]  acc;

    wire [4:0]  sum = {1'b0, acc} + {1'b0, div_frac};
    wire [12:0] L   = {1'b0, div_int} + {12'd0, sum[4]};

    always @(posedge pclk or negedge presetn) begin
        if (!presetn) begin
            cnt  <= 12'd0;
            acc  <= 4'd0;
            tick <= 1'b0;
        end else if (div_int == 12'd0) begin
            cnt  <= 12'd0;
            acc  <= 4'd0;
            tick <= 1'b0;
        end else if ({1'b0, cnt} >= (L - 13'd1)) begin
            cnt  <= 12'd0;
            acc  <= sum[3:0];
            tick <= 1'b1;
        end else begin
            cnt  <= cnt + 12'd1;
            tick <= 1'b0;
        end
    end

endmodule
