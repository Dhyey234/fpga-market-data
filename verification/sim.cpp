#include "Vnanotrade.h"
#include "engine.hpp"
#include "verilated.h"
#include "verilated_vcd_c.h"

#include <algorithm>
#include <array>
#include <deque>
#include <fstream>
#include <iostream>
#include <memory>
#include <random>
#include <stdexcept>
#include <string>

namespace {
using namespace nano;
namespace fs = std::filesystem;

struct Profile {
    std::string name, capture;
    Config config;
    enum class Traffic { continuous, burst, stalled } traffic = Traffic::continuous;
    enum class Retire { none, cancel, fill, late } retire = Retire::cancel;
    bool bogus_retire = false;
};

struct Summary {
    std::array<unsigned, 4> parse{};
    std::array<unsigned, 7> book{};
    std::array<unsigned, 8> risk{};
    unsigned active_cycles = 0, bytes = 0, ingress_stall = 0, egress_stall = 0;
    unsigned fifo_peak = 0, transmitted = 0, retire_errors = 0, risk_peak = 0;
    unsigned book_peak = 0;
    std::int64_t position = 0;
};

void verify(bool ok, const std::string& problem) {
    if (!ok) throw std::runtime_error(problem);
}

class Simulation {
public:
    explicit Simulation(const fs::path& wave = {}) : dut_(one_thread(context_)) {
        if (!wave.empty()) {
            context_.traceEverOn(true);
            trace_ = std::make_unique<VerilatedVcdC>();
            dut_.trace(trace_.get(), 3);
            trace_->open(wave.c_str());
        }
        dut_.clk = 0;
        dut_.rst = 0;
        dut_.in_valid = 0;
        dut_.in_byte = 0;
        dut_.out_ready = 0;
        dut_.cfg_valid = 0;
        dut_.retire_valid = 0;
    }

    ~Simulation() {
        Verilated::threadContextp(&context_);
        dut_.final();
        if (trace_) trace_->close();
    }

    void reset() {
        dut_.rst = 1;
        dut_.cfg_valid = 0;
        dut_.retire_valid = 0;
        dut_.in_valid = 0;
        dut_.out_ready = 0;
        lower();
        edge();
        lower();
        edge();
        dut_.rst = 0;
        lower();
        verify(!dut_.out_valid && !dut_.audit_book_valid && !dut_.frames &&
               !dut_.outstanding && !dut_.book_live && !dut_.cycles, "reset left state behind");
    }

    void check_reset(const Bytes& sample) {
        reset();
        // Reset midway through a payload, then again with an authorized order stalled.
        for (unsigned i = 0; i < 17; ++i) {
            dut_.in_valid = 1;
            dut_.in_byte = sample.at(i);
            lower();
            verify(dut_.in_ready, "partial input unexpectedly blocked");
            edge();
        }
        reset();
        write(0, 2);
        for (const auto byte : sample) {
            dut_.in_valid = 1;
            dut_.in_byte = byte;
            do {
                lower();
                edge();
            } while (!ready_before_);
        }
        dut_.in_valid = 0;
        for (int i = 0; i < 15; ++i) {
            lower();
            edge();
        }
        verify(dut_.out_valid && dut_.authorized == 1 && dut_.transmitted == 0,
               "reset test failed to build pending order");
        reset();
        verify(dut_.authorized == 0 && dut_.transmitted == 0 && dut_.malformed == 0,
               "reset did not clear counters");
    }

