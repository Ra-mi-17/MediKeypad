// 最小コスト法のかな漢字変換（Viterbi + 後ろ向きA*によるN-best）
#pragma once
#include <functional>
#include <map>
#include <string>
#include <string_view>
#include <vector>

#include "dictionary.h"

namespace mk {

struct Word {           // ユーザー辞書・追加辞書・学習
  std::string surf;
  uint16_t lid = 0, rid = 0;
  int cost = 0;
  uint8_t flag = 0;     // MK_F_*
  bool wholeOnly = false;  // 文中の部品には使わず、全体一致と予測だけに使う
  int count = 0;
  int64_t time = 0;
};
using WordMap = std::multimap<std::string, Word>;

struct Piece {          // 変換結果の1語
  std::string key, surf;
  uint16_t lid, rid;
  uint8_t flags;        // MK_F_*
};
struct Conversion {
  std::vector<Piece> pieces;
  int cost = 0;
  std::string surface() const { std::string s; for (auto &p : pieces) s += p.surf; return s; }
  uint8_t flags() const { uint8_t f = 0; for (auto &p : pieces) f |= p.flags; return f; }
};

struct LatticeOptions {
  int medical = 1;
  bool fuzzy = true;
  uint16_t leftContext = 0;
  std::u32string_view original = {};  // key と同じ長さの元の入力。英字の大文字小文字を保つ
};

class Lattice {
 public:
  Lattice(const Dictionary &d, std::vector<const WordMap *> extra) : d_(d), extra_(std::move(extra)) {}
  std::vector<Conversion> convert(const std::string &key, const LatticeOptions &o, size_t n);
  // key の先頭から始まる辞書語を列挙する: f(終端位置, エントリ, 辞書側キー番号, 省略補完の数)
  void prefixes(const std::string &key, size_t start, bool fuzzy, const std::function<void(size_t, uint32_t, int)> &f) const;
  std::string surfaceOf(const Entry &e, uint32_t keyIndex) const;
  int adjustedCost(const Entry &e, int medical) const;

 private:
  struct Node {
    int start, end;
    uint16_t lid, rid;
    int cost, total, prev;
    const Entry *entry; uint32_t keyIndex;  // 辞書語
    const Word *word;                       // 追加語
    uint8_t flags;
  };
  std::string surfaceOf(const Node &n, const std::string &key, const LatticeOptions &o) const;
  const Dictionary &d_;
  std::vector<const WordMap *> extra_;
};

}  // namespace mk
