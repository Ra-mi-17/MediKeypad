// 入力セッション: 未確定文字列の編集、候補の組み立て、学習
#pragma once
#include <memory>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <vector>

#include "dictionary.h"
#include "lattice.h"
#include "mk_core.h"

namespace mk {

struct Candidate {
  std::string surf;
  int consumed = 0;       // 消費する未確定文字数
  uint8_t flags = 0;
  std::string note;
  std::vector<Piece> pieces;
  bool forgettable = false;
};

class Engine {
 public:
  Engine(std::unique_ptr<Dictionary> d, std::string userDir);

  void setOption(int o, int v);
  int loadWords(int slot, const char *path);
  void setMode(int m) { mode_ = m; dirty_ = true; }
  void input(std::string_view s);
  bool continues(std::string_view s) const;
  void replaceLast(std::string_view s);
  bool modifyLast();
  bool backspace();
  void moveRange(int delta);
  bool composing() const { return !units_.empty(); }
  void clear();
  const std::string &state();
  const std::string &select(int index);
  const std::string &commitRaw();
  const std::string &undo();
  bool forget(int index);
  void setBefore(std::string_view s);
  void resetContext();
  void clearHistory();
  bool save();

 private:
  struct Unit { char32_t ch; std::string raw; };
  struct Next { std::string key, surf; uint16_t lid, rid; int count; int64_t time; };

  void inputChar(char32_t c);
  std::u32string text() const;
  std::u32string convertible(size_t *len) const;  // 変換対象（末尾の打ちかけローマ字を除く）
  std::string rawRomaji() const;
  void build();
  void buildJapanese();
  void buildEnglish();
  void buildNextWords();
  bool addCandidate(Candidate c);
  void addHistoryExact(const std::string &key, int consumed);
  void addHistoryPredictions(const std::string &key, int consumed, size_t limit);
  void addDictionaryPredictions(const std::string &key, int consumed);
  void addExactEntries(const std::string &key, int consumed, int limit, uint8_t flags, bool symbols);
  void addAbbreviations(const std::string &key, int consumed, int limit);
  void addSymbols(const std::u32string &t, int consumed);
  void addSpecials(const std::u32string &t, int consumed);
  int addNumbers(const std::u32string &t, int consumed, int stage);
  void addPartials(const std::u32string &t, const std::string &key, const Conversion &best);
  void addKanaForms(const std::u32string &t, int consumed);
  std::vector<std::vector<Piece>> groups(const std::vector<Piece> &p) const;
  void committed(const std::string &surf);
  void learn(const std::vector<Piece> &pieces);
  void learnWord(const std::string &key, const std::string &surf, uint16_t lid, uint16_t rid, bool wholeOnly, int64_t now);
  void learnNext(const std::string &key, const std::string &surf, uint16_t lid, uint16_t rid, int64_t now);
  static int learnedCost(const std::string &key, int count);
  void loadHistory();
  std::vector<std::string> fixTypos(const std::string &lower) const;

  std::unique_ptr<Dictionary> dict_;
  std::string historyPath_;
  WordMap history_;
  WordMap words_[4];
  std::unordered_map<std::string, std::vector<Next>> next_;
  std::unique_ptr<Lattice> lattice_;

  std::vector<Unit> units_;
  int mode_ = MK_KANA;
  int range_ = -1;  // -1: 全体
  int optMedical_ = 1;
  bool optFuzzy_ = true, optLearn_ = true, optPredict_ = true;
  uint16_t ctxRid_ = 0;
  std::string ctxSurf_;
  bool ctxNumber_ = false;
  std::string before_;                  // カーソルの前の文章。単位を選ぶのに使う（保存はしない）
  std::vector<std::string> nextUnits_;  // 確定した数値に続く単位

  std::vector<Unit> undoUnits_;
  std::string undoText_;

  bool dirty_ = true;
  std::vector<Candidate> cands_;
  std::unordered_set<std::string> seen_;
  std::string out_, stateOut_;
  int unsaved_ = 0;
};

}  // namespace mk
