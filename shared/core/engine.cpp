#include "engine.h"

#include <algorithm>
#include <climits>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <ctime>
#include <fstream>
#include <sstream>

#include "kana.h"
#include "units.h"

namespace mk {

namespace {
constexpr size_t kMaxComposition = 80;
constexpr size_t kMaxHistory = 8000, kMaxNext = 4000;

std::string lowerAscii(std::string s) { for (char &c : s) if (c >= 'A' && c <= 'Z') c += 32; return s; }
int64_t nowSec() { return static_cast<int64_t>(std::time(nullptr)); }

std::vector<std::string> splitTabs(const std::string &l) {
  std::vector<std::string> v; std::string cur;
  for (char c : l) { if (c == '\t') { v.push_back(cur); cur.clear(); } else if (c != '\r') cur += c; }
  v.push_back(cur);
  return v;
}
// 回数と新しさを合わせた学習スコア
double historyScore(const Word &w, int64_t now) {
  double days = std::max<double>(0, static_cast<double>(now - w.time)) / 86400.0;
  return std::log2(1.0 + w.count) + 3.0 / (1.0 + days / 3.0);
}
}  // namespace

Engine::Engine(std::unique_ptr<Dictionary> d, std::string userDir) : dict_(std::move(d)) {
  if (!userDir.empty()) historyPath_ = userDir + "/history.tsv";
  lattice_ = std::make_unique<Lattice>(*dict_, std::vector<const WordMap *>{&history_, &words_[0], &words_[1], &words_[2], &words_[3]});
  loadHistory();
}

void Engine::setOption(int o, int v) {
  switch (o) {
    case MK_OPT_MEDICAL: optMedical_ = v; break;
    case MK_OPT_FUZZY: optFuzzy_ = v; break;
    case MK_OPT_LEARN: optLearn_ = v; break;
    case MK_OPT_PREDICT: optPredict_ = v; break;
    default: return;
  }
  dirty_ = true;
}

int Engine::loadWords(int slot, const char *path) {
  if (slot < 0 || slot > 3) return -1;
  words_[slot].clear(); dirty_ = true;
  std::ifstream f(path, std::ios::binary);
  if (!f) return -1;
  std::string l; int n = 0;
  while (std::getline(f, l)) {
    if (l.empty() || l[0] == '#') continue;
    if (n == 0 && l.rfind("\xEF\xBB\xBF", 0) == 0) l = l.substr(3);
    auto c = splitTabs(l);
    if (c.size() < 2 || c[1].empty()) continue;
    std::string key = toKey(toU32(c[0]));
    if (key.empty() || key.size() > 40) continue;
    const std::string pos = c.size() > 2 ? c[2] : "";
    uint16_t id = dict_->posNoun();
    if (pos.find("人名") != std::string::npos || pos == "姓" || pos == "名") id = dict_->posPerson();
    Word w;
    w.surf = c[1]; w.lid = w.rid = id;
    if (slot == 0) { w.cost = key.size() <= 1 ? 6500 : key.size() == 2 ? 4500 : 3000; w.flag = MK_F_USER; }
    else { w.cost = key.size() <= 2 ? 7500 : key.size() == 3 ? 6500 : 5500; w.flag = MK_F_MEDICAL; }
    w.wholeOnly = key.size() <= 1 || pos == "短縮よみ" || pos == "サジェストのみ";
    words_[slot].emplace(std::move(key), std::move(w));
    n++;
  }
  return n;
}

// ---- 未確定文字列の編集 ----------------------------------------------

std::u32string Engine::text() const { std::u32string s; for (auto &u : units_) s += u.ch; return s; }

void Engine::input(std::string_view s) {
  for (char32_t c : toU32(s)) if (units_.size() < kMaxComposition) inputChar(c);
  range_ = -1; dirty_ = true; undoText_.clear();
}

void Engine::inputChar(char32_t c) {
  if (mode_ == MK_ROMAJI && !isLower(c) && c != '\'' && units_.size() > 1 && units_.back().ch == 'n' && isKana(units_[units_.size() - 2].ch)) units_.back().ch = U'ん';   // 「らーめn。」にしない
  if (mode_ == MK_ROMAJI && c < 0x80) {
    if (c == '-') { units_.push_back({units_.empty() || !isDigit(units_.back().ch) ? U'ー' : U'-', "-"}); return; }
    if (isLower(c) || c == '\'') {
      size_t p = units_.size();
      while (p > 0 && isLower(units_[p - 1].ch) && units_.size() - p < 4) p--;
      for (size_t i = p; i <= units_.size(); i++) {  // 長い並びから試す
        std::string pending;
        for (size_t k = i; k < units_.size(); k++) pending += static_cast<char>(units_[k].ch);
        RomajiResult r;
        if (!romajiStep(pending, static_cast<char>(c), r)) continue;
        std::string raw = pending + static_cast<char>(c);
        raw.resize(raw.size() - r.rest.size());
        units_.resize(i);
        for (size_t k = 0; k < r.kana.size(); k++) units_.push_back({r.kana[k], k == 0 ? raw : ""});
        for (char x : r.rest) units_.push_back({static_cast<char32_t>(x), std::string(1, x)});
        return;
      }
    }
  }
  units_.push_back({c, c < 0x80 ? std::string(1, static_cast<char>(c)) : "?"});
}

/// 語を作る文字か（それ以外は記号とみなす）
static bool isWordChar(char32_t c) { return isDigit(c) || isAsciiAlpha(c) || isKana(c) || c == U'ー' || c == U'々' || (c >= 0x3400 && c <= 0x9fff) || (c >= 0xf900 && c <= 0xfaff); }
static bool symbolsOnly(const std::u32string &t) { return !t.empty() && std::none_of(t.begin(), t.end(), isWordChar); }
/// 数と記号だけ（12.5、120/80、3+4= など）
static bool isNumeric(const std::u32string &t) {
  return std::any_of(t.begin(), t.end(), [](char32_t c) { return isDigit(c); }) && std::none_of(t.begin(), t.end(), [](char32_t c) { return isWordChar(c) && !isDigit(c); });
}

/// 記号も数字も入力中のまま候補を出す。ただし記号に語が、英単語に記号が続くときは、語の候補が消えないようそこで区切る
bool Engine::continues(std::string_view s) const {
  const std::u32string t = text(), n = toU32(s);
  if (t.empty() || n.empty()) return true;
  if (units_.size() + n.size() > kMaxComposition) return false;
  const bool word = std::any_of(n.begin(), n.end(), isWordChar);
  if (symbolsOnly(t)) return !word || (isDigit(n[0]) && std::u32string_view(U"(-+.±−$€£¥#").find(t.back()) != std::u32string_view::npos);   // (1+2)、-5、.5
  const bool kana = std::any_of(n.begin(), n.end(), isKana);
  if (isNumeric(t)) return mode_ == MK_ENGLISH ? !isAsciiAlpha(n[0]) || isDigit(t.back()) : !kana || !toKey(t).empty();   // 「12mg」「3回」は続け、「12, a」は区切る
  if (mode_ != MK_ENGLISH) return !toKey(t).empty() && !toKey(n).empty();   // 辞書で引けない字（3回、① など）が混ざると変換できなくなるので分ける
  const bool joint = n[0] == U'-' || n[0] == U'\'' || n[0] == U'’';   // covid-19、x-ray、don't
  return word || (joint && isWordChar(t.back()));
}

void Engine::replaceLast(std::string_view s) {
  if (!units_.empty()) units_.pop_back();
  input(s);
}

bool Engine::modifyLast() {
  if (units_.empty()) return false;
  char32_t v = nextVariant(units_.back().ch);
  if (v == units_.back().ch) return false;
  units_.back() = {v, "?"};
  range_ = -1; dirty_ = true;
  return true;
}

bool Engine::backspace() {
  if (units_.empty()) return false;
  if (range_ >= 0) { range_ = -1; dirty_ = true; }
  const bool tail = units_.back().raw.empty();
  units_.pop_back();
  if (tail && !units_.empty()) units_.back().raw = "?";  // 拗音の片方だけ消えたら元の打鍵は使えない
  dirty_ = true;
  if (units_.empty()) { ctxSurf_.clear(); ctxRid_ = 0; }
  return true;
}

void Engine::moveRange(int delta) {
  if (units_.empty()) return;
  const int n = static_cast<int>(units_.size());
  int r = (range_ < 0 ? n : range_) + delta;
  range_ = std::clamp(r, 1, n);
  if (range_ == n) range_ = -1;
  dirty_ = true;
}

void Engine::clear() { units_.clear(); range_ = -1; dirty_ = true; }

/// 入力欄への反映が遅れて、確定したばかりの文字がまだ入っていないことがある。そのときは手元の記録を使う
void Engine::setBefore(std::string_view s) {
  if (s.size() < before_.size() || s.substr(s.size() - before_.size()) != before_) return;
  before_ = s; dirty_ = true;
}

/// 確定した文字を記録し、数値で終わるなら続く単位を決める
void Engine::committed(const std::string &surf) {
  size_t p = surf.size();
  while (p > 0 && (isDigit(static_cast<unsigned char>(surf[p - 1])) || surf[p - 1] == '.' || surf[p - 1] == '/' || surf[p - 1] == ',')) p--;
  ctxNumber_ = p < surf.size() && isDigit(static_cast<unsigned char>(surf.back())) && !(p > 0 && isAsciiAlpha(static_cast<unsigned char>(surf[p - 1])));   // SpO2 や B12 は数値ではない
  nextUnits_.clear();
  if (ctxNumber_) nextUnits_ = unitsFor(before_ + surf.substr(0, p), surf.substr(p)).units;
  before_ += surf;
  if (before_.size() > 240) { size_t k = before_.size() - 160; while (k < before_.size() && (before_[k] & 0xc0) == 0x80) k++; before_.erase(0, k); }
}

void Engine::resetContext() { ctxSurf_.clear(); ctxRid_ = 0; ctxNumber_ = false; before_.clear(); nextUnits_.clear(); undoText_.clear(); undoUnits_.clear(); dirty_ = true; }

std::u32string Engine::convertible(size_t *len) const {
  std::u32string t = text();
  if (range_ >= 0) { t.resize(range_); *len = t.size(); return t; }
  *len = t.size();
  if (mode_ == MK_ROMAJI) {
    size_t p = t.size();
    while (p > 0 && isLower(t[p - 1])) p--;
    if (p < t.size() && p > 0 && isKana(t[p - 1])) {
      if (t.size() - p == 1 && t[p] == 'n') t[p] = U'ん';
      else { t.resize(p); *len = p; }
    }
  }
  return t;
}

std::string Engine::rawRomaji() const {
  std::string r;
  for (auto &u : units_) { if (u.raw == "?") return {}; r += u.raw; }
  return r;
}

// ---- 候補 --------------------------------------------------------------

bool Engine::addCandidate(Candidate c) {
  if (c.surf.empty()) return false;
  std::string id = c.surf + '\t' + std::to_string(c.consumed);
  if (!seen_.insert(std::move(id)).second) return false;
  cands_.push_back(std::move(c));
  return true;
}

void Engine::addHistoryExact(const std::string &key, int consumed) {
  const int64_t now = nowSec();
  std::vector<const WordMap::value_type *> v;
  auto r = history_.equal_range(key);
  for (auto it = r.first; it != r.second; ++it) v.push_back(&*it);
  std::sort(v.begin(), v.end(), [&](auto a, auto b) { return historyScore(a->second, now) > historyScore(b->second, now); });
  for (size_t i = 0; i < v.size() && i < 4; i++) {
    const Word &w = v[i]->second;
    addCandidate({w.surf, consumed, static_cast<uint8_t>(MK_F_HISTORY | w.flag), "", {{key, w.surf, w.lid, w.rid, w.flag}}, true});
  }
  for (auto &m : words_) {
    auto q = m.equal_range(key);
    int n = 0;
    for (auto it = q.first; it != q.second && n < 20; ++it, ++n) {
      const Word &w = it->second;
      if (w.flag & MK_F_USER) addCandidate({w.surf, consumed, w.flag, "", {{key, w.surf, w.lid, w.rid, w.flag}}});
    }
  }
}

void Engine::addHistoryPredictions(const std::string &key, int consumed, size_t limit) {
  const int64_t now = nowSec();
  std::vector<const WordMap::value_type *> v;
  auto scan = [&](const WordMap &m) {
    for (auto it = m.upper_bound(key); it != m.end() && it->first.compare(0, key.size(), key) == 0; ++it) v.push_back(&*it);
  };
  scan(history_);
  if (key.size() >= 2) scan(words_[0]);
  auto score = [&](const WordMap::value_type *p) {
    double s = p->second.flag & MK_F_USER ? 2.5 : historyScore(p->second, now);
    return s - 0.05 * static_cast<double>(p->first.size() - key.size()) - (p->second.wholeOnly ? 0.4 : 0);
  };
  const size_t n = std::min(limit, v.size());
  std::partial_sort(v.begin(), v.begin() + n, v.end(), [&](auto a, auto b) { return score(a) > score(b); });
  for (size_t i = 0; i < n; i++) {
    const Word &w = v[i]->second;
    const bool user = w.flag & MK_F_USER;
    addCandidate({w.surf, consumed, static_cast<uint8_t>((user ? 0 : MK_F_HISTORY) | MK_F_PREDICTION | w.flag), "", {{v[i]->first, w.surf, w.lid, w.rid, w.flag}}, !user});
  }
}

void Engine::addDictionaryPredictions(const std::string &key, int consumed) {
  Range r = dict_->all();
  for (size_t i = 0; i < key.size() && !r.empty(); i++) r = dict_->narrow(r, i, key[i]);
  struct Hit { int score; const Entry *e; uint32_t ki; };
  std::vector<Hit> med, gen;
  const size_t kMed = optMedical_ == 0 ? 3 : 8, kGen = 5;
  auto offer = [](std::vector<Hit> &v, size_t cap, Hit h) {
    if (v.size() == cap && v.back().score <= h.score) return;
    v.insert(std::upper_bound(v.begin(), v.end(), h, [](const Hit &a, const Hit &b) { return a.score < b.score; }), h);
    if (v.size() > cap) v.pop_back();
  };
  if (!r.empty() && dict_->exact(r, key.size())) r.lo++;
  const uint32_t end = std::min(r.hi, r.lo + 60000);
  for (uint32_t k = r.lo; k < end; k++) {
    const int extra = 130 * static_cast<int>(dict_->key(k).size() - key.size());
    int seen = 0;
    for (const Entry *e = dict_->entriesBegin(k); e != dict_->entriesEnd(k) && seen < 4; e++, seen++) {
      if (e->flag() == kMedical) offer(med, kMed, {e->cost() + extra, e, k});
      else if (e->flag() == kNormal && dict_->posClass(dict_->lid(*e)) == 0) offer(gen, kGen, {e->cost() + extra, e, k});
    }
  }
  auto emit = [&](const Hit &h) {
    std::string s = lattice_->surfaceOf(*h.e, h.ki);
    uint8_t f = h.e->flag() == kMedical ? MK_F_MEDICAL : 0;
    addCandidate({s, consumed, static_cast<uint8_t>(f | MK_F_PREDICTION), "", {{std::string(dict_->key(h.ki)), s, dict_->lid(*h.e), dict_->rid(*h.e), f}}});
  };
  // 追加辞書の予測
  if (key.size() >= 3) for (int s = 1; s < 4; s++) {
    int n = 0;
    for (auto it = words_[s].upper_bound(key); it != words_[s].end() && n < 3 && it->first.compare(0, key.size(), key) == 0; ++it, ++n)
      addCandidate({it->second.surf, consumed, MK_F_MEDICAL | MK_F_PREDICTION, "", {{it->first, it->second.surf, it->second.lid, it->second.rid, MK_F_MEDICAL}}});
  }
  size_t a = 0, b = 0;
  while (a < med.size() || b < gen.size()) {
    if (a < med.size()) emit(med[a++]);
    if (a < med.size() && optMedical_ == 2) emit(med[a++]);
    if (b < gen.size()) emit(gen[b++]);
  }
}

void Engine::addExactEntries(const std::string &key, int consumed, int limit, uint8_t flags, bool symbols) {
  Range r = dict_->all();
  for (size_t i = 0; i < key.size() && !r.empty(); i++) r = dict_->narrow(r, i, key[i]);
  if (!dict_->exact(r, key.size())) return;
  std::vector<std::pair<int, const Entry *>> v;
  for (const Entry *e = dict_->entriesBegin(r.lo); e != dict_->entriesEnd(r.lo); e++)
    if (symbols || e->flag() < kSymbol) v.push_back({lattice_->adjustedCost(*e, optMedical_), e});
  std::stable_sort(v.begin(), v.end(), [](auto &a, auto &b) { return a.first < b.first; });
  int n = 0;
  for (auto &[c, e] : v) {
    if (n >= limit) break;
    if (dict_->posClass(dict_->lid(*e)) == 1 && e->flag() == kNormal && (flags & MK_F_PARTIAL)) continue;
    std::string s = lattice_->surfaceOf(*e, r.lo);
    uint8_t f = e->flag() == kMedical ? MK_F_MEDICAL : 0;
    if (addCandidate({s, consumed, static_cast<uint8_t>(f | flags), "", {{key, s, dict_->lid(*e), dict_->rid(*e), f}}})) n++;
  }
}

void Engine::addAbbreviations(const std::string &key, int consumed, int limit) {
  if (key.size() < 2 || !std::any_of(key.begin(), key.end(), [](char c) { return isLower(static_cast<unsigned char>(c)); })) return;
  Range r = dict_->all();
  for (size_t i = 0; i < key.size() && !r.empty(); i++) r = dict_->narrow(r, i, key[i]);
  if (!dict_->exact(r, key.size())) return;
  std::string up = key; for (char &c : up) if (c >= 'a' && c <= 'z') c -= 32;
  int n = 0;
  for (const Entry *e = dict_->entriesBegin(r.lo); e != dict_->entriesEnd(r.lo) && n < limit; e++) {
    if (e->flag() != kMedical) continue;
    std::string s = lattice_->surfaceOf(*e, r.lo);
    if (addCandidate({s, consumed, MK_F_MEDICAL, up, {{key, s, dict_->lid(*e), dict_->rid(*e), MK_F_MEDICAL}}})) n++;
  }
}

static std::string withCommas(const std::string &digits) {
  std::string o; int n = 0;
  for (size_t i = digits.size(); i-- > 0;) { o += digits[i]; if (++n % 3 == 0 && i) o += ','; }
  std::reverse(o.begin(), o.end());
  return o;
}

static std::string kanjiNumber(const std::string &d) {
  static const char *dig[] = {"", "一", "二", "三", "四", "五", "六", "七", "八", "九"};
  static const char *unit[] = {"", "十", "百", "千"}, *big[] = {"", "万", "億", "兆"};
  if (d.size() > 16) return {};
  if (d.find_first_not_of('0') == std::string::npos) return "〇";
  std::string o; const int n = static_cast<int>(d.size()); bool any = false;
  for (int i = 0; i < n; i++) {
    int p = n - 1 - i, v = d[i] - '0';
    if (v) { any = true; if (!(v == 1 && p % 4 > 0)) o += dig[v]; o += unit[p % 4]; }
    if (p % 4 == 0) { if (any) o += big[p / 4]; any = false; }
  }
  return o;
}

// 四則演算（かっこ対応）。計算できなければ false
static bool evaluate(const std::string &s, double *out) {
  struct P {
    const char *p; bool ok = true; int ops = 0;
    double num() {
      if (*p == '(') { p++; double v = sum(); if (*p == ')') p++; else ok = false; return v; }
      if (*p == '-') { p++; return -num(); }
      if (!isDigit(static_cast<unsigned char>(*p)) && *p != '.') { ok = false; return 0; }
      double v = 0, f = 0.1; while (isDigit(static_cast<unsigned char>(*p))) v = v * 10 + (*p++ - '0');
      if (*p == '.') { p++; while (isDigit(static_cast<unsigned char>(*p))) { v += (*p++ - '0') * f; f /= 10; } }
      return v;
    }
    double prod() { double v = num(); while (ok && (*p == '*' || *p == '/')) { char o = *p++; ops++; double r = num(); if (o == '*') v *= r; else { if (r == 0) { ok = false; return 0; } v /= r; } } return v; }
    double sum() { double v = prod(); while (ok && (*p == '+' || *p == '-')) { char o = *p++; ops++; double r = prod(); v = o == '+' ? v + r : v - r; } return v; }
  } p{s.c_str()};
  double v = p.sum();
  if (!p.ok || *p.p || p.ops == 0) return false;
  *out = v; return true;
}

namespace {
/// 数の読み（にじゅうさん、さんじゅうななてんご）を先頭から読む
struct NumberReader {
  std::string_view s; size_t p = 0; int words = 0; bool tail = false;  // tail: 「いっ」「じゅっ」など、後ろに語が続く形で終わった
  bool eat(std::string_view w) { if (s.substr(p, w.size()) != w) return false; p += w.size(); return true; }
  int digit() {
    static const std::pair<const char *, int> d[] = {{"きゅう", 9}, {"いち", 1}, {"さん", 3}, {"よん", 4}, {"ろく", 6}, {"なな", 7}, {"しち", 7}, {"はち", 8}, {"ぜろ", 0}, {"に", 2}, {"ご", 5}, {"いっ", -1}, {"ろっ", -6}, {"はっ", -8}, {"し", 4}, {"よ", 4}, {"く", 9}};
    for (auto &[w, v] : d) if (eat(w)) { words++; tail = v < 0; return std::abs(v); }
    return -1;
  }
  int place(int below) {
    static const std::pair<const char *, int> d[] = {{"せん", 1000}, {"ぜん", 1000}, {"ひゃく", 100}, {"びゃく", 100}, {"ぴゃく", 100}, {"じゅう", 10}, {"じゅっ", -10}, {"じっ", -10}, {"ひゃっ", -100}};
    for (auto &[w, v] : d) if (std::abs(v) < below && eat(w)) { words++; tail = v < 0; return std::abs(v); }
    return 0;
  }
  long long section() {  // 1万未満
    long long v = 0; int below = 10000; bool any = false;
    while (true) {
      const size_t at = p; const int w = words; const bool tl = tail;
      const int d = digit();
      const int pl = d == 0 ? 0 : place(below);
      if (pl) { v += (d < 0 ? 1 : d) * pl; below = pl; any = true; continue; }
      if (d < 0) { p = at; words = w; tail = tl; break; }
      if (d == 0 && any) return -1;
      v += d; any = true; break;
    }
    return any ? v : -1;
  }
  /// 読めた数を算用数字で返す。読めなければ空
  std::string read() {
    long long total = 0, sec = section(); if (sec < 0) return "";
    if (sec > 0 && eat("おく")) { words++; tail = false; total = sec * 100000000LL; sec = section(); if (sec < 0) return std::to_string(total); }
    if (sec > 0 && eat("まん")) { words++; tail = false; total += sec * 10000; sec = section(); if (sec < 0) return std::to_string(total); }
    std::string r = std::to_string(total + sec);
    const size_t at = p; const int w = words;
    if (!tail && eat("てん")) {
      std::string f; while (f.size() < 4) { const int d = digit(); if (d < 0) break; f += char('0' + d); }
      if (f.empty() || tail) { p = at; words = w; tail = false; } else r += "." + f;
    }
    return r;
  }
};
}  // namespace

/// 数の読みなら「23」「二十三」、単位が続くなら「38度」「三十八度」を候補にする。
/// stage 0: 数以外に読みようのない長い数（変換結果より前） 1: 変換結果のすぐ後 2: 助詞などと紛れる短い数（同音語の後）
int Engine::addNumbers(const std::u32string &t, int consumed, int stage) {
  static const std::unordered_map<std::string, const char *> units = {
    {"ど", "度"}, {"さい", "歳"}, {"さいじ", "歳児"}, {"だい", "代"}, {"ねん", "年"}, {"ねんかん", "年間"}, {"ねんまえ", "年前"}, {"がつ", "月"}, {"かげつ", "か月"}, {"かげつまえ", "か月前"}, {"にち", "日"}, {"にちかん", "日間"}, {"にちまえ", "日前"}, {"にちめ", "日目"},
    {"しゅう", "週"}, {"しゅうかん", "週間"}, {"しゅうかんまえ", "週間前"}, {"しゅうめ", "週目"}, {"じ", "時"}, {"じかん", "時間"}, {"じかんごと", "時間ごと"}, {"ふん", "分"}, {"ぷん", "分"}, {"ふんかん", "分間"}, {"ぷんかん", "分間"}, {"びょう", "秒"}, {"びょうかん", "秒間"},
    {"かい", "回"}, {"かいめ", "回目"}, {"まい", "枚"}, {"にん", "人"}, {"めい", "名"}, {"じょう", "錠"}, {"ほん", "本"}, {"ぼん", "本"}, {"ぽん", "本"}, {"ばん", "番"}, {"ごう", "号"}, {"れい", "例"}, {"けん", "件"}, {"こ", "個"}, {"かしょ", "か所"}, {"たんい", "単位"}, {"ばい", "倍"}, {"わり", "割"}, {"てん", "点"}, {"えん", "円"}, {"ごうしつ", "号室"},
    {"ぱーせんと", "%"}, {"みりぐらむ", "mg"}, {"まいくろぐらむ", "μg"}, {"ぐらむ", "g"}, {"きろぐらむ", "kg"}, {"みりりっとる", "mL"}, {"りっとる", "L"}, {"せんち", "cm"}, {"せんちめーとる", "cm"}, {"みりめーとる", "mm"}, {"めーとる", "m"}};
  const std::string u = toU8(t);
  static const char *skip[] = {"し", "よ", "く", "せん"};  // 1語だけでは数とみなさない
  for (const char *k : skip) if (u == k) return 0;
  NumberReader r{u}; const std::string n = r.read(); if (n.empty()) return 0;
  const char *unit = "";
  if (r.p < u.size()) { auto it = units.find(u.substr(r.p)); if (it == units.end()) return 0; unit = it->second; }
  else if (r.tail) return 0;
  if (stage != (r.words >= 3 ? 0 : t.size() == 1 ? 2 : 1)) return 0;
  addCandidate({n + unit, consumed, 0, "", {}});
  if (n.find('.') == std::string::npos && n != "0" && static_cast<unsigned char>(unit[0]) >= 0x80 && std::string_view(unit) != "μg") addCandidate({kanjiNumber(n) + unit, consumed, 0, "", {}});
  else if (!*unit && n.find('.') == std::string::npos && n != "0") addCandidate({kanjiNumber(n), consumed, 0, "", {}});
  return 1;
}

/// 記号の候補: 対になるかっこ、辞書にある似た記号
void Engine::addSymbols(const std::u32string &t, int consumed) {
  static const std::unordered_map<std::string, const char *> pairs = {{"(", "()"}, {"[", "[]"}, {"{", "{}"}, {"<", "<>"}, {"\"", "\"\""}, {"'", "''"}, {"（", "（）"}, {"「", "「」"}, {"『", "『』"}, {"［", "［］"}, {"｛", "｛｝"}, {"＜", "＜＞"}};
  const std::string u = toU8(t);
  addCandidate({u, consumed, 0, "", {}});   // 打ったままを先頭に
  if (auto p = pairs.find(u); p != pairs.end()) addCandidate({p->second, consumed, 0, "", {}});
  if (const std::string key = toKey(t); !key.empty()) { addHistoryExact(key, consumed); addExactEntries(key, consumed, 40, 0, true); }
  addKanaForms(t, consumed);
}

void Engine::addSpecials(const std::u32string &t, int consumed) {
  auto add = [&](const std::string &s, const char *note = "") { addCandidate({s, consumed, 0, note, {}}); };
  const std::string u = toU8(t);
  // 日付・時刻
  static const std::unordered_map<std::string, int> days = {{"おととい", -2}, {"きのう", -1}, {"さくじつ", -1}, {"きょう", 0}, {"ほんじつ", 0}, {"あした", 1}, {"あす", 1}, {"みょうにち", 1}, {"あさって", 2}};
  char b[96];
  std::time_t now = std::time(nullptr);
  auto d = days.find(u);
  if (d != days.end()) {
    std::tm m = *std::localtime(&now); m.tm_mday += d->second; m.tm_hour = 12; m.tm_isdst = -1; std::mktime(&m);
    static const char *w[] = {"日", "月", "火", "水", "木", "金", "土"};
    std::snprintf(b, sizeof b, "%d年%d月%d日", m.tm_year + 1900, m.tm_mon + 1, m.tm_mday); add(b);
    std::snprintf(b, sizeof b, "%d/%02d/%02d", m.tm_year + 1900, m.tm_mon + 1, m.tm_mday); add(b);
    std::snprintf(b, sizeof b, "%d月%d日(%s)", m.tm_mon + 1, m.tm_mday, w[m.tm_wday]); add(b);
    if (m.tm_year + 1900 >= 2019) { std::snprintf(b, sizeof b, "令和%d年%d月%d日", m.tm_year + 1900 - 2018, m.tm_mon + 1, m.tm_mday); add(b); }
  } else if (u == "いま" || u == "じこく" || u == "げんざい") {
    std::tm m = *std::localtime(&now);
    std::snprintf(b, sizeof b, "%d:%02d", m.tm_hour, m.tm_min); add(b);
    std::snprintf(b, sizeof b, "%d時%d分", m.tm_hour, m.tm_min); add(b);
    std::snprintf(b, sizeof b, "%d/%02d/%02d %d:%02d", m.tm_year + 1900, m.tm_mon + 1, m.tm_mday, m.tm_hour, m.tm_min); add(b);
  } else if (u == "ことし" || u == "らいねん" || u == "きょねん" || u == "さくねん") {
    std::tm m = *std::localtime(&now); int y = m.tm_year + 1900 + (u == "ことし" ? 0 : u == "らいねん" ? 1 : -1);
    std::snprintf(b, sizeof b, "%d年", y); add(b);
    std::snprintf(b, sizeof b, "令和%d年", y - 2018); add(b);
  }
  if (t.empty() || !(isDigit(t[0]) || t[0] == '(' || t[0] == '-')) return;
  std::string a;
  for (char32_t c : t) {
    if (c == U'×') a += '*'; else if (c == U'÷') a += '/'; else if (c == U'ー') a += '-';
    else if (c < 0x80) a += static_cast<char>(c); else return;
  }
  const ItemUnits known = unitsFor(before_, a);   // 直前が「体重」なら kg
  for (auto &x : known.units) add(a + x);
  const bool digits = a.find_first_not_of("0123456789") == std::string::npos;
  if (digits) {
    if (a.size() > 3) add(withCommas(a));
    add(toU8(toFullWidth(toU32(a))), "全角");
    if (a[0] != '0') add(kanjiNumber(a));
    const int v = a.size() <= 2 ? std::atoi(a.c_str()) : 0;
    if (v >= 1 && v <= 20) add(toU8(std::u32string(1, char32_t(0x2460 + v - 1))));
    if (v >= 1 && v <= 12) add(toU8(std::u32string(1, char32_t(0x2160 + v - 1))));
    if (a.size() == 4 && std::atoi(a.substr(0, 2).c_str()) < 24 && std::atoi(a.substr(2).c_str()) < 60) add(std::to_string(std::atoi(a.substr(0, 2).c_str())) + ":" + a.substr(2), "時刻");
    if (a.size() == 8) { int mo = std::atoi(a.substr(4, 2).c_str()), da = std::atoi(a.substr(6).c_str()); if (mo >= 1 && mo <= 12 && da >= 1 && da <= 31) add(a.substr(0, 4) + "/" + a.substr(4, 2) + "/" + a.substr(6), "日付"); }
    return;
  }
  // 項目名がなくても、形から体温・血圧とみられるもの
  const size_t dot = a.find('.');
  if (!known.item && a.size() == 4 && dot == 2 && (a[0] == '3' || a[0] == '4') && a.find_first_not_of("0123456789.") == std::string::npos) { add(a + "℃"); add("体温" + a + "℃"); }
  if (!known.item && bloodPressure(a)) {
    add(a + "mmHg"); add("血圧" + a + "mmHg"); add("BP " + a);
  }
  if (!a.empty() && a.back() == '=') {
    double v;
    if (evaluate(a.substr(0, a.size() - 1), &v) && std::fabs(v) < 1e15) {
      std::snprintf(b, sizeof b, "%.6f", v);
      std::string s = b; s.erase(s.find_last_not_of('0') + 1); if (!s.empty() && s.back() == '.') s.pop_back(); if (s == "-0") s = "0";
      std::vector<Candidate> rest; rest.swap(cands_);  // 計算結果は先頭に出す
      cands_.push_back({s, consumed, 0, "計算", {}}); cands_.push_back({a + s, consumed, 0, "計算", {}});
      for (auto &c : rest) cands_.push_back(std::move(c));
    }
  }
}

void Engine::addKanaForms(const std::u32string &t, int consumed) {
  const bool kana = std::any_of(t.begin(), t.end(), isKana);
  const std::string key = toKey(t);
  auto add = [&](const std::u32string &s, const char *note) {
    std::string u = toU8(s);
    addCandidate({u, consumed, 0, note, {{key, u, dict_->posNoun(), dict_->posNoun(), 0}}});
  };
  add(t, "");
  if (kana) { add(toKatakana(t), ""); add(toHalfKatakana(t), "半角"); }
  if (std::any_of(t.begin(), t.end(), isAsciiAlpha)) {
    std::u32string up = t, lo = t;
    for (auto &c : up) if (isLower(c)) c -= 32;
    for (auto &c : lo) if (c >= 'A' && c <= 'Z') c += 32;
    add(up, ""); add(lo, ""); add(toFullWidth(t), "全角"); add(toFullWidth(up), "全角");
  }
}

std::vector<std::vector<Piece>> Engine::groups(const std::vector<Piece> &p) const {
  std::vector<std::vector<Piece>> g;
  int prevClass = 1;
  for (size_t i = 0; i < p.size(); i++) {
    const int c = dict_->posClass(p[i].lid);
    const bool join = i > 0 && (c == 1 || prevClass == 2);
    if (!join) g.emplace_back();
    g.back().push_back(p[i]);
    prevClass = c;
  }
  return g;
}

void Engine::addPartials(const std::u32string &t, const std::string &key, const Conversion &best) {
  auto g = groups(best.pieces);
  size_t first = 0;
  if (g.size() > 1) {
    for (auto &p : g[0]) first += p.key.size();
    if (first > 0 && first < key.size()) {
      const std::string k = key.substr(0, first);
      LatticeOptions o{optMedical_, optFuzzy_, ctxRid_, std::u32string_view(t).substr(0, first)};
      auto h = history_.equal_range(k);
      for (auto it = h.first; it != h.second; ++it)
        addCandidate({it->second.surf, static_cast<int>(first), static_cast<uint8_t>(MK_F_PARTIAL | MK_F_HISTORY | it->second.flag), "", {{k, it->second.surf, it->second.lid, it->second.rid, it->second.flag}}, true});
      for (auto &c : lattice_->convert(k, o, 6))
        addCandidate({c.surface(), static_cast<int>(first), static_cast<uint8_t>(c.flags() | MK_F_PARTIAL), "", c.pieces});
    }
  }
  // 先頭から始まる語を長い順に
  std::vector<size_t> lens;
  lattice_->prefixes(key, 0, false, [&](size_t end, uint32_t, int) { if (end < key.size() && !(isDigit(static_cast<unsigned char>(key[end - 1])) && isDigit(static_cast<unsigned char>(key[end])))) lens.push_back(end); });
  std::sort(lens.rbegin(), lens.rend());
  lens.erase(std::unique(lens.begin(), lens.end()), lens.end());
  size_t budget = cands_.size() + 60;
  for (size_t len : lens) {
    if (cands_.size() >= budget) break;
    addExactEntries(key.substr(0, len), static_cast<int>(len), len == first ? 24 : 8, MK_F_PARTIAL, false);
  }
}

void Engine::buildJapanese() {
  size_t len = 0;
  const std::u32string t = convertible(&len);
  const std::string key = toKey(t);
  const int consumed = static_cast<int>(len);
  const bool all = range_ < 0;
  const bool whole = all && len == units_.size();
  if (whole && symbolsOnly(t)) { addSymbols(t, consumed); return; }
  if (key.empty()) { addKanaForms(text(), static_cast<int>(units_.size())); return; }
  // 数字で始まり、かなを含まないもの（120mg/dL など）は、英字の部分を略語として読み替えない
  if (whole && isDigit(t[0]) && std::none_of(t.begin(), t.end(), isKana)) {
    addHistoryExact(key, consumed); addCandidate({toU8(t), consumed, 0, "", {}});
    addSpecials(t, consumed); addKanaForms(t, consumed);
    return;
  }

  addHistoryExact(key, consumed);
  LatticeOptions o{optMedical_, optFuzzy_, ctxRid_, t};
  auto conv = lattice_->convert(key, o, 6);
  auto addConv = [&](size_t i) {
    if (i < conv.size()) addCandidate({conv[i].surface(), consumed, conv[i].flags(), "", conv[i].pieces});
  };
  // ローマ字入力で打った英字の略語（dm, copd など）。かなになりきらない綴りなら、略語のつもりとみて先頭に出す
  std::string raw;
  if (all && mode_ == MK_ROMAJI) raw = lowerAscii(rawRomaji());
  if (raw.size() < 2 || raw.size() > 8) raw.clear();
  bool latin = false;
  { const std::u32string full = text(); for (size_t i = 0; i + 1 < full.size(); i++) latin |= full[i] < 0x80; }
  if (!raw.empty() && latin) addAbbreviations(raw, static_cast<int>(units_.size()), 3);
  if (mode_ != MK_ENGLISH) addNumbers(t, consumed, 0);
  addConv(0);
  // 項目名と数値を続けて打ったとき（たいじゅう60 → 体重60kg）
  if (whole && !conv.empty()) {
    size_t p = t.size(); while (p > 0 && (isDigit(t[p - 1]) || t[p - 1] == '.' || t[p - 1] == '/')) p--;
    const std::string num = toU8(t.substr(p)), s = conv[0].surface();
    if (p > 0 && !num.empty() && s.size() > num.size() && s.compare(s.size() - num.size(), num.size(), num) == 0)
      for (auto &x : unitsFor(s.substr(0, s.size() - num.size()), num).units) addCandidate({s + x, consumed, 0, "", {}});
  }
  if (mode_ != MK_ENGLISH) addNumbers(t, consumed, 1);
  if (!raw.empty() && !latin) addAbbreviations(raw, static_cast<int>(units_.size()), 3);
  addAbbreviations(key, consumed, 6);
  if (all && optPredict_) addHistoryPredictions(key, consumed, t.size() <= 1 ? 6 : 3);
  // 打ちかけ（1語にまとまらない）なら予測を、完成した語なら同音語を先に見せる
  const bool complete = !conv.empty() && conv[0].pieces.size() == 1;
  // 濁点・小書きを省いた入力を1語として補う（たいちようえん → 大腸炎）
  std::vector<std::pair<int, std::pair<const Entry *, uint32_t>>> fuzzy;
  if (optFuzzy_ && key.size() >= 4) {
    lattice_->prefixes(key, 0, true, [&](size_t end, uint32_t ki, int subs) {
      if (subs == 0 || end != key.size()) return;
      for (const Entry *e = dict_->entriesBegin(ki); e != dict_->entriesEnd(ki); e++)
        if (e->flag() < kSymbol) fuzzy.push_back({lattice_->adjustedCost(*e, optMedical_) + subs * 500, {e, ki}});
    });
    const size_t n = std::min<size_t>(fuzzy.size(), 5);
    std::partial_sort(fuzzy.begin(), fuzzy.begin() + n, fuzzy.end(), [](auto &a, auto &b) { return a.first < b.first; });
    fuzzy.resize(n);
  }
  auto addFuzzy = [&](size_t i) {
    auto [e, ki] = fuzzy[i].second;
    std::string w = lattice_->surfaceOf(*e, ki);
    const uint8_t fl = e->flag() == kMedical ? MK_F_MEDICAL : 0;
    addCandidate({w, consumed, fl, "", {{std::string(dict_->key(ki)), w, dict_->lid(*e), dict_->rid(*e), fl}}});
  };
  if (!complete && !fuzzy.empty() && fuzzy[0].second.first->flag() == kMedical) addFuzzy(0);
  if (all && optPredict_ && t.size() >= 4 && !complete) {
    const size_t before = cands_.size();
    addDictionaryPredictions(key, consumed);
    // 上位2件だけ先に見せ、残りは変換候補の後ろへ
    if (cands_.size() > before + 2) {
      std::vector<Candidate> late(std::make_move_iterator(cands_.begin() + before + 2), std::make_move_iterator(cands_.end()));
      cands_.resize(before + 2);
      for (size_t i = 1; i < 4; i++) addConv(i);
      for (auto &c : late) cands_.push_back(std::move(c));
    }
  } else {
    for (size_t i = 1; i < 4; i++) addConv(i);
    if (all && optPredict_ && t.size() >= 2) addDictionaryPredictions(key, consumed);
  }
  if (mode_ != MK_ENGLISH) addNumbers(t, consumed, 2);
  addSpecials(t, consumed);
  for (size_t i = 0; i < fuzzy.size(); i++) addFuzzy(i);
  for (size_t i = 4; i < conv.size(); i++) addConv(i);
  for (int s = 1; s < 4; s++) {
    auto q = words_[s].equal_range(key);
    for (auto it = q.first; it != q.second; ++it) addCandidate({it->second.surf, consumed, it->second.flag, "", {{key, it->second.surf, it->second.lid, it->second.rid, it->second.flag}}});
  }
  addExactEntries(key, consumed, 40, 0, false);
  addKanaForms(all && len == units_.size() ? t : std::u32string(t), consumed);
  if (all && !conv.empty() && t.size() > 1) addPartials(t, key, conv[0]);
  addExactEntries(key, consumed, 200, 0, true);
  if (all && mode_ == MK_ROMAJI) {
    const std::string raw = rawRomaji();
    if (raw.size() >= 2) {
      std::string up = raw; for (char &c : up) if (c >= 'a' && c <= 'z') c -= 32;
      addCandidate({raw, static_cast<int>(units_.size()), 0, "英字", {}});
      addCandidate({up, static_cast<int>(units_.size()), 0, "英字", {}});
    }
  }
}

std::vector<std::string> Engine::fixTypos(const std::string &w) const {
  // 編集距離1の語を頻度順に
  std::vector<std::pair<int, std::string>> v;
  auto test = [&](const std::string &s, int penalty) {
    Range r = dict_->englishPrefix(s);
    for (uint32_t i = r.lo; i < r.hi && i < r.lo + 400; i++) {
      auto e = dict_->english(i);
      if (e.size() == s.size() && dict_->englishFreq(i) >= 30) v.push_back({dict_->englishFreq(i) + (dict_->englishMedical(i) ? 15 : 0) - penalty, std::string(e)});
      else if (e.size() > s.size()) break;
    }
  };
  for (size_t i = 0; i < w.size(); i++) {
    std::string d = w; d.erase(i, 1); test(d, 10);
    if (i + 1 < w.size() && w[i] != w[i + 1]) { std::string s = w; std::swap(s[i], s[i + 1]); test(s, 0); }
    for (char c = 'a'; c <= 'z'; c++) {
      if (i > 0 && c != w[i]) { std::string s = w; s[i] = c; test(s, 12); }
      if (i > 0) { std::string s = w; s.insert(i, 1, c); test(s, 6); }
    }
  }
  std::sort(v.begin(), v.end(), [](auto &a, auto &b) { return a.first > b.first; });
  std::vector<std::string> o;
  for (auto &p : v) { if (o.size() >= 3) break; if (std::find(o.begin(), o.end(), p.second) == o.end()) o.push_back(p.second); }
  return o;
}

void Engine::buildEnglish() {
  const std::string typed = toU8(text()), lower = lowerAscii(typed);
  const int consumed = static_cast<int>(units_.size());
  const bool cap = !typed.empty() && typed[0] >= 'A' && typed[0] <= 'Z';
  const bool allCap = cap && typed.size() > 1 && lowerAscii(typed) != typed && std::none_of(typed.begin(), typed.end(), [](char c) { return c >= 'a' && c <= 'z'; });
  auto shape = [&](std::string s) {
    if (allCap) for (char &c : s) { if (c >= 'a' && c <= 'z') c -= 32; }
    else if (cap && !s.empty() && s[0] >= 'a' && s[0] <= 'z') s[0] -= 32;
    return s;
  };
  auto add = [&](const std::string &s, uint8_t f) { addCandidate({s, consumed, f, "", {{lower, s, 0, 0, static_cast<uint8_t>(f & MK_F_MEDICAL)}}}); };
  add(typed, 0);
  if (symbolsOnly(text())) { addSymbols(text(), consumed); return; }
  if (isNumeric(text())) { addSpecials(text(), consumed); addKanaForms(text(), consumed); return; }
  if (toKey(text()).empty()) return;
  addAbbreviations(lower, consumed, 3);
  addHistoryExact(lower, consumed);
  addHistoryPredictions(lower, consumed, 3);
  Range r = dict_->englishPrefix(lower);
  std::vector<std::pair<int, uint32_t>> v;
  bool known = false;
  for (uint32_t i = r.lo; i < r.hi; i++) {
    auto e = dict_->english(i);
    if (e.size() == lower.size()) known = true;
    const int s = dict_->englishFreq(i) + (dict_->englishMedical(i) ? (lower.size() >= 3 ? 25 : 0) + optMedical_ * 5 : 0) - 2 * static_cast<int>(e.size() - lower.size());
    v.push_back({-s, i});
  }
  const size_t n = std::min<size_t>(v.size(), 12);
  std::partial_sort(v.begin(), v.begin() + n, v.end());
  if (!known && lower.size() >= 4) for (auto &s : fixTypos(lower)) add(shape(s), 0);
  if (optPredict_) for (size_t i = 0; i < n; i++) add(shape(std::string(dict_->english(v[i].second))), static_cast<uint8_t>(MK_F_PREDICTION | (dict_->englishMedical(v[i].second) ? MK_F_MEDICAL : 0)));
}

void Engine::buildNextWords() {
  if (!optPredict_ || ctxSurf_.empty()) return;
  for (auto &u : nextUnits_) addCandidate({u, 0, MK_F_PREDICTION, "", {}});
  auto it = next_.find(ctxSurf_);
  if (it != next_.end()) {
    auto v = it->second;
    std::sort(v.begin(), v.end(), [](const Next &a, const Next &b) { return a.count != b.count ? a.count > b.count : a.time > b.time; });
    for (size_t i = 0; i < v.size() && i < 8; i++)
      addCandidate({v[i].surf, 0, MK_F_HISTORY | MK_F_PREDICTION, "", {{v[i].key, v[i].surf, v[i].lid, v[i].rid, 0}}, true});
  }
  if (mode_ == MK_ENGLISH) return;
  static const char *units[] = {"mg", "mL", "錠", "回", "日", "歳", "%", "mmHg", "℃", "g", "mg/dL", "cm", "kg", "単位", "時間", "週", "か月", "年"};
  static const char *particles[] = {"の", "を", "は", "が", "に", "で", "と", "、", "。", "あり", "なし", "です"};
  if (ctxNumber_) for (auto u : units) addCandidate({u, 0, MK_F_PREDICTION, "", {}});
  else if (ctxRid_ && dict_->posClass(ctxRid_) == 0) for (auto p : particles) addCandidate({p, 0, MK_F_PREDICTION, "", {}});
}

void Engine::build() {
  if (!dirty_) return;
  dirty_ = false;
  cands_.clear(); seen_.clear();
  if (units_.empty()) buildNextWords();
  else if (mode_ == MK_ENGLISH) buildEnglish();
  else buildJapanese();
}

const std::string &Engine::state() {
  build();
  stateOut_ = toU8(text());
  stateOut_ += '\x1f';
  stateOut_ += std::to_string(range_ < 0 ? units_.size() : static_cast<size_t>(range_));
  for (auto &c : cands_) {
    stateOut_ += '\x1e'; stateOut_ += c.surf;
    stateOut_ += '\x1f'; stateOut_ += std::to_string(c.consumed);
    stateOut_ += '\x1f'; stateOut_ += std::to_string(c.flags);
    stateOut_ += '\x1f'; stateOut_ += c.note;
  }
  return stateOut_;
}

// ---- 確定と学習 --------------------------------------------------------

const std::string &Engine::select(int index) {
  build();
  out_.clear();
  if (index < 0 || index >= static_cast<int>(cands_.size())) return out_;
  Candidate c = cands_[index];
  out_ = c.surf;
  undoUnits_ = units_; undoText_ = units_.empty() ? "" : out_;
  const bool symbols = symbolsOnly(text());
  units_.erase(units_.begin(), units_.begin() + std::min<size_t>(c.consumed, units_.size()));
  range_ = -1; dirty_ = true;
  if (!c.pieces.empty()) learn(c.pieces);
  else { ctxSurf_ = c.surf; ctxRid_ = dict_->posNoun(); }
  if (symbols) { ctxSurf_.clear(); ctxRid_ = 0; }   // 記号の後は、次の語の予測につなげない
  committed(c.surf);
  return out_;
}

const std::string &Engine::commitRaw() {
  std::u32string t = text();
  if (mode_ == MK_ROMAJI && t.size() > 1 && t.back() == 'n' && isKana(t[t.size() - 2])) t.back() = U'ん';
  out_ = toU8(t);
  if (t.empty()) return out_;
  undoUnits_ = units_; undoText_ = out_;
  units_.clear(); range_ = -1; dirty_ = true;
  const std::string key = toKey(t);
  const bool word = key.size() >= 2 && key.size() <= 40 && (isKana(t[0]) || isAsciiAlpha(t[0]));
  if (word && optLearn_) { learnWord(key, out_, dict_->posNoun(), dict_->posNoun(), true, nowSec()); unsaved_++; }
  ctxSurf_ = symbolsOnly(t) ? "" : out_; ctxRid_ = 0;
  committed(out_);
  return out_;
}

const std::string &Engine::undo() {
  out_ = undoText_;
  if (undoText_.empty()) return out_;
  units_ = undoUnits_;
  if (before_.size() >= out_.size() && before_.compare(before_.size() - out_.size(), out_.size(), out_) == 0) before_.resize(before_.size() - out_.size());
  ctxNumber_ = false; nextUnits_.clear();
  undoText_.clear(); undoUnits_.clear();
  ctxSurf_.clear(); ctxRid_ = 0; range_ = -1; dirty_ = true;
  return out_;
}

int Engine::learnedCost(const std::string &key, int count) {
  return (key.size() <= 2 ? 4600 : 3600) - 450 * std::min(count, 6);
}

void Engine::learnWord(const std::string &key, const std::string &surf, uint16_t lid, uint16_t rid, bool wholeOnly, int64_t now) {
  if (key.empty() || key.size() > 40 || surf.empty() || surf.find_first_of("\t\n\x1e\x1f") != std::string::npos) return;
  auto r = history_.equal_range(key);
  for (auto it = r.first; it != r.second; ++it) {
    Word &w = it->second;
    if (w.surf != surf) continue;
    w.count++; w.time = now; w.cost = learnedCost(key, w.count);
    if (!wholeOnly) { w.wholeOnly = false; w.lid = lid; w.rid = rid; }
    return;
  }
  Word w;
  w.surf = surf; w.lid = lid; w.rid = rid; w.count = 1; w.time = now; w.cost = learnedCost(key, 1); w.wholeOnly = wholeOnly;
  history_.emplace(key, std::move(w));
}

void Engine::learnNext(const std::string &key, const std::string &surf, uint16_t lid, uint16_t rid, int64_t now) {
  if (ctxSurf_.empty() || surf.empty() || ctxSurf_.find('\t') != std::string::npos || surf.find('\t') != std::string::npos) return;
  auto &v = next_[ctxSurf_];
  for (auto &n : v) if (n.surf == surf) { n.count++; n.time = now; return; }
  if (v.size() >= 12) v.erase(std::min_element(v.begin(), v.end(), [](const Next &a, const Next &b) { return a.time < b.time; }));
  v.push_back({key, surf, lid, rid, 1, now});
}

void Engine::learn(const std::vector<Piece> &pieces) {
  const int64_t now = nowSec();
  if (mode_ == MK_ENGLISH || (pieces.size() == 1 && pieces[0].lid == 0)) {
    const bool ascii = std::all_of(pieces[0].key.begin(), pieces[0].key.end(), [](unsigned char c) { return c < 0x80; });
    if (optLearn_ && ascii) { learnWord(pieces[0].key, pieces[0].surf, 0, 0, true, now); learnNext(pieces[0].key, pieces[0].surf, 0, 0, now); unsaved_++; }
    ctxSurf_ = pieces[0].surf; ctxRid_ = 0;
    return;
  }
  auto gs = groups(pieces);
  std::string wholeKey, wholeSurf;
  for (auto &g : gs) {
    std::string k, s;
    for (auto &p : g) { k += p.key; s += p.surf; }
    if (optLearn_) {
      learnNext(k, s, g.front().lid, g.back().rid, now);
      const bool particle = dict_->posClass(g.front().lid) == 1;
      if (!particle) {
        learnWord(k, s, g.front().lid, g.back().rid, k.size() <= 1, now);
        // 「心筋梗塞の」のような文節からは中心の語も覚える
        if (g.size() > 1 && g.front().key.size() >= 2 && dict_->posClass(g.front().lid) == 0) learnWord(g.front().key, g.front().surf, g.front().lid, g.front().rid, false, now);
      }
    }
    ctxSurf_ = s; ctxRid_ = g.back().rid;
    wholeKey += k; wholeSurf += s;
  }
  if (optLearn_) {
    if (gs.size() > 1) learnWord(wholeKey, wholeSurf, pieces.front().lid, pieces.back().rid, true, now);
    if (++unsaved_ >= 20) save();
  }
}

bool Engine::forget(int index) {
  build();
  if (index < 0 || index >= static_cast<int>(cands_.size()) || !cands_[index].forgettable) return false;
  const Candidate c = cands_[index];
  bool hit = false;
  if (!c.pieces.empty()) {
    auto r = history_.equal_range(c.pieces[0].key);
    for (auto it = r.first; it != r.second;) { if (it->second.surf == c.surf) { it = history_.erase(it); hit = true; } else ++it; }
  }
  if (units_.empty()) {
    auto it = next_.find(ctxSurf_);
    if (it != next_.end()) { auto &v = it->second; auto e = std::remove_if(v.begin(), v.end(), [&](const Next &n) { return n.surf == c.surf; }); hit |= e != v.end(); v.erase(e, v.end()); }
  }
  dirty_ = true;
  if (hit) { unsaved_++; save(); }
  return hit;
}

void Engine::clearHistory() { history_.clear(); next_.clear(); resetContext(); unsaved_++; save(); }

void Engine::loadHistory() {
  if (historyPath_.empty()) return;
  std::ifstream f(historyPath_, std::ios::binary);
  std::string l;
  if (!f || !std::getline(f, l) || l != "#MKH1 " + std::to_string(dict_->ids())) return;
  auto id = [&](const std::string &s) { int v = std::atoi(s.c_str()); return static_cast<uint16_t>(v >= 0 && v < static_cast<int>(dict_->ids()) ? v : 0); };
  while (std::getline(f, l)) {
    auto c = splitTabs(l);
    if (c.size() == 8 && c[0] == "W") {
      std::string key = toKey(toU32(c[1])); if (key.empty()) continue;
      Word w; w.surf = c[2]; w.lid = id(c[3]); w.rid = id(c[4]); w.count = std::atoi(c[5].c_str()); w.time = std::atoll(c[6].c_str()); w.wholeOnly = c[7] == "1";
      w.cost = learnedCost(key, w.count);
      history_.emplace(std::move(key), std::move(w));
    } else if (c.size() == 8 && c[0] == "N") {
      next_[c[1]].push_back({toKey(toU32(c[2])), c[3], id(c[4]), id(c[5]), std::atoi(c[6].c_str()), std::atoll(c[7].c_str())});
    }
  }
}

bool Engine::save() {
  if (historyPath_.empty()) return false;
  if (unsaved_ == 0) return true;
  if (history_.size() > kMaxHistory) {  // 古くて使われていない語から捨てる
    const int64_t now = nowSec();
    std::vector<double> s; s.reserve(history_.size());
    for (auto &p : history_) s.push_back(historyScore(p.second, now));
    const size_t cut = s.size() - kMaxHistory * 9 / 10;
    std::nth_element(s.begin(), s.begin() + cut, s.end());
    const double th = s[cut];
    for (auto it = history_.begin(); it != history_.end();) it = historyScore(it->second, now) < th ? history_.erase(it) : std::next(it);
  }
  while (next_.size() > kMaxNext) next_.erase(next_.begin());
  const std::string tmp = historyPath_ + ".tmp";
  {
    std::ofstream f(tmp, std::ios::binary | std::ios::trunc);
    if (!f) return false;
    f << "#MKH1 " << dict_->ids() << '\n';
    for (auto &[k, w] : history_)
      f << "W\t" << toU8(keyToKana(k)) << '\t' << w.surf << '\t' << w.lid << '\t' << w.rid << '\t' << w.count << '\t' << w.time << '\t' << (w.wholeOnly ? 1 : 0) << '\n';
    for (auto &[p, v] : next_)
      for (auto &n : v) f << "N\t" << p << '\t' << toU8(keyToKana(n.key)) << '\t' << n.surf << '\t' << n.lid << '\t' << n.rid << '\t' << n.count << '\t' << n.time << '\n';
    f.flush();
    if (!f) return false;
  }
#ifdef _WIN32
  std::remove(historyPath_.c_str());
#endif
  if (std::rename(tmp.c_str(), historyPath_.c_str()) != 0) return false;
  unsaved_ = 0;
  return true;
}

}  // namespace mk

