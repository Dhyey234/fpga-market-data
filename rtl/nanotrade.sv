module nanotrade #(
    parameter integer ORDER_SLOTS = 8,
    parameter integer PRICE_LEVELS = 16,
    parameter [31:0] BASE_PRICE = 32'd1000000,
    parameter [15:0] STOCK_LOCATE = 16'd42,
    parameter [63:0] STOCK = 64'h4e414e4f20202020,
    parameter integer EVENT_FIFO_DEPTH = 4,
    parameter integer RISK_SLOTS = 4,
    parameter [31:0] FIRST_ORDER_ID = 32'd1,
    localparam integer Q_BITS = 32 + $clog2(ORDER_SLOTS)
) (
    input wire clk, rst,
    input wire in_valid,
    output wire in_ready,
    input wire [7:0] in_byte,
    output wire out_valid,
    input wire out_ready,
    output wire [159:0] out_data,
    output wire [31:0] out_first, out_last, out_parse, out_apply, out_signal, out_risk,
    input wire cfg_valid,
    input wire [3:0] cfg_addr,
    input wire [31:0] cfg_data,
    input wire retire_valid,
    input wire [31:0] retire_id,
    input wire retire_fill,
    output wire [15:0] outstanding,
    output wire signed [32:0] position,
    output wire audit_book_valid,
    output wire [3:0] audit_book_status,
    output wire [47:0] audit_book_ts,
    output wire audit_bid_valid, audit_ask_valid,
    output wire [31:0] audit_bid, audit_ask, audit_spread,
    output wire [Q_BITS-1:0] audit_bid_qty, audit_ask_qty,
    output wire [31:0] book_live,
    output wire audit_risk_valid,
    output wire [3:0] audit_risk_status,
    output reg [31:0] cycles, ingress_bytes, ingress_stall, egress_stall, fifo_peak,
    output wire [31:0] frames, malformed, unsupported, filtered,
    output reg [31:0] book_updates, book_errors,
    output wire [31:0] retire_errors, rejected, authorized, transmitted
);
    reg kill;
    reg [2:0] mode;
    reg [8:0] imbalance_q8;
    reg [31:0] min_spread, quote_qty, max_qty, max_position, min_price, max_price, min_spacing;
    reg [15:0] max_outstanding;

    always @(posedge clk) begin
        if (rst) begin
            kill <= 1;
            mode <= 0;
            imbalance_q8 <= 9'd64;
            min_spread <= 1;
            quote_qty <= 1;
            max_qty <= 1;
            max_position <= 4;
            min_price <= BASE_PRICE;
            max_price <= BASE_PRICE + 32'(PRICE_LEVELS-1);
            min_spacing <= 0;
            max_outstanding <= 16'(RISK_SLOTS);
        end else if (cfg_valid) begin
            case (cfg_addr)
                0: begin
                    mode <= cfg_data[2:0];
                    kill <= cfg_data[8];
                end
                1: imbalance_q8 <= cfg_data[8:0];
                2: min_spread <= cfg_data;
                3: quote_qty <= cfg_data;
                4: max_qty <= cfg_data;
                5: max_position <= cfg_data;
                6: min_price <= cfg_data;
                7: max_price <= cfg_data;
                8: max_outstanding <= cfg_data[15:0];
                9: min_spacing <= cfg_data;
                default: begin end
            endcase
        end
    end

    wire p_valid, p_ready, p_sell;
    wire [7:0] p_kind;
    wire [63:0] p_id, p_new;
    wire [31:0] p_qty, p_price, p_first, p_last, p_parse;
    wire [47:0] p_ts;

    itch_parser #(.STOCK_LOCATE(STOCK_LOCATE), .STOCK(STOCK)) parser (
        .clk(clk), .rst(rst), .in_valid(in_valid), .in_ready(in_ready), .in_byte(in_byte),
        .cycle(cycles), .out_valid(p_valid), .out_ready(p_ready), .kind(p_kind),
        .sell(p_sell), .order_id(p_id), .new_id(p_new), .qty(p_qty), .price(p_price),
        .timestamp(p_ts), .first_cycle(p_first), .last_cycle(p_last), .parse_cycle(p_parse),
        .frames(frames), .malformed(malformed), .unsupported(unsupported), .filtered(filtered)
    );

    localparam integer EVENT_WIDTH = 8 + 1 + 2*64 + 2*32 + 48 + 3*32;
    wire f_valid, f_ready, f_sell;
    wire [7:0] f_kind;
    wire [63:0] f_id, f_new;
    wire [31:0] f_qty, f_price, f_first, f_last, f_parse, fifo_used;
    wire [47:0] f_ts;

    stream_fifo #(.WIDTH(EVENT_WIDTH), .DEPTH(EVENT_FIFO_DEPTH)) events (
        .clk(clk), .rst(rst), .in_valid(p_valid), .in_ready(p_ready),
        .in_data({p_kind, p_sell, p_id, p_new, p_qty, p_price, p_ts, p_first, p_last, p_parse}),
        .out_valid(f_valid), .out_ready(f_ready),
        .out_data({f_kind, f_sell, f_id, f_new, f_qty, f_price, f_ts, f_first, f_last, f_parse}),
        .occupancy(fifo_used)
    );

    wire b_valid, b_ready;
    wire [31:0] b_first, b_last, b_parse, b_apply;
    assign audit_book_valid = b_valid && b_ready;
    order_book #(.SLOTS(ORDER_SLOTS), .LEVELS(PRICE_LEVELS), .BASE_PRICE(BASE_PRICE)) book (
        .clk(clk), .rst(rst), .in_valid(f_valid), .in_ready(f_ready), .kind(f_kind),
        .sell(f_sell), .order_id(f_id), .new_id(f_new), .qty(f_qty), .price(f_price),
        .timestamp(f_ts), .first_cycle(f_first), .last_cycle(f_last), .parse_cycle(f_parse),
        .cycle(cycles), .out_valid(b_valid), .out_ready(b_ready), .status(audit_book_status),
        .out_ts(audit_book_ts), .out_first(b_first), .out_last(b_last), .out_parse(b_parse),
        .out_apply(b_apply), .bid_valid(audit_bid_valid), .ask_valid(audit_ask_valid),
        .bid(audit_bid), .ask(audit_ask), .spread(audit_spread), .bid_qty(audit_bid_qty),
        .ask_qty(audit_ask_qty), .live_count(book_live)
    );

    wire s_valid, s_ready, s_sell;
    wire [31:0] s_qty, s_price, s_first, s_last, s_parse, s_apply, s_signal;
    wire [47:0] s_ts;
    order_signal #(.Q_BITS(Q_BITS)) strategy (
        .clk(clk), .rst(rst), .mode(mode), .imbalance_q8(imbalance_q8),
        .min_spread(min_spread), .quote_qty(quote_qty), .in_valid(b_valid), .in_ready(b_ready),
        .book_ok(audit_book_status == 0), .bid_valid(audit_bid_valid), .ask_valid(audit_ask_valid),
        .bid(audit_bid), .ask(audit_ask), .spread(audit_spread),
        .bid_qty(audit_bid_qty), .ask_qty(audit_ask_qty), .timestamp(audit_book_ts),
        .first_cycle(b_first), .last_cycle(b_last), .parse_cycle(b_parse), .apply_cycle(b_apply),
        .cycle(cycles), .out_valid(s_valid), .out_ready(s_ready), .sell(s_sell),
        .price(s_price), .qty(s_qty), .out_ts(s_ts), .out_first(s_first), .out_last(s_last),
        .out_parse(s_parse), .out_apply(s_apply), .out_signal(s_signal)
    );

    risk_gate #(.MAX_LIVE(RISK_SLOTS), .FIRST_ID(FIRST_ORDER_ID)) risk (
        .clk(clk), .rst(rst), .kill(kill), .max_qty(max_qty), .max_position(max_position),
        .min_price(min_price), .max_price(max_price), .min_spacing(min_spacing),
        .max_outstanding(max_outstanding), .in_valid(s_valid), .in_ready(s_ready),
        .sell(s_sell), .price(s_price), .qty(s_qty), .timestamp(s_ts),
        .first_cycle(s_first), .last_cycle(s_last), .parse_cycle(s_parse), .apply_cycle(s_apply),
        .signal_cycle(s_signal), .cycle(cycles), .out_valid(out_valid), .out_ready(out_ready),
        .out_data(out_data), .out_first(out_first), .out_last(out_last), .out_parse(out_parse),
        .out_apply(out_apply), .out_signal(out_signal), .out_risk(out_risk),
        .retire_valid(retire_valid), .retire_id(retire_id), .retire_fill(retire_fill),
        .retire_errors(retire_errors), .rejected(rejected), .authorized(authorized),
        .transmitted(transmitted), .audit_valid(audit_risk_valid), .audit_status(audit_risk_status),
        .outstanding(outstanding), .position(position)
    );

    always @(posedge clk) begin
        if (rst) begin
            cycles <= 0;
            ingress_bytes <= 0;
            ingress_stall <= 0;
            egress_stall <= 0;
            fifo_peak <= 0;
            book_updates <= 0;
            book_errors <= 0;
        end else begin
            cycles <= cycles + 1;
            if (in_valid && in_ready) ingress_bytes <= ingress_bytes + 1;
            if (in_valid && !in_ready) ingress_stall <= ingress_stall + 1;
            if (out_valid && !out_ready) egress_stall <= egress_stall + 1;
            if (fifo_used > fifo_peak) fifo_peak <= fifo_used;
            if (audit_book_valid) begin
                if (audit_book_status == 0) book_updates <= book_updates + 1;
                else book_errors <= book_errors + 1;
            end
        end
    end

`ifdef NANOTRADE_ASSERT
    assert property (@(posedge clk) disable iff (rst)
        in_valid && !in_ready |=> in_valid && $stable(in_byte));
    assert property (@(posedge clk) disable iff (rst)
        out_valid && !out_ready |=> out_valid &&
            $stable({out_data, out_first, out_last, out_parse, out_apply, out_signal, out_risk}));
    assert property (@(posedge clk) disable iff (rst) fifo_used <= EVENT_FIFO_DEPTH);
    assert property (@(posedge clk) disable iff (rst) 32'(outstanding) <= RISK_SLOTS);
    assert property (@(posedge clk) disable iff (rst)
        (transmitted + {31'b0, out_valid}) == authorized);
`endif
endmodule
