module order_book #(
    parameter integer SLOTS = 8,
    parameter integer LEVELS = 16,
    parameter [31:0] BASE_PRICE = 32'd1000000,
    parameter integer Q_BITS = 32 + $clog2(SLOTS)
) (
    input wire clk, rst,
    input wire in_valid,
    output wire in_ready,
    input wire [7:0] kind,
    input wire sell,
    input wire [63:0] order_id, new_id,
    input wire [31:0] qty, price,
    input wire [47:0] timestamp,
    input wire [31:0] first_cycle, last_cycle, parse_cycle, cycle,
    output reg out_valid,
    input wire out_ready,
    output reg [3:0] status,
    output reg [47:0] out_ts,
    output reg [31:0] out_first, out_last, out_parse, out_apply,
    output wire bid_valid, ask_valid,
    output wire [31:0] bid, ask, spread,
    output wire [Q_BITS-1:0] bid_qty, ask_qty,
    output reg [31:0] live_count
);
    localparam integer SLOT_BITS = SLOTS > 1 ? $clog2(SLOTS) : 1;
    localparam integer LEVEL_BITS = LEVELS > 1 ? $clog2(LEVELS) : 1;
    localparam integer LEAVES = 2 ** $clog2(LEVELS);
    localparam [3:0] OK = 0, MISSING = 1, DUPLICATE = 2, FULL = 3,
                     PRICE_RANGE = 4, BAD_QUANTITY = 5, BAD_EVENT = 6;

    reg [SLOTS-1:0] live, sides;
    reg [63:0] ids [0:SLOTS-1];
    reg [31:0] quantities [0:SLOTS-1];
    reg [LEVEL_BITS-1:0] levels [0:SLOTS-1];
    reg [Q_BITS-1:0] bids [0:LEVELS-1], asks [0:LEVELS-1];
    wire [31:0] price_index = price - BASE_PRICE;
    wire price_ok = price >= BASE_PRICE && price_index < 32'(LEVELS);
    wire [LEVEL_BITS-1:0] target = LEVEL_BITS'(price_index);
    reg found, free_exists, duplicate_new;
    reg [SLOT_BITS-1:0] existing, free_slot;

    always @* begin
        found = 0;
        free_exists = 0;
        duplicate_new = 0;
        existing = 0;
        free_slot = 0;
        for (integer slot = SLOTS-1; slot >= 0; slot = slot - 1) begin
            if (live[slot] && ids[slot] == order_id) begin
                found = 1;
                existing = SLOT_BITS'(slot);
            end
            if (live[slot] && ids[slot] == new_id)
                duplicate_new = 1;
            if (!live[slot]) begin
                free_exists = 1;
                free_slot = SLOT_BITS'(slot);
            end
        end
    end

    wire add = kind == "A";
    wire replace_order = kind == "U";
    wire reduce_order = kind == "E" || kind == "X";
    wire [31:0] old_qty = quantities[existing];
    wire [LEVEL_BITS-1:0] old_level = levels[existing];
    wire side = add ? sell : sides[existing];
    wire [31:0] removed = reduce_order ? qty : old_qty;
    wire same_level = replace_order && old_level == target;
    wire [Q_BITS-1:0] old_aggregate = side ? asks[old_level] : bids[old_level];
    wire [Q_BITS-1:0] new_aggregate = side ? asks[target] : bids[target];
    wire [Q_BITS-1:0] after_removal = old_aggregate - Q_BITS'(removed);
    wire [Q_BITS-1:0] after_insert = (same_level ? after_removal : new_aggregate) + Q_BITS'(qty);
    reg [3:0] decision;

    always @* begin
        decision = OK;
        if (add) begin
            if (order_id == 0) decision = BAD_EVENT;
            else if (found) decision = DUPLICATE;
            else if (!price_ok) decision = PRICE_RANGE;
            else if (qty == 0) decision = BAD_QUANTITY;
            else if (!free_exists) decision = FULL;
        end else if (!(replace_order || reduce_order || kind == "D"))
            decision = BAD_EVENT;
        else if (!found)
            decision = MISSING;
        else if (replace_order) begin
            if (new_id == 0) decision = BAD_EVENT;
            else if (duplicate_new) decision = DUPLICATE;
            else if (!price_ok) decision = PRICE_RANGE;
            else if (qty == 0) decision = BAD_QUANTITY;
        end else if (reduce_order && (qty == 0 || qty > old_qty))
            decision = BAD_QUANTITY;
    end

    assign in_ready = !rst && (!out_valid || out_ready);
    wire accept = in_valid && in_ready;
    wire commit = accept && decision == OK;
    wire erase = !add && !replace_order && removed == old_qty;
    wire [SLOT_BITS-1:0] write_slot = add ? free_slot : existing;
    wire [31:0] remaining_qty = old_qty - removed;

    always @(posedge clk) begin
        if (rst) begin
            live <= 0;
            live_count <= 0;
            out_valid <= 0;
        end else begin
            if (out_ready)
                out_valid <= 0;
            if (accept) begin
                out_valid <= 1;
                status <= decision;
                out_ts <= timestamp;
                out_first <= first_cycle;
                out_last <= last_cycle;
                out_parse <= parse_cycle;
                out_apply <= cycle;
            end
            if (commit) begin
                live[write_slot] <= !erase;
                if (add)
                    live_count <= live_count + 1;
                if (erase)
                    live_count <= live_count - 1;
                if (add || replace_order) begin
                    sides[write_slot] <= side;
                    ids[write_slot] <= add ? order_id : new_id;
                    levels[write_slot] <= target;
                    quantities[write_slot] <= qty;
                end else if (!erase)
                    quantities[write_slot] <= remaining_qty;
            end
        end
    end

    // Separate static write enables allow a replacement to update two levels atomically.
    for (genvar level = 0; level < LEVELS; level = level + 1) begin : aggregate
        wire insert_here = (add || replace_order) && target == LEVEL_BITS'(level);
        wire remove_here = !add && old_level == LEVEL_BITS'(level);
        wire [Q_BITS-1:0] next_qty = insert_here ? after_insert : after_removal;
        always @(posedge clk) begin
            if (rst) begin
                bids[level] <= 0;
                asks[level] <= 0;
            end else if (commit && (insert_here || remove_here)) begin
                if (side) asks[level] <= next_qty;
                else bids[level] <= next_qty;
            end
        end
    end

    // Tree picks the highest nonempty bid and the lowest nonempty ask.
    wire has_bid [1:2*LEAVES-1] /* verilator split_var */;
    wire has_ask [1:2*LEAVES-1] /* verilator split_var */;
    wire [LEVEL_BITS-1:0] bid_index [1:2*LEAVES-1] /* verilator split_var */;
    wire [LEVEL_BITS-1:0] ask_index [1:2*LEAVES-1] /* verilator split_var */;
    for (genvar node = 1; node < 2*LEAVES; node = node + 1) begin : bbo
        if (node >= LEAVES) begin : leaf
            localparam integer LEVEL = node - LEAVES;
            assign bid_index[node] = LEVEL_BITS'(LEVEL);
            assign ask_index[node] = LEVEL_BITS'(LEVEL);
            if (LEVEL < LEVELS) begin : in_range
                assign has_bid[node] = bids[LEVEL] != 0;
                assign has_ask[node] = asks[LEVEL] != 0;
            end else begin : padding
                assign has_bid[node] = 0;
                assign has_ask[node] = 0;
            end
        end else begin : branch
            assign has_bid[node] = has_bid[2*node] || has_bid[2*node+1];
            assign has_ask[node] = has_ask[2*node] || has_ask[2*node+1];
            assign bid_index[node] = has_bid[2*node+1] ? bid_index[2*node+1] : bid_index[2*node];
            assign ask_index[node] = has_ask[2*node] ? ask_index[2*node] : ask_index[2*node+1];
        end
    end

    assign bid_valid = has_bid[1];
    assign ask_valid = has_ask[1];
    assign bid = bid_valid ? BASE_PRICE + 32'(bid_index[1]) : 0;
    assign ask = ask_valid ? BASE_PRICE + 32'(ask_index[1]) : 0;
    assign bid_qty = bid_valid ? bids[bid_index[1]] : 0;
    assign ask_qty = ask_valid ? asks[ask_index[1]] : 0;
    assign spread = bid_valid && ask_valid && ask > bid ? ask - bid : 0;

