// medikeypad.dic (MKD1) の読み取り。ファイルは mmap したまま参照し、常駐メモリを増やさない。
#pragma once
#include <cstdint>
#include <cstring>
#include <string>
#include <string_view>

namespace mk {

enum Flag : uint8_t { kNormal = 0, kMedical = 1, kSymbol = 2, kKanji = 3 };

#pragma pack(push, 1)
struct Entry {
  uint32_t surf;  // 最上位=ひらがなのまま, 次=カタカナ, それ以外は文字列プール内の位置
  uint16_t pair;
  uint16_t costflag;
  int cost() const { return costflag & 0x3fff; }
  Flag flag() const { return static_cast<Flag>(costflag >> 14); }
};
#pragma pack(pop)

struct Range { uint32_t lo, hi; bool empty() const { return lo >= hi; } };

class Dictionary {
 public:
  ~Dictionary();
  bool openPath(const char *path);
  bool openFd(int fd, int64_t offset, int64_t length);

  uint32_t ids() const { return meta_[0]; }
  uint32_t keys() const { return meta_[1]; }
  uint32_t englishCount() const { return meta_[4]; }
  uint16_t posNoun() const { return static_cast<uint16_t>(meta_[5]); }
  uint16_t posNumber() const { return static_cast<uint16_t>(meta_[7]); }
  uint16_t posOrg() const { return static_cast<uint16_t>(meta_[8]); }
  uint16_t posSymbol() const { return static_cast<uint16_t>(meta_[9]); }
  uint16_t posPerson() const { return static_cast<uint16_t>(meta_[13]); }

  uint16_t lid(const Entry &e) const { return pairs_[e.pair * 2]; }
  uint16_t rid(const Entry &e) const { return pairs_[e.pair * 2 + 1]; }
  int posClass(uint16_t id) const { return posClass_[id]; }
  int conn(uint16_t rid, uint16_t lid) const { return matrix_[static_cast<size_t>(rid) * ids() + lid]; }

  std::string_view key(uint32_t i) const { return {keyBytes_ + keyOff_[i], keyOff_[i + 1] - keyOff_[i]}; }
  const Entry *entriesBegin(uint32_t i) const { return entries_ + entryStart_[i]; }
  const Entry *entriesEnd(uint32_t i) const { return entries_ + entryStart_[i + 1]; }
  const char *pool(uint32_t off) const { return pool_ + off; }

  Range all() const { return {0, keys()}; }
  // depth 文字目が b であるキーに絞る（depth 文字までは一致済みであること）
  Range narrow(Range r, size_t depth, unsigned char b) const;
  bool exact(Range r, size_t depth) const { return !r.empty() && key(r.lo).size() == depth; }

  std::string_view english(uint32_t i) const { return {enBytes_ + enOff_[i], enOff_[i + 1] - enOff_[i]}; }
  int englishFreq(uint32_t i) const { return enInfo_[i] & 127; }
  bool englishMedical(uint32_t i) const { return enInfo_[i] & 128; }
  Range englishPrefix(std::string_view lower) const;

 private:
  bool attach(const char *base, size_t size);
  const char *map_ = nullptr;
  size_t mapSize_ = 0;
  bool heap_ = false;
  const uint32_t *meta_ = nullptr;
  const uint16_t *pairs_ = nullptr;
  const uint8_t *posClass_ = nullptr;
  const uint16_t *matrix_ = nullptr;
  const uint32_t *keyOff_ = nullptr;
  const char *keyBytes_ = nullptr;
  const uint32_t *entryStart_ = nullptr;
  const Entry *entries_ = nullptr;
  const char *pool_ = nullptr;
  const uint32_t *enOff_ = nullptr;
  const char *enBytes_ = nullptr;
  const uint8_t *enInfo_ = nullptr;
};

}  // namespace mk