    Summary run(const Profile& profile, const Bytes& bytes, std::ostream& latency) {
        reset();
        const auto& cfg = profile.config;
        write(0, cfg.mode | (cfg.kill ? 256 : 0));
        write(1, cfg.imbalance_q8);
        write(2, cfg.min_spread);
        write(3, cfg.quote_qty);
        write(4, cfg.max_qty);
        write(5, cfg.max_position);
        write(6, cfg.min_price);
        write(7, cfg.max_price);
        write(8, cfg.max_outstanding);
        write(9, cfg.min_spacing);

        Engine model({}, cfg);
        Summary counts;
        std::deque<Event> events;
        Capture capture(bytes);
        while (const auto record = capture.next()) {
            const auto [status, event] = model.decode(*record);
            ++counts.parse.at(static_cast<unsigned>(status));
            if (status == Parse::ok)
                events.push_back(event);
        }
        verify(capture.consumed() == bytes.size(), "unexpected truncated fixture");
        const auto frames = counts.parse[0] + counts.parse[1] + counts.parse[2] + counts.parse[3];

        std::deque<Candidate> proposals;
        std::optional<Authorized> pending;
        std::deque<std::uint32_t> completions;
        std::size_t cursor = 0;
        const auto start_cycle = dut_.cycles;
        bool holding_byte = false;
        unsigned idle_tail = 0;
        bool sent_bogus_late = false;

        for (unsigned tick = 0; tick < bytes.size() * 8 + 3000; ++tick) {
            const bool burst = profile.traffic == Profile::Traffic::burst;
            const bool stalled = profile.traffic == Profile::Traffic::stalled;
            const bool offer = cursor < bytes.size() && (holding_byte || !burst || tick % 256 < 192);
            const bool ready = !stalled || (tick >= 730 && tick % 1250 >= 425);
            const bool bogus_late = profile.bogus_retire && profile.retire == Profile::Retire::late &&
                                    completions.size() >= 2 && !sent_bogus_late;
            const bool settle = !completions.empty() &&
                                (profile.retire == Profile::Retire::cancel ||
                                 profile.retire == Profile::Retire::fill ||
                                 (profile.retire == Profile::Retire::late &&
                                  (tick % 145 == 0 || cursor == bytes.size())));
            dut_.out_ready = ready;
            dut_.in_valid = offer;
            if (offer)
                dut_.in_byte = bytes[cursor];
            dut_.retire_valid = (profile.bogus_retire && tick == 0) || bogus_late || settle;
            dut_.retire_id = bogus_late ? completions[1] : settle ? completions.front() : 1;
            dut_.retire_fill = profile.retire == Profile::Retire::fill;
            if (bogus_late) sent_bogus_late = true;
            lower();
            const auto cycle = dut_.cycles;
            const auto require = [&](bool ok, const std::string& description) {
                if (!ok) throw std::runtime_error(profile.name + " cycle " + std::to_string(cycle) +
                                                  " " + description);
            };
            holding_byte = offer && !dut_.in_ready;
            if (offer && dut_.in_ready) ++cursor;
            const bool transmission = ready && dut_.out_valid;
            require(static_cast<bool>(dut_.out_valid) == pending.has_value(),
                    "wire valid diverges from authorization");
            if (dut_.out_valid) {
                Wire actual{};
                for (unsigned i = 0; i < actual.size(); ++i) {
                    const unsigned reversed = static_cast<unsigned>(actual.size()) - 1 - i;
                    actual[i] = static_cast<Byte>(dut_.out_data[reversed / 4] >> (reversed % 4 * 8));
                }
                require(actual == pending->encode(), "outbound bytes differ");
            }
            if (transmission) {
                require(dut_.out_first < dut_.out_last && dut_.out_last < dut_.out_parse &&
                        dut_.out_parse < dut_.out_apply && dut_.out_apply < dut_.out_signal &&
                        dut_.out_signal < dut_.out_risk && dut_.out_risk < cycle, "invalid trace order");
                if (!stalled) {
                    require(dut_.out_parse - dut_.out_last == 1 &&
                            dut_.out_apply - dut_.out_parse == 2 &&
                            dut_.out_signal - dut_.out_apply == 1 &&
                            dut_.out_risk - dut_.out_signal == 1 && cycle - dut_.out_risk == 1,
                            "unexpected uncontended latency");
                }
                latency << profile.name << ',' << pending->id << ',' << dut_.out_first << ','
                        << dut_.out_last << ',' << dut_.out_parse << ',' << dut_.out_apply << ','
                        << dut_.out_signal << ',' << dut_.out_risk << ',' << cycle << '\n';
            }

            if (dut_.audit_book_valid) {
                require(!events.empty(), "unexpected parsed event");
                const auto event = events.front();
                events.pop_front();
                const auto result = model.apply(event);
                ++counts.book.at(static_cast<unsigned>(result));
                const auto top = model.snapshot();
                counts.book_peak = std::max(counts.book_peak, unsigned(top.live));
                require(dut_.audit_book_status == static_cast<unsigned>(result) &&
                        dut_.audit_book_ts == event.timestamp, "book event/status mismatch");
                require(dut_.audit_bid == top.bid && dut_.audit_ask == top.ask &&
                        bool(dut_.audit_bid_valid) == (top.bid != 0) &&
                        bool(dut_.audit_ask_valid) == (top.ask != 0) &&
                        dut_.audit_bid_qty == top.bid_qty && dut_.audit_ask_qty == top.ask_qty &&
                        dut_.audit_spread == top.spread && dut_.book_live == top.live,
                        "BBO, aggregate, spread or occupancy mismatch");
                if (result == Book::ok)
                    if (auto proposal = model.signal(event, top))
                        proposals.push_back(*proposal);
            }

            edge();
            if (dut_.audit_risk_valid) {
                require(!pending && !proposals.empty(), "unexpected risk decision");
                const auto expected = model.check(proposals.front());
                proposals.pop_front();
                ++counts.risk.at(static_cast<unsigned>(expected.status));
                require(dut_.audit_risk_status == static_cast<unsigned>(expected.status),
                        "risk outcome differs from reference");
                pending = expected.authorized;
            }
            if (dut_.retire_valid) {
                if (model.retire(dut_.retire_id, dut_.retire_fill))
                    completions.pop_front();
                else
                    ++counts.retire_errors;
            }
            if (transmission) {
                ++counts.transmitted;
                model.transmit(*pending);
                if (profile.retire != Profile::Retire::none)
                    completions.push_back(pending->id);
                pending.reset();
            }
            const auto raw_position = static_cast<std::int64_t>(dut_.position);
            counts.position = raw_position & (1LL << 32) ? raw_position - (1LL << 33) : raw_position;
            require(dut_.outstanding == model.outstanding() && counts.position == model.position(),
                    "risk ledger differs from reference");
            counts.risk_peak = std::max(counts.risk_peak, unsigned(dut_.outstanding));
            if (cursor == bytes.size() && dut_.frames == frames && events.empty() &&
                proposals.empty() && !pending && completions.empty()) {
                if (idle_tail++ == 0) counts.active_cycles = dut_.cycles - start_cycle;
                if (idle_tail == 12) break;
            }
        }
        verify(counts.active_cycles != 0, profile.name + " did not drain");
        verify(dut_.ingress_bytes == bytes.size() && dut_.frames == frames &&
               dut_.malformed == counts.parse[1] && dut_.unsupported == counts.parse[2] &&
               dut_.filtered == counts.parse[3], profile.name + " parser counters differ");
        verify(dut_.book_updates == counts.book[0] && dut_.book_errors == counts.parse[0] - counts.book[0],
               profile.name + " book counters differ");
        unsigned rejected = 0;
        for (unsigned i = 1; i < counts.risk.size(); ++i) rejected += counts.risk[i];
        verify(dut_.authorized == counts.risk[0] && dut_.rejected == rejected &&
               dut_.transmitted == counts.transmitted && dut_.retire_errors == counts.retire_errors,
               profile.name + " risk counters differ");
        counts.bytes = dut_.ingress_bytes;
        counts.ingress_stall = dut_.ingress_stall;
        counts.egress_stall = dut_.egress_stall;
        counts.fifo_peak = dut_.fifo_peak;
        return counts;
    }

private:
    static VerilatedContext* one_thread(VerilatedContext& context) {
        context.threads(1);
        return &context;
    }

