#include "engine.hpp"

#include <algorithm>
#include <fstream>
#include <iterator>
#include <stdexcept>

namespace nano {
namespace {
std::uint64_t big(std::span<const Byte> bytes) {
    std::uint64_t value = 0;
    for (const auto byte : bytes)
        value = value * 256 + byte;
    return value;
}

void store(std::span<Byte> bytes, std::uint64_t value) {
    for (auto it = bytes.rbegin(); it != bytes.rend(); ++it) {
        *it = static_cast<Byte>(value & 255);
        value >>= 8;
    }
}
}

Bytes load(const std::filesystem::path& path) {
    std::ifstream file(path, std::ios::binary);
    if (!file)
        throw std::runtime_error("Cannot read " + path.string());
    return Bytes(std::istreambuf_iterator<char>(file), {});
}

std::optional<std::span<const Byte>> Capture::next() {
    const auto remaining = bytes_.subspan(offset_);
    if (remaining.size() < 2)
        return {};
    const auto length = static_cast<std::size_t>(big(remaining.first(2)));
    if (remaining.size() - 2 < length)
        return {};
    offset_ += length + 2;
    return remaining.subspan(2, length);
}

Wire Authorized::encode() const {
    Wire wire{};
    wire[0] = 'N';
    wire[1] = static_cast<Byte>(order.sell);
    const auto output = std::span(wire);
    store(output.subspan(2, 4), id);
    store(output.subspan(6, 4), order.price);
    store(output.subspan(10, 4), order.qty);
    store(output.subspan(14, 6), order.timestamp);
    return wire;
}

Engine::Engine(Settings settings, Config configuration)
    : config(configuration), settings_(settings), next_id_(settings.first_id) {
    orders_.reserve(settings.slots);
}

std::pair<Parse, Event> Engine::decode(std::span<const Byte> bytes) const {
    if (bytes.empty())
        return {Parse::malformed, {}};
    std::size_t expected;
    switch (bytes.front()) {
    case 'A': expected = 36; break;
    case 'F': expected = 40; break;
    case 'E': expected = 31; break;
    case 'C': expected = 36; break;
    case 'X': expected = 23; break;
    case 'D': expected = 19; break;
    case 'U': expected = 35; break;
    default: return {Parse::unsupported, {}};
    }
    if (bytes.size() != expected)
        return {Parse::malformed, {}};

    const auto u32 = [&](std::size_t offset) {
        return static_cast<std::uint32_t>(big(bytes.subspan(offset, 4)));
    };
    Event event;
    event.kind = bytes.front();
    event.timestamp = big(bytes.subspan(5, 6));
    event.id = big(bytes.subspan(11, 8));
    bool symbol_ok = true;
    switch (event.kind) {
    case 'A':
    case 'F':
        if ((bytes[19] != 'B' && bytes[19] != 'S') || u32(32) == 0)
            return {Parse::malformed, {}};
        event.kind = 'A';
        event.sell = bytes[19] == 'S';
        event.qty = u32(20);
        event.price = u32(32);
        symbol_ok = std::ranges::equal(bytes.subspan(24, 8), settings_.symbol);
        break;
    case 'U':
        event.replacement = big(bytes.subspan(19, 8));
        event.qty = u32(27);
        event.price = u32(31);
        if (event.replacement == 0 || event.price == 0)
            return {Parse::malformed, {}};
        break;
    case 'C':
        if (bytes[31] != 'N' && bytes[31] != 'Y')
            return {Parse::malformed, {}};
        event.kind = 'E';
        [[fallthrough]];
    case 'E':
    case 'X':
        event.qty = u32(19);
        break;
    default:
        break;
    }

    if (event.id == 0 || event.timestamp >= 86'400'000'000'000ULL ||
        (event.kind != 'D' && event.qty == 0))
        return {Parse::malformed, {}};
    if (!symbol_ok || big(bytes.subspan(1, 2)) != settings_.locate)
        return {Parse::filtered, {}};
    return {Parse::ok, event};
}

bool Engine::in_range(std::uint32_t price) const {
    return price >= settings_.base && price - settings_.base < settings_.levels;
}

void Engine::insert(std::uint64_t id, const Order& order) {
    orders_.emplace(id, order);
    levels_[order.sell][order.price] += order.qty;
}

void Engine::remove(std::uint64_t id, std::uint32_t qty) {
    const auto entry = orders_.find(id);
    auto& order = entry->second;
    auto& side = levels_[order.sell];
    const auto level = side.find(order.price);
    level->second -= qty;
    if (level->second == 0)
        side.erase(level);
    order.qty -= qty;
    if (order.qty == 0)
        orders_.erase(entry);
}

Book Engine::apply(const Event& event) {
    if (event.kind == 'A') {
        if (!event.id) return Book::invalid;
        if (orders_.contains(event.id)) return Book::duplicate;
        if (!in_range(event.price)) return Book::price_range;
        if (!event.qty) return Book::quantity;
        if (orders_.size() == settings_.slots) return Book::full;
        insert(event.id, {event.sell, event.price, event.qty});
        return Book::ok;
    }

    if (event.kind != 'D' && event.kind != 'U' && event.kind != 'X' && event.kind != 'E')
        return Book::invalid;
    const auto found = orders_.find(event.id);
    if (found == orders_.end()) return Book::missing;
    const auto old = found->second;
    switch (event.kind) {
    case 'D':
        remove(event.id, old.qty);
        break;
    case 'U':
        if (!event.replacement) return Book::invalid;
        if (orders_.contains(event.replacement)) return Book::duplicate;
        if (!in_range(event.price)) return Book::price_range;
        if (!event.qty) return Book::quantity;
        remove(event.id, old.qty);
        insert(event.replacement, {old.sell, event.price, event.qty});
        break;
    default:
        if (!event.qty || event.qty > old.qty) return Book::quantity;
        remove(event.id, event.qty);
        break;
    }
    return Book::ok;
}

Snapshot Engine::snapshot() const {
    Snapshot result;
    if (!levels_[0].empty()) {
        result.bid = levels_[0].rbegin()->first;
        result.bid_qty = levels_[0].rbegin()->second;
    }
    if (!levels_[1].empty()) {
        result.ask = levels_[1].begin()->first;
        result.ask_qty = levels_[1].begin()->second;
    }
    if (result.bid && result.ask > result.bid)
        result.spread = result.ask - result.bid;
    result.live = orders_.size();
    return result;
}

std::optional<Candidate> Engine::signal(const Event& event, const Snapshot& top) {
    const auto old = previous_;
    previous_ = top;
    if (!top.spread)
        return {};
    bool sell = false;
    switch (config.mode) {
    case 1: {
        sell = top.ask_qty > top.bid_qty;
        const auto diff = std::max(top.bid_qty, top.ask_qty) - std::min(top.bid_qty, top.ask_qty);
        if (config.imbalance_q8 > 256 || !diff ||
            diff * 256 < (top.bid_qty + top.ask_qty) * config.imbalance_q8)
            return {};
        break;
    }
    case 2:
        if (top.spread < config.min_spread) return {};
        break;
    case 3:
        if (old.bid == top.bid && old.ask == top.ask) return {};
        sell = old.bid == top.bid;
        break;
    case 4:
        if (top.spread < config.min_spread) return {};
        sell = top.bid_qty > top.ask_qty;
        break;
    default:
        return {};
    }
    return Candidate{sell, sell ? top.ask : top.bid, config.quote_qty, event.timestamp};
}

Decision Engine::check(const Candidate& order) {
    if (config.kill) return {Risk::killed, {}};
    if (!next_id_ || config.min_price > config.max_price ||
        (last_authorized_ && order.timestamp < *last_authorized_))
        return {Risk::invalid, {}};
    if (!order.qty || order.qty > config.max_qty) return {Risk::quantity, {}};
    if (order.price < config.min_price || order.price > config.max_price)
        return {Risk::price, {}};
    if (ledger_.size() >= std::min<std::size_t>(config.max_outstanding, settings_.ledger_slots))
        return {Risk::outstanding, {}};

    auto low = position_;
    auto high = position_;
    if (order.sell) low -= order.qty;
    else high += order.qty;
    for (const auto& outstanding : ledger_) {
        if (outstanding.order.sell) low -= outstanding.order.qty;
        else high += outstanding.order.qty;
    }
    if (high > config.max_position || low < -std::int64_t(config.max_position))
        return {Risk::position, {}};
    if (last_authorized_ && order.timestamp - *last_authorized_ < config.min_spacing)
        return {Risk::rate, {}};

    last_authorized_ = order.timestamp;
    return {Risk::pass, Authorized{next_id_++, order}};
}

void Engine::transmit(const Authorized& order) {
    ledger_.push_back(order);
}

bool Engine::retire(std::uint32_t id, bool fill) {
    if (ledger_.empty() || ledger_.front().id != id)
        return false;
    const auto entry = ledger_.front();
    if (fill)
        position_ += entry.order.sell ? -std::int64_t(entry.order.qty) : entry.order.qty;
    ledger_.pop_front();
    return true;
}
}