`ifdef NANOTRADE_ASSERT
    // Recompute every level from the authoritative slots, including non-BBO levels.
    always @(posedge clk) if (!rst) begin : check_book
        integer count;
        reg [Q_BITS-1:0] sum_bid, sum_ask;
        count = 0;
        for (integer slot = 0; slot < SLOTS; slot = slot + 1)
            if (live[slot]) begin
                count = count + 1;
                assert (quantities[slot] != 0 && 32'(levels[slot]) < LEVELS);
                for (integer next_slot = slot+1; next_slot < SLOTS; next_slot = next_slot + 1)
                    assert (!live[next_slot] || ids[slot] != ids[next_slot]);
            end
        assert (32'(count) == live_count);
        for (integer level = 0; level < LEVELS; level = level + 1) begin
            sum_bid = 0;
            sum_ask = 0;
            for (integer slot = 0; slot < SLOTS; slot = slot + 1)
                if (live[slot] && levels[slot] == LEVEL_BITS'(level)) begin
                    if (sides[slot]) sum_ask = sum_ask + Q_BITS'(quantities[slot]);
                    else sum_bid = sum_bid + Q_BITS'(quantities[slot]);
                end
            assert (sum_bid == bids[level] && sum_ask == asks[level]);
        end
    end
`endif
endmodule
