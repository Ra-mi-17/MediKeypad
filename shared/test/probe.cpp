// 手元確認用: probe <辞書> <mode> <医学レベル> 読み...  → 上位候補と所要時間
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include "../core/mk_core.h"
#ifdef _WIN32
#include <windows.h>
#endif
int main(int argc, char **argv) {
#ifdef _WIN32
  SetConsoleOutputCP(CP_UTF8);
#endif
  mk_engine *e = mk_create(argv[1], "");
  if (!e) { puts("open failed"); return 1; }
  mk_set_mode(e, std::atoi(argv[2])); mk_set_option(e, MK_OPT_MEDICAL, std::atoi(argv[3]));
  char line[1024];
  while (std::fgets(line, sizeof line, stdin)) {
    line[std::strcspn(line, "\r\n")] = 0; if (!*line) continue;
    mk_clear(e); mk_reset_context(e);
    auto t0 = std::chrono::steady_clock::now();
    mk_input(e, line); std::string s = mk_state(e);
    double ms = std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - t0).count();
    std::string o; int n = 0; size_t p = s.find('\x1e');
    while (p != std::string::npos && n < 12) { size_t q = s.find('\x1e', p + 1); std::string c = s.substr(p + 1, q == std::string::npos ? q : q - p - 1); size_t a = c.find('\x1f'), b = c.find('\x1f', a + 1), d = c.find('\x1f', b + 1); int f = std::atoi(c.substr(b + 1, d - b - 1).c_str()); o += " | " + c.substr(0, a) + (f & 1 ? "*" : "") + (f & 4 ? "~" : "") + (f & 8 ? "<" + c.substr(a + 1, b - a - 1) + ">" : ""); p = q; n++; }
    std::printf("%s [%.1fms]%s\n", line, ms, o.c_str());
  }
  mk_destroy(e);
}
