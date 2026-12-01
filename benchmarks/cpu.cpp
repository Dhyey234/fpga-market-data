#include "engine.hpp"

#include <atomic>
#include <chrono>
#include <fstream>
#include <iostream>
#include <stdexcept>

namespace {
using namespace nano;

struct Replay {
    std::uint64_t frames = 0, orders = 0, checksum = 0;
};

Replay run(const Bytes& data) {
    Config config;
    config.mode = 2;
    config.kill = false;
    Engine engine({}, config);
    Capture capture(data);
    Replay result;
    while (auto record = capture.next()) {
        ++result.frames;
        const auto [classification, event] = engine.decode(*record);
        if (classification != Parse::ok || engine.apply(event) != Book::ok) continue;
        const auto candidate = engine.signal(event, engine.snapshot());
        if (!candidate) continue;
        const auto decision = engine.check(*candidate);
        if (!decision.authorized) continue;
        const auto wire = decision.authorized->encode();
        for (const auto byte : wire)
            result.checksum = result.checksum * 131 + byte;
        ++result.orders;
        engine.transmit(*decision.authorized);
        if (!engine.retire(decision.authorized->id, false))
            throw std::runtime_error("unexpected retirement failure");
    }
    if (capture.consumed() != data.size())
        throw std::runtime_error("incomplete binary input");
    return result;
}
}

int main(int argc, char** argv) {
    if (argc != 3) {
        std::cerr << "usage: cpu_bench CAPTURE OUTPUT_CSV\n";
        return 2;
    }
    try {
        using Clock = std::chrono::steady_clock;
        const auto data = load(argv[1]);
        const auto warm = run(data);
        std::ofstream report(argv[2]);
        if (!report || warm.frames < 2 || warm.orders != warm.frames - 1)
            throw std::runtime_error("benchmark needs a valid dense fixture and writable output");
        constexpr unsigned runs = 15, repeats = 10;
        report << "trial,replays,frames_per_replay,orders_per_replay,elapsed_ns,checksum\n";
        for (unsigned trial = 0; trial < runs; ++trial) {
            std::uint64_t combined = 0;
            const auto start = Clock::now();
            for (unsigned replay = 0; replay < repeats; ++replay) {
                const auto actual = run(data);
                combined += actual.checksum;
                std::atomic_signal_fence(std::memory_order_seq_cst);
            }
            const auto elapsed = std::chrono::duration_cast<std::chrono::nanoseconds>(
                Clock::now() - start).count();
            if (combined != warm.checksum * repeats)
                throw std::runtime_error("replay checksum changed");
            report << trial << ',' << repeats << ',' << warm.frames << ',' << warm.orders << ','
                   << elapsed << ',' << warm.checksum << '\n';
        }
        std::cout << "CPU benchmark: " << runs << " trials, " << repeats << " replays each, "
                  << warm.frames << " frames per replay\n";
    } catch (const std::exception& error) {
        std::cerr << error.what() << '\n';
        return 1;
    }
}
