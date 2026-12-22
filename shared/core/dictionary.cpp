#include "dictionary.h"

#include <cstdio>
#include <cstdlib>
#ifndef _WIN32
#include <fcntl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>
#endif

namespace mk {

Dictionary::~Dictionary() {
  if (!map_) return;
  if (heap_) std::free(const_cast<char *>(map_));
#ifndef _WIN32
  else munmap(const_cast<char *>(map_), mapSize_);
#endif
}

bool Dictionary::openPath(const char *path) {
#ifdef _WIN32
  FILE *f = std::fopen(path, "rb");
  if (!f) return false;
  std::fseek(f, 0, SEEK_END);
  long n = std::ftell(f);
  std::fseek(f, 0, SEEK_SET);
  char *buf = static_cast<char *>(std::malloc(n));
  bool ok = buf && std::fread(buf, 1, n, f) == static_cast<size_t>(n);
  std::fclose(f);
  map_ = buf; mapSize_ = n; heap_ = true;
  return ok && attach(buf, n);
#else
  int fd = open(path, O_RDONLY);
  if (fd < 0) return false;
  struct stat st;
  bool ok = fstat(fd, &st) == 0 && openFd(fd, 0, st.st_size);
  close(fd);
  return ok;
#endif
}

bool Dictionary::openFd(int fd, int64_t offset, int64_t length) {
#ifdef _WIN32
  (void)fd; (void)offset; (void)length;
  return false;
#else
  const int64_t page = sysconf(_SC_PAGESIZE);
  const int64_t skew = offset % page;
  void *p = mmap(nullptr, length + skew, PROT_READ, MAP_PRIVATE, fd, offset - skew);
  if (p == MAP_FAILED) return false;
  map_ = static_cast<char *>(p); mapSize_ = length + skew;
  return attach(map_ + skew, length);
#endif
}

bool Dictionary::attach(const char *b, size_t size) {
  if (size < 16 + 12 * 8 || std::memcmp(b, "MKD1", 4) != 0) return false;
  uint32_t head[2];
  std::memcpy(head, b + 4, 8);
  if (head[0] != 1 || head[1] != 12) return false;
  const char *s[12];
  for (int i = 0; i < 12; i++) {
    uint32_t o[2];
    std::memcpy(o, b + 16 + i * 8, 8);
    if (static_cast<uint64_t>(o[0]) + o[1] > size) return false;
    s[i] = b + o[0];
  }
  meta_ = reinterpret_cast<const uint32_t *>(s[0]);
  pairs_ = reinterpret_cast<const uint16_t *>(s[1]);
  posClass_ = reinterpret_cast<const uint8_t *>(s[2]);
  matrix_ = reinterpret_cast<const uint16_t *>(s[3]);
  keyOff_ = reinterpret_cast<const uint32_t *>(s[4]);
  keyBytes_ = s[5];
  entryStart_ = reinterpret_cast<const uint32_t *>(s[6]);
  entries_ = reinterpret_cast<const Entry *>(s[7]);
  pool_ = s[8];
  enOff_ = reinterpret_cast<const uint32_t *>(s[9]);
  enBytes_ = s[10];
  enInfo_ = reinterpret_cast<const uint8_t *>(s[11]);
  return true;
}

Range Dictionary::narrow(Range r, size_t depth, unsigned char b) const {
  // 短いキーが先に並ぶので「depth文字目が b 未満（または無い）」を飛ばす
  auto at = [&](uint32_t i) -> int {
    uint32_t len = keyOff_[i + 1] - keyOff_[i];
    return len <= depth ? -1 : static_cast<unsigned char>(keyBytes_[keyOff_[i] + depth]);
  };
  uint32_t lo = r.lo, hi = r.hi;
  while (lo < hi) { uint32_t m = lo + (hi - lo) / 2; if (at(m) < b) lo = m + 1; else hi = m; }
  uint32_t first = lo;
  hi = r.hi;
  while (lo < hi) { uint32_t m = lo + (hi - lo) / 2; if (at(m) <= b) lo = m + 1; else hi = m; }
  return {first, lo};
}

Range Dictionary::englishPrefix(std::string_view p) const {
  auto cmp = [&](uint32_t i) {  // 先頭 p.size() 文字を小文字で比較
    std::string_view w = english(i);
    for (size_t k = 0; k < p.size(); k++) {
      if (k >= w.size()) return -1;
      unsigned char c = w[k]; if (c >= 'A' && c <= 'Z') c += 32;
      unsigned char d = p[k];
      if (c != d) return c < d ? -1 : 1;
    }
    return 0;
  };
  uint32_t lo = 0, hi = englishCount();
  while (lo < hi) { uint32_t m = (lo + hi) / 2; if (cmp(m) < 0) lo = m + 1; else hi = m; }
  uint32_t first = lo; hi = englishCount();
  while (lo < hi) { uint32_t m = (lo + hi) / 2; if (cmp(m) <= 0) lo = m + 1; else hi = m; }
  return {first, lo};
}

}  // namespace mk
