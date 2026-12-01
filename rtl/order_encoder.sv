module order_encoder (
    input wire sell,
    input wire [31:0] id, price, qty,
    input wire [47:0] timestamp,
    output wire [159:0] data
);
    assign data = {8'h4e, 7'b0, sell, id, price, qty, timestamp};
endmodule
