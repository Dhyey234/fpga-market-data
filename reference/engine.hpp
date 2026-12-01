#pragma once

#include <array>
#include <cstdint>
#include <deque>
#include <filesystem>
#include <map>
#include <optional>
#include <span>
#include <unordered_map>
#include <vector>

namespace nano {
using Byte = std::uint8_t;
using Bytes = std::vector<Byte>;
using Wire = std::array<Byte, 20>;

enum class Parse { ok, malformed, unsupported, filtered };
enum class Book { ok, missing, duplicate, full, price_range, quantity, invalid };
enum class Risk { pass, killed, invalid, quantity, price, outstanding, position, rate };

struct Settings {
    std::uint16_t locate = 42;
    std::array<Byte, 8> symbol{'N', 'A', 'N', 'O', ' ', ' ', ' ', ' '};
    std::uint32_t base = 1'000'000, levels = 16;
    std::size_t slots = 8, ledger_slots = 4;
    std::uint32_t first_id = 1;
};

struct Config {
    std::uint32_t mode = 0;
    bool kill = true;
    std::uint32_t imbalance_q8 = 64, min_spread = 1, quote_qty = 1;
    std::uint32_t max_qty = 1, max_position = 4;
    std::uint32_t min_price = 1'000'000, max_price = 1'000'015;
    std::uint32_t max_outstanding = 4, min_spacing = 0;
};

struct Event {
    Byte kind = 0;
    bool sell = false;
    std::uint64_t id = 0, replacement = 0, timestamp = 0;
    std::uint32_t qty = 0, price = 0;
};

struct Snapshot {
    std::uint32_t bid = 0, ask = 0, spread = 0;
    std::uint64_t bid_qty = 0, ask_qty = 0;
    std::size_t live = 0;
};

struct Candidate {
    bool sell;
    std::uint32_t price, qty;
    std::uint64_t timestamp;
};

struct Authorized {
    std::uint32_t id;
    Candidate order;
    Wire encode() const;
};

struct Decision {
    Risk status;
    std::optional<Authorized> authorized;
};

class Capture {
public:
    explicit Capture(std::span<const Byte> bytes) : bytes_(bytes) {}
    std::optional<std::span<const Byte>> next();
    std::size_t consumed() const { return offset_; }
private:
    std::span<const Byte> bytes_;
    std::size_t offset_ = 0;
};

class Engine {
public:
    explicit Engine(Settings settings = {}, Config config = {});
    std::pair<Parse, Event> decode(std::span<const Byte> payload) const;
    Book apply(const Event& event);
    Snapshot snapshot() const;
    std::optional<Candidate> signal(const Event& event, const Snapshot& top);
    Decision check(const Candidate& candidate);
    void transmit(const Authorized& order);
    bool retire(std::uint32_t id, bool fill);
    std::int64_t position() const { return position_; }
    std::size_t outstanding() const { return ledger_.size(); }
    Config config;
private:
    struct Order { bool sell; std::uint32_t price, qty; };
    Settings settings_;
    std::unordered_map<std::uint64_t, Order> orders_;
    std::array<std::map<std::uint32_t, std::uint64_t>, 2> levels_;
    Snapshot previous_;
    std::deque<Authorized> ledger_;
    std::optional<std::uint64_t> last_authorized_;
    std::uint32_t next_id_;
    std::int64_t position_ = 0;
    void insert(std::uint64_t id, const Order& order);
    void remove(std::uint64_t id, std::uint32_t qty);
    bool in_range(std::uint32_t price) const;
};

Bytes load(const std::filesystem::path& path);
}
