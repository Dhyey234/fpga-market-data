module units;
    reg clk = 0, rst = 1;
    reg [31:0] cycle = 0;

    task automatic step;
        #5 clk = 1;
        #5 clk = 0;
        cycle = cycle + 1;
        #1;
    endtask

    reg p_valid = 0, p_take = 0;
    reg [7:0] p_byte = 0;
    wire p_ready, p_out;
    wire [7:0] p_kind;
    wire [63:0] p_id;
    wire [47:0] p_ts;
    wire [31:0] p_first, p_last, p_decoded, p_frames;
    itch_parser parser (
        .clk(clk), .rst(rst), .in_valid(p_valid), .in_ready(p_ready), .in_byte(p_byte),
        .cycle(cycle), .out_valid(p_out), .out_ready(p_take), .kind(p_kind), .order_id(p_id),
        .timestamp(p_ts), .first_cycle(p_first), .last_cycle(p_last), .parse_cycle(p_decoded),
        .frames(p_frames)
    );

    task automatic put(input reg [7:0] value);
        p_valid = 1;
        p_byte = value;
        #1;
        assert (p_ready) else $fatal(1, "unexpected parser stall");
        step();
        p_valid = 0;
    endtask

    task automatic put_delete(input reg [63:0] id);
        reg [151:0] data;
        data = {"D", 16'd42, 16'h9988, 48'h010203040506, id};
        put(0);
        put(19);
        for (integer i = 18; i >= 0; i = i - 1)
            put(data[8*i +: 8]);
    endtask

    reg b_valid = 0, b_take = 0;
    reg [7:0] b_kind = 0;
    reg [63:0] b_id = 0;
    reg [31:0] b_input_qty = 0;
    wire b_ready, b_out;
    wire [3:0] b_status;
    wire [31:0] bid, live;
    wire [31:0] bid_qty;
    order_book #(.SLOTS(1), .LEVELS(3)) book (
        .clk(clk), .rst(rst), .in_valid(b_valid), .in_ready(b_ready), .kind(b_kind),
        .sell(1'b0), .order_id(b_id), .new_id(64'd2), .qty(b_input_qty), .price(32'd1000002),
        .timestamp(48'd0), .first_cycle(32'd0), .last_cycle(32'd0), .parse_cycle(32'd0),
        .cycle(cycle), .out_valid(b_out), .out_ready(b_take), .status(b_status),
        .bid(bid), .bid_qty(bid_qty), .live_count(live)
    );

    task automatic book_event(input reg [7:0] kind, input reg [63:0] id, input reg [31:0] qty);
        b_valid = 1;
        b_kind = kind;
        b_id = id;
        b_input_qty = qty;
        #1;
        assert (b_ready) else $fatal(1, "unexpected book stall");
        step();
        b_valid = 0;
        assert (b_out);
    endtask

    reg r_valid = 0, r_take = 0, kill = 0, retire_valid = 0;
    reg [31:0] retire_id = 0;
    wire r_ready, r_out, r_audit;
    wire [3:0] r_status;
    wire [159:0] r_data;
    wire [31:0] r_authorized, r_transmitted, r_errors;
    wire [15:0] outstanding;
    wire signed [32:0] position;
    risk_gate #(.MAX_LIVE(1), .FIRST_ID(32'hffffffff)) risk (
        .clk(clk), .rst(rst), .kill(kill), .max_qty(32'd2), .max_position(32'd2),
        .min_price(32'd1000002), .max_price(32'd1000002), .min_spacing(32'd0),
        .max_outstanding(16'd1), .in_valid(r_valid), .in_ready(r_ready), .sell(1'b1),
        .price(32'd1000002), .qty(32'd2), .timestamp(48'h010203040506),
        .first_cycle(32'd0), .last_cycle(32'd0), .parse_cycle(32'd0), .apply_cycle(32'd0),
        .signal_cycle(32'd0), .cycle(cycle), .out_valid(r_out), .out_ready(r_take),
        .out_data(r_data), .retire_valid(retire_valid), .retire_id(retire_id),
        .retire_fill(1'b1), .audit_valid(r_audit), .audit_status(r_status),
        .authorized(r_authorized), .transmitted(r_transmitted), .retire_errors(r_errors),
        .outstanding(outstanding), .position(position)
    );

    reg f_put = 0, f_take = 0;
    reg [7:0] f_in = 0;
    wire f_ready, f_valid;
    wire [7:0] f_out;
    wire [31:0] f_used;
    stream_fifo #(.WIDTH(8), .DEPTH(3)) fifo (
        .clk(clk), .rst(rst), .in_valid(f_put), .in_ready(f_ready), .in_data(f_in),
        .out_valid(f_valid), .out_ready(f_take), .out_data(f_out), .occupancy(f_used)
    );

    initial begin
        step();
        rst = 0;
        put_delete(64'h1020304050607080);
        step();
        assert (p_out && p_kind == "D" && p_id == 64'h1020304050607080 &&
                p_ts == 48'h010203040506 && p_last - p_first == 20 && p_decoded == p_last + 1);
        put_delete(64'hffeeddccbbaa9988);
        assert (!p_ready && p_frames == 1 && p_id == 64'h1020304050607080);
        p_take = 1;
        step();
        assert (p_out && p_id == 64'hffeeddccbbaa9988 && p_frames == 2);
        step();
        assert (!p_out);

        book_event("A", 1, 32'hffffffff);
        assert (b_status == 0 && bid == 1000002 && bid_qty == 32'hffffffff && live == 1);
        assert (!b_ready);
        step();
        assert (b_out && bid_qty == 32'hffffffff);
        b_take = 1;
        book_event("A", 3, 1);
        assert (b_status == 3 && live == 1);
        book_event("U", 1, 10);
        assert (b_status == 0 && bid_qty == 10 && live == 1);
        book_event("E", 2, 11);
        assert (b_status == 5 && bid_qty == 10);
        book_event("X", 2, 10);
        assert (b_status == 0 && live == 0 && bid == 0);

        r_valid = 1;
        assert (r_ready);
        step();
        r_valid = 0;
        assert (r_audit && r_status == 0 && r_out && !r_ready && outstanding == 0);
        assert (r_data == {8'h4e, 8'h01, 32'hffffffff, 32'd1000002, 32'd2, 48'h010203040506});
        kill = 1;
        step();
        assert (r_out && r_transmitted == 0);
        r_take = 1;
        step();
        assert (!r_out && r_transmitted == 1 && r_authorized == 1 && outstanding == 1);
        retire_valid = 1;
        retire_id = 17;
        step();
        assert (r_errors == 1 && outstanding == 1);
        retire_id = 32'hffffffff;
        step();
        assert (outstanding == 0 && position == -33'sd2);
        step();
        assert (r_errors == 2 && position == -33'sd2);
        retire_valid = 0;
        r_valid = 1;
        step();
        assert (r_audit && r_status == 1 && !r_out);
        kill = 0;
        step();
        assert (r_audit && r_status == 2 && !r_out && r_transmitted == 1);
        r_valid = 0;

        f_put = 1;
        for (integer i = 1; i <= 3; i = i + 1) begin
            f_in = 8'(i);
            assert (f_ready);
            step();
        end
        f_in = 4;
        assert (!f_ready && f_used == 3 && f_out == 1);
        step();
        assert (f_out == 1);
        f_take = 1;
        #1;
        assert (f_ready);
        step();
        assert (f_used == 3 && f_out == 2);
        f_put = 0;
        for (integer i = 2; i <= 4; i = i + 1) begin
            assert (f_valid && f_out == 8'(i));
            step();
        end
        assert (!f_valid && f_used == 0);
        $display("PASS standalone parser, book, risk and FIFO tests");
        $finish;
    end
endmodule
