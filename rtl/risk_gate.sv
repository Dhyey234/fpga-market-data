module risk_gate #(
    parameter integer MAX_LIVE = 4,
    parameter [31:0] FIRST_ID = 1
) (
    input wire clk, rst,
    input wire kill,
    input wire [31:0] max_qty, max_position, min_price, max_price, min_spacing,
    input wire [15:0] max_outstanding,
    input wire in_valid,
    output wire in_ready,
    input wire sell,
    input wire [31:0] price, qty,
    input wire [47:0] timestamp,
    input wire [31:0] first_cycle, last_cycle, parse_cycle, apply_cycle, signal_cycle, cycle,
    output reg out_valid,
    input wire out_ready,
    output wire [159:0] out_data,
    output reg [31:0] out_first, out_last, out_parse, out_apply, out_signal, out_risk,
    input wire retire_valid,
    input wire [31:0] retire_id,
    input wire retire_fill,
    output reg [31:0] retire_errors, rejected, authorized, transmitted,
    output reg audit_valid,
    output reg [3:0] audit_status,
    output wire [15:0] outstanding,
    output wire signed [32:0] position
);
    localparam integer ADDR = MAX_LIVE > 1 ? $clog2(MAX_LIVE) : 1;
    localparam integer RESERVED_BITS = 32 + $clog2(MAX_LIVE);
    localparam integer EXPOSURE_BITS = RESERVED_BITS + 2;
    localparam [3:0] PASS = 0, KILLED = 1, INVALID = 2, QUANTITY = 3,
                     PRICE = 4, OUTSTANDING = 5, POSITION = 6, RATE = 7;

    reg [31:0] ledger_id [0:MAX_LIVE-1], ledger_qty [0:MAX_LIVE-1];
    reg ledger_sell [0:MAX_LIVE-1];
    reg [ADDR-1:0] read_ptr, write_ptr;
    reg [15:0] count;
    reg [RESERVED_BITS-1:0] reserved_buy, reserved_sell;
    reg signed [32:0] filled_position;
    reg [31:0] next_id;
    reg sent_before;
    reg [47:0] last_authorized;
    wire tx = out_valid && out_ready;
    wire retire = retire_valid && count != 0 && ledger_id[read_ptr] == retire_id;
    wire retired_sell = ledger_sell[read_ptr];
    wire [31:0] retired_qty = ledger_qty[read_ptr];
    reg [31:0] tx_id, tx_price, tx_qty;
    reg [47:0] tx_timestamp;
    reg tx_sell;
    wire [RESERVED_BITS-1:0] inc_buy = tx && !tx_sell ? RESERVED_BITS'(tx_qty) : 0;
    wire [RESERVED_BITS-1:0] inc_sell = tx && tx_sell ? RESERVED_BITS'(tx_qty) : 0;
    wire [RESERVED_BITS-1:0] dec_buy = retire && !retired_sell ? RESERVED_BITS'(retired_qty) : 0;
    wire [RESERVED_BITS-1:0] dec_sell = retire && retired_sell ? RESERVED_BITS'(retired_qty) : 0;
    wire [RESERVED_BITS-1:0] next_buy = reserved_buy - dec_buy + inc_buy;
    wire [RESERVED_BITS-1:0] next_sell = reserved_sell - dec_sell + inc_sell;
    wire signed [32:0] fill_delta = $signed({1'b0, retired_qty});
    wire signed [EXPOSURE_BITS-1:0] position_wide = EXPOSURE_BITS'(filled_position);
    wire signed [EXPOSURE_BITS-1:0] buy_bound = position_wide + $signed({2'b0, reserved_buy}) +
                                   (sell ? EXPOSURE_BITS'(0) : $signed(EXPOSURE_BITS'(qty)));
    wire signed [EXPOSURE_BITS-1:0] sell_bound = position_wide - $signed({2'b0, reserved_sell}) -
                                    (sell ? $signed(EXPOSURE_BITS'(qty)) : EXPOSURE_BITS'(0));
    wire signed [EXPOSURE_BITS-1:0] position_limit = $signed(EXPOSURE_BITS'(max_position));
    wire [47:0] elapsed = timestamp - last_authorized;
    order_encoder encoder (.sell(tx_sell), .id(tx_id), .price(tx_price),
                           .qty(tx_qty), .timestamp(tx_timestamp), .data(out_data));
    reg [3:0] decision;

    always @* begin
        decision = PASS;
        if (kill) decision = KILLED;
        else if (next_id == 0 || min_price > max_price ||
                 (sent_before && timestamp < last_authorized))
            decision = INVALID;
        else if (qty == 0 || qty > max_qty) decision = QUANTITY;
        else if (price < min_price || price > max_price) decision = PRICE;
        else if (count >= max_outstanding || count >= 16'(MAX_LIVE)) decision = OUTSTANDING;
        else if (buy_bound > position_limit || sell_bound < -position_limit) decision = POSITION;
        else if (sent_before && elapsed < 48'(min_spacing)) decision = RATE;
    end

    // The wire record is an irrevocable authorization until transfer or reset.
    // The single holding register also prevents a second candidate from spending its capacity.
    assign in_ready = !rst && !out_valid;
    assign outstanding = count;
    assign position = filled_position;

    always @(posedge clk) begin
        if (rst) begin
            read_ptr <= 0;
            write_ptr <= 0;
            count <= 0;
            reserved_buy <= 0;
            reserved_sell <= 0;
            filled_position <= 0;
            next_id <= FIRST_ID;
            last_authorized <= 0;
            sent_before <= 0;
            out_valid <= 0;
            audit_valid <= 0;
            retire_errors <= 0;
            rejected <= 0;
            authorized <= 0;
            transmitted <= 0;
        end else begin
            audit_valid <= 0;
            if (retire_valid && !retire)
                retire_errors <= retire_errors + 1;
            if (retire) begin
                read_ptr <= read_ptr == ADDR'(MAX_LIVE-1) ? ADDR'(0) : read_ptr + 1'b1;
                if (retire_fill)
                    filled_position <= retired_sell ? filled_position - fill_delta : filled_position + fill_delta;
            end
            if (tx || retire) begin
                reserved_buy <= next_buy;
                reserved_sell <= next_sell;
            end
            case ({tx, retire})
                2'b10: count <= count + 1;
                2'b01: count <= count - 1;
                default: begin end
            endcase
            if (tx) begin
                out_valid <= 0;
                transmitted <= transmitted + 1;
                ledger_id[write_ptr] <= tx_id;
                ledger_qty[write_ptr] <= tx_qty;
                ledger_sell[write_ptr] <= tx_sell;
                write_ptr <= write_ptr == ADDR'(MAX_LIVE-1) ? ADDR'(0) : write_ptr + 1'b1;
            end
            if (in_valid && in_ready) begin
                audit_valid <= 1;
                audit_status <= decision;
                if (decision == PASS) begin
                    out_valid <= 1;
                    tx_id <= next_id;
                    tx_price <= price;
                    tx_qty <= qty;
                    tx_timestamp <= timestamp;
                    tx_sell <= sell;
                    out_first <= first_cycle;
                    out_last <= last_cycle;
                    out_parse <= parse_cycle;
                    out_apply <= apply_cycle;
                    out_signal <= signal_cycle;
                    out_risk <= cycle;
                    next_id <= next_id + 1;
                    last_authorized <= timestamp;
                    sent_before <= 1;
                    authorized <= authorized + 1;
                end else
                    rejected <= rejected + 1;
            end
        end
    end
endmodule
