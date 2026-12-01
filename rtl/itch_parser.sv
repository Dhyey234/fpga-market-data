module itch_parser #(
    parameter [15:0] STOCK_LOCATE = 16'd42,
    parameter [63:0] STOCK = 64'h4e414e4f20202020
) (
    input  wire        clk, rst,
    input  wire        in_valid,
    output wire        in_ready,
    input  wire [7:0]  in_byte,
    input  wire [31:0] cycle,
    output reg         out_valid,
    input  wire        out_ready,
    output reg  [7:0]  kind,
    output reg         sell,
    output reg  [63:0] order_id, new_id,
    output reg  [31:0] qty, price,
    output reg  [47:0] timestamp,
    output reg  [31:0] first_cycle, last_cycle, parse_cycle,
    output reg  [31:0] frames, malformed, unsupported, filtered
);
    localparam [1:0] LENGTH_HI = 0, LENGTH_LO = 1, PAYLOAD = 2, DECODE = 3;
    reg [1:0] state;
    reg [15:0] length, remaining;
    reg [5:0] offset;
    reg [319:0] payload;
    wire [47:0] unused_fields = {payload[295:280], payload[31:0]};
    reg [31:0] started, ended;

    // Byte offset zero occupies the most significant octet.
    wire [7:0] message = payload[319 -: 8];
    wire [15:0] locate = payload[311 -: 16];
    wire [47:0] ts = payload[279 -: 48];
    wire [63:0] id = payload[231 -: 64];
    wire [7:0] side = payload[167 -: 8];
    wire is_add = message == "A" || message == "F";
    wire [31:0] shares = is_add ? payload[159 -: 32] :
                         message == "U" ? payload[103 -: 32] : payload[167 -: 32];
    wire [31:0] px = is_add ? payload[63 -: 32] : payload[71 -: 32];
    wire [63:0] replacement = payload[167 -: 64];

    reg [15:0] expected;
    always @* begin
        case (message)
            "A": expected = 36;
            "F": expected = 40;
            "E": expected = 31;
            "C": expected = 36;
            "X": expected = 23;
            "D": expected = 19;
            "U": expected = 35;
            default: expected = 0;
        endcase
    end

    wire decode_ready = !out_valid || out_ready;
    // Decode the finished frame while accepting the next length's high byte.
    assign in_ready = !rst && (state != DECODE || decode_ready);
    always @(posedge clk) begin
        if (rst) begin
            state <= LENGTH_HI;
            out_valid <= 0;
            frames <= 0;
            malformed <= 0;
            unsupported <= 0;
            filtered <= 0;
        end else begin
            if (out_valid && out_ready)
                out_valid <= 0;
            if (in_valid && in_ready) begin
                case (state)
                    LENGTH_HI: begin
                        length[15:8] <= in_byte;
                        started <= cycle;
                        state <= LENGTH_LO;
                    end
                    LENGTH_LO: begin
                        length[7:0] <= in_byte;
                        remaining <= {length[15:8], in_byte};
                        offset <= 0;
                        if ({length[15:8], in_byte} == 0) begin
                            frames <= frames + 1;
                            malformed <= malformed + 1;
                            state <= LENGTH_HI;
                        end else
                            state <= PAYLOAD;
                    end
                    PAYLOAD: begin
                        if (offset < 40) begin
                            // A fixed byte write enable for each lane maps to registers.
                            for (integer lane = 0; lane < 40; lane = lane + 1)
                                if (offset == 6'(lane))
                                    payload[319 - lane*8 -: 8] <= in_byte;
                            offset <= offset + 1;
                        end
                        remaining <= remaining - 1;
                        if (remaining == 1) begin
                            ended <= cycle;
                            state <= DECODE;
                        end
                    end
                    default: begin end
                endcase
            end
            if (state == DECODE && decode_ready) begin
                frames <= frames + 1;
                if (in_valid) begin
                    length[15:8] <= in_byte;
                    started <= cycle;
                    state <= LENGTH_LO;
                end else
                    state <= LENGTH_HI;
                if (expected == 0)
                    unsupported <= unsupported + 1;
                else if (length != expected || id == 0 || ts >= 48'd86400000000000 ||
                         (message != "D" && shares == 0) ||
                         (is_add && (px == 0 || (side != "B" && side != "S"))) ||
                         (message == "U" && (px == 0 || replacement == 0)) ||
                         (message == "C" && payload[71 -: 8] != "N" && payload[71 -: 8] != "Y"))
                    malformed <= malformed + 1;
                else if (locate != STOCK_LOCATE || (is_add && payload[127 -: 64] != STOCK))
                    filtered <= filtered + 1;
                else begin
                    kind <= is_add ? "A" : message == "C" ? "E" : message;
                    sell <= is_add && side == "S";
                    order_id <= id;
                    new_id <= message == "U" ? replacement : 64'd0;
                    qty <= message == "D" ? 32'd0 : shares;
                    price <= (is_add || message == "U") ? px : 32'd0;
                    timestamp <= ts;
                    first_cycle <= started;
                    last_cycle <= ended;
                    parse_cycle <= cycle;
                    out_valid <= 1;
                end
            end
        end
    end
endmodule
