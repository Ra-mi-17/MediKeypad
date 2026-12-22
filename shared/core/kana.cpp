#include "kana.h"

#include <array>
#include <unordered_map>

namespace mk {

std::u32string toU32(std::string_view s) {
  std::u32string o;
  for (size_t i = 0; i < s.size();) {
    unsigned char c = s[i];
    int n = c < 0x80 ? 1 : c < 0xe0 ? 2 : c < 0xf0 ? 3 : 4;
    if (i + n > s.size()) break;
    char32_t v = n == 1 ? c : c & (0xff >> (n + 1));
    for (int k = 1; k < n; k++) v = (v << 6) | (s[i + k] & 0x3f);
    o.push_back(v);
    i += n;
  }
  return o;
}

void appendU8(std::string &o, char32_t c) {
  if (c < 0x80) o += static_cast<char>(c);
  else if (c < 0x800) { o += static_cast<char>(0xc0 | c >> 6); o += static_cast<char>(0x80 | (c & 63)); }
  else if (c < 0x10000) { o += static_cast<char>(0xe0 | c >> 12); o += static_cast<char>(0x80 | ((c >> 6) & 63)); o += static_cast<char>(0x80 | (c & 63)); }
  else { o += static_cast<char>(0xf0 | c >> 18); o += static_cast<char>(0x80 | ((c >> 12) & 63)); o += static_cast<char>(0x80 | ((c >> 6) & 63)); o += static_cast<char>(0x80 | (c & 63)); }
}

std::string toU8(std::u32string_view s) { std::string o; for (char32_t c : s) appendU8(o, c); return o; }

std::u32string toKatakana(std::u32string_view s) {
  std::u32string o(s);
  for (auto &c : o) if (c >= 0x3041 && c <= 0x3096) c += 0x60;
  return o;
}
std::u32string toHiragana(std::u32string_view s) {
  std::u32string o(s);
  for (auto &c : o) if (c >= 0x30a1 && c <= 0x30f6) c -= 0x60;
  return o;
}

std::u32string toHalfKatakana(std::u32string_view s) {
  static const std::u32string full = U"アイウエオカキクケコサシスセソタチツテトナニヌネノハヒフヘホマミムメモヤユヨラリルレロワヲンァィゥェォャュョッー、。・「」";
  static const std::u32string half = U"ｱｲｳｴｵｶｷｸｹｺｻｼｽｾｿﾀﾁﾂﾃﾄﾅﾆﾇﾈﾉﾊﾋﾌﾍﾎﾏﾐﾑﾒﾓﾔﾕﾖﾗﾘﾙﾚﾛﾜｦﾝｧｨｩｪｫｬｭｮｯｰ､｡･｢｣";
  static const std::u32string daku = U"ガギグゲゴザジズゼゾダヂヅデドバビブベボヴ", dakuB = U"カキクケコサシスセソタチツテトハヒフヘホウ";
  static const std::u32string han = U"パピプペポ", hanB = U"ハヒフヘホ";
  std::u32string o;
  for (char32_t c : toKatakana(s)) {
    char32_t mark = 0;
    size_t p = daku.find(c);
    if (p != std::u32string::npos) { c = dakuB[p]; mark = U'ﾞ'; }
    else if ((p = han.find(c)) != std::u32string::npos) { c = hanB[p]; mark = U'ﾟ'; }
    p = full.find(c);
    o += p == std::u32string::npos ? c : half[p];
    if (mark) o += mark;
  }
  return o;
}

std::u32string toFullWidth(std::u32string_view s) {
  std::u32string o(s);
  for (auto &c : o) { if (c > 0x20 && c < 0x7f) c += 0xfee0; else if (c == 0x20) c = 0x3000; }
  return o;
}

static const std::u32string kSym = U"ー・、。「」〜…※→←↑↓○×△□☆★〒々〆";

unsigned char keyByte(char32_t c) {
  if (c >= 0xff01 && c <= 0xff5e) c -= 0xfee0;
  if (c >= 'A' && c <= 'Z') c += 32;
  if (c > 0x20 && c < 0x7f) return static_cast<unsigned char>(c);
  if (c >= 0x30a1 && c <= 0x30f6) c -= 0x60;
  if (c >= 0x3041 && c <= 0x3096) return static_cast<unsigned char>(0x80 + c - 0x3041);
  size_t p = kSym.find(c);
  return p == std::u32string::npos ? 0 : static_cast<unsigned char>(0xd6 + p);
}

std::string toKey(std::u32string_view s) {
  std::string o;
  for (char32_t c : s) { unsigned char b = keyByte(c); if (!b) return {}; o += static_cast<char>(b); }
  return o;
}

std::u32string keyToKana(std::string_view k) {
  std::u32string o;
  for (unsigned char b : k) {
    if (b < 0x80) o += b;
    else if (b <= 0xd5) o += char32_t(0x3041 + b - 0x80);
    else if (b - 0xd6u < kSym.size()) o += kSym[b - 0xd6];
  }
  return o;
}

// 小゛゜の循環。先頭が元の字
static const std::vector<std::u32string> &cycles() {
  static const std::vector<std::u32string> v = {
      U"あぁ", U"いぃ", U"うぅゔ", U"えぇ", U"おぉ", U"かが", U"きぎ", U"くぐ", U"けげ", U"こご", U"さざ", U"しじ", U"すず", U"せぜ", U"そぞ",
      U"ただ", U"ちぢ", U"つっづ", U"てで", U"とど", U"はばぱ", U"ひびぴ", U"ふぶぷ", U"へべぺ", U"ほぼぽ", U"やゃ", U"ゆゅ", U"よょ", U"わゎ"};
  return v;
}

char32_t nextVariant(char32_t c) {
  for (const auto &s : cycles()) { size_t p = s.find(c); if (p != std::u32string::npos) return s[(p + 1) % s.size()]; }
  if (c >= 'a' && c <= 'z') return c - 32;
  if (c >= 'A' && c <= 'Z') return c + 32;
  return c;
}

const std::vector<unsigned char> &fuzzyAlternatives(unsigned char b) {
  static const auto table = [] {
    std::array<std::vector<unsigned char>, 256> t;
    for (const auto &s : cycles()) {
      if (s[0] >= U'あ' && s[0] <= U'お') continue;  // ぁぃぅぇぉ は対象外
      for (size_t i = 1; i < s.size(); i++) t[keyByte(s[0])].push_back(keyByte(s[i]));
    }
    return t;
  }();
  return table[b];
}

static const std::unordered_map<std::string, std::u32string> &romaji() {
  static const auto table = [] {
    std::unordered_map<std::string, std::u32string> m = {
        {"a", U"あ"}, {"i", U"い"}, {"u", U"う"}, {"e", U"え"}, {"o", U"お"}, {"nn", U"ん"}, {"n'", U"ん"}, {"xn", U"ん"},
        {"wu", U"う"}, {"whu", U"う"}, {"yi", U"い"}, {"ye", U"いぇ"}, {"shi", U"し"}, {"chi", U"ち"}, {"tsu", U"つ"}, {"fu", U"ふ"}, {"ji", U"じ"},
        {"xtu", U"っ"}, {"ltu", U"っ"}, {"xtsu", U"っ"}, {"ltsu", U"っ"}, {"xwa", U"ゎ"}, {"lwa", U"ゎ"}, {"xka", U"ゕ"}, {"xke", U"ゖ"},
        {"wi", U"うぃ"}, {"we", U"うぇ"}, {"wyi", U"ゐ"}, {"wye", U"ゑ"}, {"tsa", U"つぁ"}, {"tsi", U"つぃ"}, {"tse", U"つぇ"}, {"tso", U"つぉ"},
        {"fa", U"ふぁ"}, {"fi", U"ふぃ"}, {"fe", U"ふぇ"}, {"fo", U"ふぉ"}, {"fyu", U"ふゅ"}, {"va", U"ゔぁ"}, {"vi", U"ゔぃ"}, {"vu", U"ゔ"}, {"ve", U"ゔぇ"}, {"vo", U"ゔぉ"},
        {"thi", U"てぃ"}, {"thu", U"てゅ"}, {"tha", U"てゃ"}, {"the", U"てぇ"}, {"tho", U"てょ"}, {"dhi", U"でぃ"}, {"dhu", U"でゅ"}, {"dha", U"でゃ"}, {"dhe", U"でぇ"}, {"dho", U"でょ"},
        {"twu", U"とぅ"}, {"dwu", U"どぅ"}, {"she", U"しぇ"}, {"che", U"ちぇ"}, {"je", U"じぇ"}, {"ca", U"か"}, {"ci", U"し"}, {"cu", U"く"}, {"ce", U"せ"}, {"co", U"こ"},
        {"qa", U"くぁ"}, {"qi", U"くぃ"}, {"qu", U"く"}, {"qe", U"くぇ"}, {"qo", U"くぉ"}, {"gwa", U"ぐぁ"}, {"kwa", U"くぁ"}};
    struct Row { const char *c; const char32_t *k; };
    const Row rows[] = {{"k", U"かきくけこ"}, {"g", U"がぎぐげご"}, {"s", U"さしすせそ"}, {"z", U"ざじずぜぞ"}, {"t", U"たちつてと"}, {"d", U"だぢづでど"},
                        {"n", U"なにぬねの"}, {"h", U"はひふへほ"}, {"b", U"ばびぶべぼ"}, {"p", U"ぱぴぷぺぽ"}, {"m", U"まみむめも"}, {"r", U"らりるれろ"},
                        {"x", U"ぁぃぅぇぉ"}, {"l", U"ぁぃぅぇぉ"}};
    const char *v = "aiueo";
    for (auto &r : rows) for (int i = 0; i < 5; i++) m[std::string(r.c) + v[i]] = std::u32string(1, r.k[i]);
    m["ya"] = U"や"; m["yu"] = U"ゆ"; m["yo"] = U"よ"; m["wa"] = U"わ"; m["wo"] = U"を";
    const Row y[] = {{"ky", U"き"}, {"gy", U"ぎ"}, {"sy", U"し"}, {"sh", U"し"}, {"zy", U"じ"}, {"jy", U"じ"}, {"j", U"じ"}, {"ty", U"ち"}, {"cy", U"ち"}, {"ch", U"ち"},
                     {"dy", U"ぢ"}, {"ny", U"に"}, {"hy", U"ひ"}, {"by", U"び"}, {"py", U"ぴ"}, {"my", U"み"}, {"ry", U"り"}};
    const char32_t *sm = U"ゃぃゅぇょ";
    for (auto &r : y) for (int i = 0; i < 5; i++) { std::string k = std::string(r.c) + v[i]; if (!m.count(k)) m[k] = std::u32string(r.k) + sm[i]; }
    for (const char *p : {"x", "l"}) { m[std::string(p) + "ya"] = U"ゃ"; m[std::string(p) + "yu"] = U"ゅ"; m[std::string(p) + "yo"] = U"ょ"; }
    return m;
  }();
  return table;
}

bool romajiStep(const std::string &pending, char c, RomajiResult &out) {
  const auto &t = romaji();
  std::string p = pending + c;
  auto vowel = [](char x) { return x == 'a' || x == 'i' || x == 'u' || x == 'e' || x == 'o'; };
  auto it = t.find(p);
  if (it != t.end()) { out = {it->second, ""}; return true; }
  if (!pending.empty()) {
    char last = pending.back();
    if (last == 'n' && !vowel(c) && c != 'y' && c != 'n') {
      if (pending.size() == 1) { out = {U"ん", std::string(1, c)}; return true; }
    }
    if (pending.size() == 1 && last == c && !vowel(c) && c != 'n' && c >= 'a' && c <= 'z') { out = {U"っ", std::string(1, c)}; return true; }
    if (pending == "t" && c == 'c') { out = {U"っ", "c"}; return true; }
  }
  return false;
}

}  // namespace mk