// ---- C API ---------------------------------------------------------------

struct mk_engine { mk::Engine e; };

static mk_engine *make(std::unique_ptr<mk::Dictionary> d, bool ok, const char *dir) {
  return ok ? new mk_engine{mk::Engine(std::move(d), dir ? dir : "")} : nullptr;
}

extern "C" {
mk_engine *mk_create(const char *path, const char *dir) { auto d = std::make_unique<mk::Dictionary>(); bool ok = d->openPath(path); return make(std::move(d), ok, dir); }
mk_engine *mk_create_fd(int fd, int64_t off, int64_t len, const char *dir) { auto d = std::make_unique<mk::Dictionary>(); bool ok = d->openFd(fd, off, len); return make(std::move(d), ok, dir); }
void mk_destroy(mk_engine *m) { if (m) { m->e.save(); delete m; } }
void mk_set_option(mk_engine *m, int o, int v) { m->e.setOption(o, v); }
int mk_load_words(mk_engine *m, int slot, const char *p) { return m->e.loadWords(slot, p); }
void mk_set_mode(mk_engine *m, int mode) { m->e.setMode(mode); }
void mk_input(mk_engine *m, const char *s) { m->e.input(s); }
int mk_continues(mk_engine *m, const char *s) { return m->e.continues(s); }
void mk_replace_last(mk_engine *m, const char *s) { m->e.replaceLast(s); }
int mk_modify_last(mk_engine *m) { return m->e.modifyLast(); }
int mk_backspace(mk_engine *m) { return m->e.backspace(); }
void mk_move_range(mk_engine *m, int d) { m->e.moveRange(d); }
int mk_is_composing(mk_engine *m) { return m->e.composing(); }
void mk_clear(mk_engine *m) { m->e.clear(); }
const char *mk_state(mk_engine *m) { return m->e.state().c_str(); }
const char *mk_select(mk_engine *m, int i) { return m->e.select(i).c_str(); }
const char *mk_commit_raw(mk_engine *m) { return m->e.commitRaw().c_str(); }
const char *mk_undo(mk_engine *m) { return m->e.undo().c_str(); }
int mk_forget(mk_engine *m, int i) { return m->e.forget(i); }
void mk_set_before(mk_engine *m, const char *s) { m->e.setBefore(s); }
void mk_reset_context(mk_engine *m) { m->e.resetContext(); }
void mk_clear_history(mk_engine *m) { m->e.clearHistory(); }
int mk_save(mk_engine *m) { return m->e.save(); }
}
