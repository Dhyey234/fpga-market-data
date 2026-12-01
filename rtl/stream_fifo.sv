module stream_fifo #(
    parameter integer WIDTH = 8,
    parameter integer DEPTH = 4,
    parameter integer INDEX_BITS = DEPTH > 1 ? $clog2(DEPTH) : 1
) (
    input wire clk, rst,
    input wire in_valid,
    output wire in_ready,
    input wire [WIDTH-1:0] in_data,
    output wire out_valid,
    input wire out_ready,
    output wire [WIDTH-1:0] out_data,
    output wire [31:0] occupancy
);
    reg [WIDTH-1:0] memory [0:DEPTH-1];
    reg [INDEX_BITS-1:0] rd, wr;
    reg [INDEX_BITS:0] count;
    wire push = in_valid && in_ready;
    wire pop = out_valid && out_ready;
    assign in_ready = !rst && (count != (INDEX_BITS+1)'(DEPTH) || pop);
    assign out_valid = !rst && count != 0;
    assign out_data = memory[rd];
    assign occupancy = 32'(count);

    always @(posedge clk) begin
        if (rst) begin
            rd <= 0;
            wr <= 0;
            count <= 0;
        end else begin
            if (push) begin
                memory[wr] <= in_data;
                wr <= wr == INDEX_BITS'(DEPTH-1) ? INDEX_BITS'(0) : wr + 1'b1;
            end
            if (pop)
                rd <= rd == INDEX_BITS'(DEPTH-1) ? INDEX_BITS'(0) : rd + 1'b1;
            case ({push, pop})
                2'b10: count <= count + 1'b1;
                2'b01: count <= count - 1'b1;
                default: begin end
            endcase
        end
    end
endmodule
