#include "lattice.h"

#include <algorithm>
#include <climits>
#include <queue>
#include <unordered_set>

#include "kana.h"
#include "mk_core.h"

namespace mk {

namespace {
constexpr int kMaxWordLen = 40;
constexpr int kFuzzyPenalty = 3200;
constexpr int kMaxPerSpan = 48;
bool isDigit(unsigned char c) { return c >= '0' && c <= '9'; }
bool isAlpha(unsigned char c) { return c >= 'a' && c <= 'z'; }
}  // namespace

int Lattice::adjustedCost(const Entry &e, int medical) const {
  int c = e.cost();
  if (e.flag() == kMedical) c += medical == 0 ? 1200 : medical == 1 ? -900 : -2200;
  return std::max(c, 0);
}

std::string Lattice::surfaceOf(const Entry &e, uint32_t ki) const {
  if (e.surf & 0x80000000u) return toU8(keyToKana(d_.key(ki)));
  if (e.surf & 0x40000000u) return toU8(toKatakana(keyToKana(d_.key(ki))));
  return d_.pool(e.surf);
}

std::string Lattice::surfaceOf(const Node &n, const std::string &key, const LatticeOptions &o) const {
  if (n.word) return n.word->surf;
  if (n.entry) return surfaceOf(*n.entry, n.keyIndex);
  if (o.original.size() == key.size()) return toU8(o.original.substr(n.start, n.end - n.start));
  return toU8(keyToKana(std::string_view(key).substr(n.start, n.end - n.start)));
}

void Lattice::prefixes(const std::string &key, size_t start, bool fuzzy, const std::function<void(size_t, uint32_t, int)> &f) const {
  struct Rec {
    const Lattice &L; const std::string &key; size_t start; bool fuzzy; const std::function<void(size_t, uint32_t, int)> &f;
    void go(Range r, size_t depth, int subs) {
      const size_t pos = start + depth;
      if (pos >= key.size() || depth >= kMaxWordLen) return;
      const unsigned char b = key[pos];
      step(L.d_.narrow(r, depth, b), depth + 1, subs);
      if (fuzzy && subs < 2) for (unsigned char a : fuzzyAlternatives(b)) step(L.d_.narrow(r, depth, a), depth + 1, subs + 1);
    }
    void step(Range r, size_t depth, int subs) {
      if (r.empty()) return;
      if (L.d_.exact(r, depth) && (subs == 0 || depth >= static_cast<size_t>(subs * 2 + 2))) f(start + depth, r.lo, subs);
      go(r, depth, subs);
    }
  } rec{*this, key, start, fuzzy, f};
  rec.go(d_.all(), 0, 0);
}

std::vector<Conversion> Lattice::convert(const std::string &key, const LatticeOptions &o, size_t nbest) {
  const int n = static_cast<int>(key.size());
  std::vector<Conversion> result;
  if (n == 0) return result;

  std::vector<Node> nodes;
  nodes.reserve(4096);
  std::vector<std::vector<int>> begins(n + 1), ends(n + 1);
  nodes.push_back({-1, 0, 0, o.leftContext, 0, 0, -1, nullptr, 0, nullptr, 0});  // BOS
  ends[0].push_back(0);

  auto push = [&](Node nd) { begins[nd.start].push_back(static_cast<int>(nodes.size())); nodes.push_back(nd); };

  for (int s = 0; s < n; s++) {
    prefixes(key, s, o.fuzzy, [&](size_t end, uint32_t ki, int subs) {
      int count = 0;
      const bool whole = s == 0 && static_cast<int>(end) == n;
      for (const Entry *e = d_.entriesBegin(ki); e != d_.entriesEnd(ki) && count < kMaxPerSpan; e++) {
        // 記号・単漢字は全体一致のときだけ（別枠で候補に出す）
        if (e->flag() == kKanji || (e->flag() == kSymbol && !(whole && e->cost() < 9500))) continue;
        push({s, static_cast<int>(end), d_.lid(*e), d_.rid(*e), adjustedCost(*e, o.medical) + subs * kFuzzyPenalty, INT_MAX, -1, e, ki, nullptr,
              static_cast<uint8_t>(e->flag() == kMedical ? MK_F_MEDICAL : 0)});
        count++;
      }
    });
    for (const WordMap *m : extra_) {
      const int maxLen = std::min(kMaxWordLen, n - s);
      for (int len = 1; len <= maxLen; len++) {
        auto r = m->equal_range(key.substr(s, len));
        for (auto it = r.first; it != r.second; ++it) {
          if (it->second.wholeOnly) continue;
          push({s, s + len, it->second.lid, it->second.rid, it->second.cost, INT_MAX, -1, nullptr, 0, &it->second, it->second.flag});
        }
      }
    }
    // 数字・英字のかたまり
    const unsigned char b = key[s];
    if (isDigit(b) && (s == 0 || !isDigit(key[s - 1]))) {
      int e = s; while (e < n && (isDigit(key[e]) || (key[e] == '.' && e + 1 < n && isDigit(key[e + 1])))) e++;
      push({s, e, d_.posNumber(), d_.posNumber(), 1500, INT_MAX, -1, nullptr, 0, nullptr, 0});
    } else if (isAlpha(b) && (s == 0 || !isAlpha(key[s - 1]))) {
      int e = s; while (e < n && isAlpha(key[e])) e++;
      push({s, e, d_.posNoun(), d_.posNoun(), 6000, INT_MAX, -1, nullptr, 0, nullptr, 0});
    }
    // 未知語
    const bool symbol = b < 0x80 ? !isDigit(b) && !isAlpha(b) : b > 0xd6;
    const uint16_t pos = symbol ? d_.posSymbol() : d_.posNoun();
    push({s, s + 1, pos, pos, symbol ? 3000 : 11500, INT_MAX, -1, nullptr, 0, nullptr, 0});
  }

  // 前向き。同じ rid / lid をまとめて接続計算を減らす
  struct Left { uint16_t rid; int total, node; };
  std::vector<Left> lefts;
  std::vector<int> ridSlot(d_.ids(), -1), lidCost(d_.ids(), 0), lidPrev(d_.ids(), -1);
  std::vector<uint16_t> usedLid;
  for (int p = 0; p < n; p++) {
    lefts.clear();
    for (int i : ends[p]) {
      const Node &l = nodes[i];
      int &slot = ridSlot[l.rid];
      if (slot < 0) { slot = static_cast<int>(lefts.size()); lefts.push_back({l.rid, l.total, i}); }
      else if (l.total < lefts[slot].total) lefts[slot] = {l.rid, l.total, i};
    }
    for (auto &l : lefts) ridSlot[l.rid] = -1;
    if (lefts.empty()) continue;
    usedLid.clear();
    for (int i : begins[p]) {
      Node &r = nodes[i];
      if (lidPrev[r.lid] < 0) {
        int best = INT_MAX, prev = -1;
        for (auto &l : lefts) { int c = l.total + d_.conn(l.rid, r.lid); if (c < best) { best = c; prev = l.node; } }
        lidCost[r.lid] = best; lidPrev[r.lid] = prev; usedLid.push_back(r.lid);
      }
      r.total = lidCost[r.lid] + r.cost; r.prev = lidPrev[r.lid];
      ends[r.end].push_back(i);
    }
    for (uint16_t l : usedLid) lidPrev[l] = -1;
  }

  // 後ろ向きA*: total が厳密な下界なので、出てくる順がコスト順になる
  struct State { int f, g, node, next; };
  std::vector<State> st;
  auto worse = [&](int a, int b) { return st[a].f > st[b].f; };
  std::priority_queue<int, std::vector<int>, decltype(worse)> q(worse);
  int best = INT_MAX;
  for (int i : ends[n]) best = std::min(best, nodes[i].total + d_.conn(nodes[i].rid, 0));
  const int limit = best > INT_MAX - 20000 ? INT_MAX : best + 9000;
  for (int i : ends[n]) {
    int g = d_.conn(nodes[i].rid, 0), f = nodes[i].total + g;
    if (f <= limit) { st.push_back({f, g, i, -1}); q.push(static_cast<int>(st.size()) - 1); }
  }
  std::unordered_set<std::string> seen;
  for (int pops = 0; !q.empty() && pops < 1500 && result.size() < nbest; pops++) {
    const int si = q.top(); q.pop();
    const State s = st[si];
    const Node &nd = nodes[s.node];
    if (nd.start < 0) {
      Conversion c; c.cost = s.f;
      for (int k = s.next; k >= 0; k = st[k].next) {
        const Node &w = nodes[st[k].node];
        std::string wk = w.entry ? std::string(d_.key(w.keyIndex)) : key.substr(w.start, w.end - w.start);
        c.pieces.push_back({std::move(wk), surfaceOf(w, key, o), w.lid, w.rid, w.flags});
      }
      if (seen.insert(c.surface()).second) result.push_back(std::move(c));
      continue;
    }
    for (int i : ends[nd.start]) {
      const Node &l = nodes[i];
      if (l.total == INT_MAX) continue;
      const int g = s.g + nd.cost + d_.conn(l.rid, nd.lid), f = l.total + g;
      if (f <= limit) { st.push_back({f, g, i, si}); q.push(static_cast<int>(st.size()) - 1); }
    }
    if (st.size() > 400000) break;
  }
  return result;
}

}  // namespace mk