    VerilatedContext context_;
    Vnanotrade dut_;
    std::unique_ptr<VerilatedVcdC> trace_;
    bool ready_before_ = false;

    void lower() {
        dut_.clk = 0;
        dut_.eval();
    }

    void edge() {
        ready_before_ = dut_.in_ready;
        if (trace_) trace_->dump(context_.time());
        context_.timeInc(1);
        dut_.clk = 1;
        dut_.eval();
        if (trace_) trace_->dump(context_.time());
        context_.timeInc(1);
    }

    void write(unsigned address, unsigned value) {
        dut_.cfg_valid = 1;
        dut_.cfg_addr = address;
        dut_.cfg_data = value;
        lower();
        edge();
        dut_.cfg_valid = 0;
    }
};

int test(const fs::path& vectors, const fs::path& output) {
    fs::create_directories(output);
    std::ofstream latency(output / "latency.csv"), summary(output / "scenarios.csv");
    verify(latency.good() && summary.good(), "cannot create verification logs");
    latency << "scenario,id,first,last,parse,apply,signal,risk,transmit\n";
    summary << "scenario,cycles,bytes,ingress_stall,egress_stall,fifo_peak,orders,retire_errors,"
               "risk_peak,book_peak,position,parsed,malformed,unsupported,filtered,book_ok,book_missing,"
               "book_duplicate,book_full,book_price_range,book_quantity,book_invalid,risk_pass,"
               "risk_killed,risk_invalid,risk_quantity,risk_price,risk_outstanding,risk_position,risk_rate\n";

    Config normal;
    normal.mode = 2;
    normal.kill = false;
    std::vector<Profile> profiles = {
        {"parser", "parser", {}}, {"book", "book", {}},
        {"dense", "dense", normal}, {"burst", "dense", normal, Profile::Traffic::burst},
        {"stalled", "dense", normal, Profile::Traffic::stalled},
        {"crossed", "cross", normal}, {"wave", "wave", normal},
    };
    const auto add_profile = [&](std::string name, std::string capture, auto change,
                                 Profile::Retire retire = Profile::Retire::cancel, bool bogus = false) {
        auto cfg = normal;
        change(cfg);
        profiles.push_back({std::move(name), std::move(capture), cfg,
                            Profile::Traffic::continuous, retire, bogus});
    };
    const auto unchanged = [](Config&) {};
    add_profile("kill", "risk", [](Config& c) { c.kill = true; });
    add_profile("zero_qty", "risk", [](Config& c) { c.quote_qty = 0; });
    add_profile("qty_limit", "risk", [](Config& c) { c.quote_qty = 2; });
    add_profile("price", "risk", [](Config& c) { c.min_price += 9; });
    add_profile("price_config", "risk", [](Config& c) { c.max_price = c.min_price - 1; });
    add_profile("outstanding", "risk", [](Config& c) { c.max_outstanding = 2; }, Profile::Retire::none);
    add_profile("physical_ledger", "risk", [](Config& c) { c.max_outstanding = 65535; },
                Profile::Retire::none);
    add_profile("reserved_position", "risk", [](Config& c) { c.max_position = 2; },
                Profile::Retire::none);
    add_profile("settled_position", "risk", [](Config& c) { c.max_position = 2; },
                Profile::Retire::fill);
    add_profile("short_fill", "short", [](Config& c) { c.mode = 1; c.max_position = 1; },
                Profile::Retire::fill);
    add_profile("maximum_short", "short", [](Config& c) {
        c.mode = 1;
        c.quote_qty = c.max_qty = c.max_position = UINT32_MAX;
    }, Profile::Retire::fill);
    add_profile("maximum_long", "risk", [](Config& c) {
        c.quote_qty = c.max_qty = c.max_position = UINT32_MAX;
    }, Profile::Retire::fill);
    add_profile("late_completions", "risk", unchanged, Profile::Retire::late, true);
    add_profile("rate_and_time", "rate", [](Config& c) { c.min_spacing = 10; });
    add_profile("fixed_point", "imbalance", [](Config& c) { c.mode = 1; });
    add_profile("bbo_changes", "risk", [](Config& c) { c.mode = 3; });
    add_profile("spread_boundary", "cross", [](Config& c) { c.min_spread = 1; });
    add_profile("spread_filtered", "risk", [](Config& c) { c.min_spread = 16; });
    add_profile("market_making", "risk", [](Config& c) { c.mode = 4; });
    add_profile("random_101", "random_101", [](Config& c) { c.mode = 1; c.min_spacing = 8; });
    add_profile("random_202", "random_202", [](Config& c) { c.mode = 3; });
    add_profile("random_303", "random_303", [](Config& c) { c.mode = 4; c.min_spread = 3; });

    Simulation simulation;
    const auto wave_bytes = load(vectors / "wave.itch");
    {
        Simulation traced(output / "reset.vcd");
        traced.check_reset(wave_bytes);
        traced.run({"reset_recovery", "wave", normal}, wave_bytes, latency);
    }
    for (const auto& profile : profiles) {
        const auto bytes = load(vectors / (profile.capture + ".itch"));
        Summary c;
        if (profile.name == "wave") {
            Simulation traced(output / "pipeline.vcd");
            c = traced.run(profile, bytes, latency);
        } else {
            c = simulation.run(profile, bytes, latency);
        }
        const auto require = [&](bool ok) { verify(ok, profile.name + " directed coverage failed"); };
        if (profile.name == "parser") require(c.parse == std::array<unsigned, 4>{6, 11, 1, 3});
        if (profile.name == "book") require(c.book[1] && c.book[2] && c.book[3] && c.book[4] && c.book[5]);
        if (profile.name == "stalled") require(c.fifo_peak == 4 && c.ingress_stall && c.egress_stall);
        if (profile.name == "kill") require(c.risk[1] == 17 && c.transmitted == 0);
        if (profile.name == "zero_qty" || profile.name == "qty_limit") require(c.risk[3] == 17);
        if (profile.name == "price") require(c.risk[4] == 17);
        if (profile.name == "price_config") require(c.risk[2] == 17);
        if (profile.name == "outstanding") require(c.risk[5] == 15 && c.transmitted == 2);
        if (profile.name == "physical_ledger") require(c.risk[5] == 13 && c.transmitted == 4);
        if (profile.name == "reserved_position") require(c.risk[6] == 15 && c.position == 0);
        if (profile.name == "settled_position") require(c.risk[6] == 15 && c.position == 2);
        if (profile.name == "short_fill") require(c.position == -1);
        if (profile.name == "maximum_short") require(c.transmitted == 1 && c.position == -4294967295LL);
        if (profile.name == "maximum_long") require(c.transmitted == 1 && c.position == 4294967295LL);
        if (profile.name == "late_completions") require(c.retire_errors == 2 && c.transmitted > 2);
        if (profile.name == "rate_and_time") require(c.risk[2] == 1 && c.risk[7] == 2 && c.transmitted == 2);
        if (profile.name == "spread_filtered") require(c.transmitted == 0);
        if (profile.name == "fixed_point") require(c.transmitted == 4);
        if (profile.name == "crossed") require(c.transmitted == 3);
        if (profile.name == "bbo_changes" || profile.name == "market_making" ||
            profile.name.starts_with("random_")) require(c.transmitted > 0);

        summary << profile.name << ',' << c.active_cycles << ',' << c.bytes << ',' << c.ingress_stall
                << ',' << c.egress_stall << ',' << c.fifo_peak << ',' << c.transmitted << ','
                << c.retire_errors << ',' << c.risk_peak << ',' << c.book_peak << ',' << c.position;
        for (const auto value : c.parse) summary << ',' << value;
        for (const auto value : c.book) summary << ',' << value;
        for (const auto value : c.risk) summary << ',' << value;
        summary << '\n';
        std::cout << "PASS " << profile.name << " (" << c.active_cycles << " cycles)\n";
    }
    std::cout << "PASS reset_recovery\n";
    return 0;
}
}

int main(int argc, char** argv) {
    if (argc != 3) {
        std::cerr << "usage: sim VECTOR_DIRECTORY OUTPUT_DIRECTORY\n";
        return 2;
    }
    try {
        return test(argv[1], argv[2]);
    } catch (const std::exception& error) {
        std::cerr << "FAIL " << error.what() << '\n';
        return 1;
    }
}
