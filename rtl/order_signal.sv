module order_signal #(
    parameter integer Q_BITS = 35
) (
    input wire clk, rst,
    input wire [2:0] mode,
    input wire [8:0] imbalance_q8,
    input wire [31:0] min_spread, quote_qty,
    input wire in_valid,
    output wire in_ready,
    input wire book_ok, bid_valid, ask_valid,
    input wire [31:0] bid, ask, spread,
    input wire [Q_BITS-1:0] bid_qty, ask_qty,
    input wire [47:0] timestamp,
    input wire [31:0] first_cycle, last_cycle, parse_cycle, apply_cycle, cycle,
    output reg out_valid,
    input wire out_ready,
    output reg sell,
    output reg [31:0] price, qty,
    output reg [47:0] out_ts,
    output reg [31:0] out_first, out_last, out_parse, out_apply, out_signal
);
    reg [31:0] previous_bid, previous_ask;
    wire ask_heavy = ask_qty > bid_qty;
    wire [Q_BITS-1:0] imbalance = ask_heavy ? ask_qty - bid_qty : bid_qty - ask_qty;
    wire [Q_BITS:0] total = {1'b0, bid_qty} + {1'b0, ask_qty};
    wire [Q_BITS+9:0] scaled_total = total * imbalance_q8;
    wire [Q_BITS+9:0] scaled_diff = {2'b0, imbalance, 8'b0};
    wire spread_ok = spread >= min_spread;
    reg propose, proposal_sell;

    always @* begin
        propose = 0;
        proposal_sell = 0;
        case (mode)
            1: begin
                propose = imbalance_q8 <= 256 && imbalance != 0 && scaled_diff >= scaled_total;
                proposal_sell = ask_heavy;
            end
            2: propose = spread_ok;
            3: begin
                propose = previous_bid != bid || previous_ask != ask;
                proposal_sell = previous_bid == bid;
            end
            4: begin
                propose = spread_ok;
                proposal_sell = bid_qty > ask_qty;
            end
            default: begin end
        endcase
    end

    assign in_ready = !rst && (!out_valid || out_ready);
    always @(posedge clk) begin
        if (rst) begin
            out_valid <= 0;
            previous_bid <= 0;
            previous_ask <= 0;
        end else begin
            if (out_ready)
                out_valid <= 0;
            if (in_valid && in_ready && book_ok) begin
                previous_bid <= bid;
                previous_ask <= ask;
                if (propose && bid_valid && ask_valid && spread != 0) begin
                    out_valid <= 1;
                    sell <= proposal_sell;
                    price <= proposal_sell ? ask : bid;
                    qty <= quote_qty;
                    out_ts <= timestamp;
                    out_first <= first_cycle;
                    out_last <= last_cycle;
                    out_parse <= parse_cycle;
                    out_apply <= apply_cycle;
                    out_signal <= cycle;
                end
            end
        end
    end
endmodule
