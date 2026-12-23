// 変換エンジンのテスト: core_test <辞書> <cases.tsv> <書き込み可能フォルダ>
#include <algorithm>
#include <chrono>
#include <cstdio>
#include <fstream>
#include <string>
#include <vector>
#include "../core/mk_core.h"

static int failures = 0;
#define CHECK(c) do { if (!(c)) { failures++; std::printf("NG %s:%d %s\n", __FILE__, __LINE__, #c); } } while (0)

struct State { std::string text; int range = 0; struct C { std::string s; int n, f; std::string note; }; std::vector<C> c;
  int find(const std::string &s) const { for (size_t i = 0; i < c.size(); i++) if (c[i].s == s) return static_cast<int>(i); return -1; } };
static std::vector<std::string> split(const std::string &s, char d) { std::vector<std::string> v(1); for (char x : s) { if (x == d) v.emplace_back(); else v.back() += x; } return v; }
static State state(mk_engine *e) {
  State r; auto rec = split(mk_state(e), '\x1e'); auto h = split(rec[0], '\x1f'); r.text = h[0]; r.range = std::stoi(h[1]);
  for (size_t i = 1; i < rec.size(); i++) { auto f = split(rec[i], '\x1f'); r.c.push_back({f[0], std::stoi(f[1]), std::stoi(f[2]), f[3]}); }
  return r;
}
static State type(mk_engine *e, const char *s, int mode = MK_KANA) { mk_clear(e); mk_reset_context(e); mk_set_mode(e, mode); for (const char *p = s; *p;) { int n = (*p & 0x80) == 0 ? 1 : (*p & 0xe0) == 0xc0 ? 2 : (*p & 0xf0) == 0xe0 ? 3 : 4; mk_input(e, std::string(p, n).c_str()); p += n; } return state(e); }

int main(int argc, char **argv) {
  if (argc < 4) return 2;
  const std::string dir = argv[3];
  std::remove((dir + "/history.tsv").c_str());
  mk_engine *e = mk_create(argv[1], dir.c_str());
  if (!e) { std::puts("辞書を開けません"); return 1; }

  // 変換精度
  mk_set_option(e, MK_OPT_LEARN, 0);
  std::ifstream f(argv[2]); std::string l; int total = 0, top1 = 0, top5 = 0; double worst = 0;
  while (std::getline(f, l)) {
    if (!l.empty() && l.back() == '\r') l.pop_back();
    if (l.empty() || l[0] == '#') continue;
    auto c = split(l, '\t'); total++;
    mk_clear(e); mk_reset_context(e); mk_set_mode(e, MK_KANA);
    mk_input(e, c[0].c_str());
    auto t0 = std::chrono::steady_clock::now(); mk_state(e);
    worst = std::max(worst, std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - t0).count());
    auto s = state(e); int p = s.find(c[1]);
    top1 += p == 0; top5 += p >= 0 && p < 5;
    if (p != 0) std::printf("  第1候補でない: %s 期待=%s 実際=%s (%d番目)\n", c[0].c_str(), c[1].c_str(), s.c.empty() ? "" : s.c[0].s.c_str(), p + 1);
  }
  std::printf("変換 %d件: 第1候補 %d, 5位以内 %d, 最長 %.1fms\n", total, top1, top5, worst);
  CHECK(top1 * 100 >= total * 90); CHECK(top5 * 100 >= total * 96);

  // ローマ字
  CHECK(type(e, "kyouha", MK_ROMAJI).text == "きょうは");
  CHECK(type(e, "shinkinkousoku", MK_ROMAJI).c[0].s == "心筋梗塞");
  CHECK(type(e, "gakkou", MK_ROMAJI).text == "がっこう");
  CHECK(type(e, "kon'ya", MK_ROMAJI).text == "こんや");
  CHECK(type(e, "ra-men", MK_ROMAJI).c[0].s == "ラーメン");
  CHECK(type(e, "tyoukaku", MK_ROMAJI).text == "ちょうかく");
  { auto s = type(e, "copd", MK_ROMAJI); int p = s.find("慢性閉塞性肺疾患"); CHECK(p == 0); CHECK(s.find("COPD") >= 0); }
  CHECK(type(e, "dm", MK_ROMAJI).find("糖尿病") >= 0);
  // 略語・英語
  CHECK(type(e, "dm", MK_ENGLISH).c[1].s == "糖尿病");
  CHECK(type(e, "pneumo", MK_ENGLISH).find("pneumonia") >= 0);
  CHECK(type(e, "hypertention", MK_ENGLISH).c[1].s == "hypertension");
  CHECK(type(e, "Diab", MK_ENGLISH).find("Diabetes") >= 0);
  // 予測・あいまい・特殊変換
  CHECK(type(e, "しんきんこ").find("心筋梗塞") <= 2);
  CHECK(type(e, "しんきんこうそく").find("ｼﾝｷﾝｺｳｿｸ") >= 0);
  CHECK(type(e, "ひようせいはいえん").c.size() > 3);
  { int p = type(e, "たいちようえん").find("大腸炎"); CHECK(p >= 0 && p < 3); }  // 濁点・小書きなし
  CHECK(type(e, "12*3=").c[0].s == "36");
  CHECK(type(e, "(1.5+2)/7=").c[0].s == "0.5");
  CHECK(type(e, "120/80").find("血圧120/80mmHg") >= 0);
  CHECK(type(e, "12345").find("12,345") >= 0);
  CHECK(type(e, "12345").find("一万二千三百四十五") >= 0);
  CHECK(type(e, "36.5").find("36.5℃") >= 0);
  CHECK(type(e, "みぎ").find("→") >= 0);
  // 数の読み
  for (auto &[k, v] : std::vector<std::pair<const char *, const char *>>{{"にじゅうさん", "23"}, {"ひゃくにじゅうさん", "123"}, {"さんじゅうななてんご", "37.5"}, {"さんじゅうはちど", "38度"}, {"ろくじゅうごさい", "65歳"}, {"せんきゅうひゃくきゅうじゅうはちねん", "1998年"}, {"にまんさんぜんごひゃくえん", "23500円"}, {"さんびゃくろくじゅうごにち", "365日"}})
    CHECK(type(e, k).c[0].s == v);
  for (auto &[k, v] : std::vector<std::pair<const char *, const char *>>{{"いち", "1"}, {"いち", "一"}, {"さん", "3"}, {"さん", "三"}, {"じゅう", "10"}, {"にじゅう", "20"}, {"じゅっぷん", "10分"}, {"いっかげつ", "1か月"}, {"ごかい", "5回"}, {"ろっかい", "6回"}, {"はっぴゃくみりりっとる", "800mL"}, {"いちまん", "10000"}, {"しがつ", "4月"}, {"にほん", "2本"}})
    { int p = type(e, k).find(v); CHECK(p >= 0 && p <= 3); }
  for (const char *k : {"し", "く", "いっ", "じゅうじゅう", "ごご", "せん"}) for (auto &c : type(e, k).c) CHECK(c.s.empty() || c.s[0] < '0' || c.s[0] > '9');
  CHECK(type(e, "にほん").c[0].s == "日本"); CHECK(type(e, "ごかい").c[0].s == "誤解"); CHECK(type(e, "に").c[0].s == "に");
  CHECK(type(e, "きょう").c.size() > 10);

  // 編集: 小゛゜、削除、差し替え、文節の伸縮
  type(e, "は"); mk_modify_last(e); CHECK(state(e).text == "ば"); mk_modify_last(e); CHECK(state(e).text == "ぱ"); mk_modify_last(e); CHECK(state(e).text == "は");
  mk_replace_last(e, "ひ"); CHECK(state(e).text == "ひ"); CHECK(mk_backspace(e)); CHECK(!mk_backspace(e)); CHECK(!mk_is_composing(e));
  type(e, "しんきんこうそくのうたがい"); for (int i = 0; i < 5; i++) mk_move_range(e, -1);
  { auto s = state(e); CHECK(s.range == 8); CHECK(s.c[0].s == "心筋梗塞"); CHECK(s.c[0].n == 8); CHECK(std::string(mk_select(e, 0)) == "心筋梗塞"); CHECK(state(e).text == "のうたがい"); }
  // 確定の取り消し
  CHECK(std::string(mk_undo(e)) == "心筋梗塞"); CHECK(state(e).text == "しんきんこうそくのうたがい");
  type(e, "かn", MK_ROMAJI); CHECK(std::string(mk_commit_raw(e)) == "かん");

  // 学習: 選んだ語が次から先頭に来て、再起動後も残る
  mk_set_option(e, MK_OPT_LEARN, 1);
  { auto s = type(e, "かんせん"); CHECK(s.c[0].s != "幹線"); mk_select(e, s.find("幹線")); CHECK(type(e, "かんせん").c[0].s == "幹線"); }
  { auto s = type(e, "しんきんこうそくをはっしょうした"); std::string t = s.c[0].s; mk_select(e, 0); CHECK(type(e, "しんきん").find(t) >= 0); }
  type(e, "きょうつう"); mk_select(e, state(e).find("胸痛")); mk_input(e, "あり"); mk_select(e, 0);
  type(e, "きょうつう"); mk_select(e, state(e).find("胸痛")); { auto s = state(e); CHECK(s.text.empty()); CHECK(!s.c.empty() && (s.c[0].f & MK_F_HISTORY)); }
  CHECK(mk_save(e)); mk_destroy(e);
  e = mk_create(argv[1], dir.c_str());
  CHECK(type(e, "かんせん").c[0].s == "幹線");
  CHECK(mk_forget(e, 0)); CHECK(type(e, "かんせん").c[0].s != "幹線");
  // ユーザー辞書
  { std::ofstream u(dir + "/user.tsv", std::ios::binary); u << "とうきょうびょういん\t当院\nおせわ\tいつもお世話になっております。\t短縮よみ\n"; }
  CHECK(mk_load_words(e, 0, (dir + "/user.tsv").c_str()) == 2);
  CHECK(type(e, "おせわ").c[0].s == "いつもお世話になっております。");
  CHECK(type(e, "とうきょうびょういんにしょうかい").c[0].s == "当院に紹介");
  CHECK(mk_load_words(e, 0, (dir + "/none.tsv").c_str()) == -1);
  mk_clear_history(e);
  // でたらめな入力でも落ちない
  { const char *parts[] = {"あ", "ん", "っ", "ー", "゛", "漢", "😀", "a", "Z", "1", ".", "/", "(", "、", "ゃ", "=", " "}; unsigned r = 7;
    for (int m = 0; m < 3; m++) for (int i = 0; i < 1500; i++) { r = r * 1103515245u + 12345u; unsigned k = (r >> 16); if (i % 40 == 0) { mk_clear(e); mk_set_mode(e, m); }
      switch (k % 12) { case 0: mk_backspace(e); break; case 1: mk_modify_last(e); break; case 2: mk_move_range(e, -1); break; case 3: mk_select(e, k % 9); break; case 4: mk_undo(e); break; default: mk_input(e, parts[(k >> 4) % 17]); }
      auto s = state(e); (void)s; } }
  // 記号と数字も入力中になり、候補が出る。打った文字列は、区切りの位置によらずそのまま残る
  { struct K { int mode; std::vector<const char *> keys; const char *want; };   // want: 確定した部分は | で区切る
    const K ks[] = {{MK_ENGLISH, {"B", "1", "2"}, "B12"}, {MK_ENGLISH, {"H", "b", "A", "1", "c"}, "HbA1c"}, {MK_ENGLISH, {"c", "o", "v", "i", "d", "-", "1", "9"}, "covid-19"}, {MK_ENGLISH, {"d", "o", "n", "'", "t"}, "don't"},
      {MK_ENGLISH, {"o", "k", ",", "g", "o"}, "ok|,|go"}, {MK_ENGLISH, {"(", "a", ")"}, "(|a|)"}, {MK_ENGLISH, {"1", "2", "0", "/", "8", "0", "mmHg"}, "120/80mmHg"}, {MK_ENGLISH, {"1", "2", ",", "a"}, "12,|a"}, {MK_ENGLISH, {"-", "5"}, "-5"}, {MK_ENGLISH, {"!", "!"}, "!!"},
      {MK_ENGLISH, {"a", ".", "b"}, "a|.|b"}, {MK_KANA, {"（", "あ", "）"}, "（|あ）"}, {MK_KANA, {"。", "は"}, "。|は"}, {MK_KANA, {"1", "2", "0", "mg/dL"}, "120mg/dL"}, {MK_KANA, {"3", "回", "の"}, "3回|の"}, {MK_KANA, {"3", "×", "4", "="}, "3×4="}, {MK_KANA, {"(", "1", "+", "2", ")", "="}, "(1+2)="},
      {MK_KANA, {"ね", "つ", "3", "8", ".", "5", "℃"}, "ねつ38.5|℃"}, {MK_KANA, {"3", "か", "い"}, "3かい"}, {MK_ROMAJI, {"r", "a", "-", "m", "e", "n", "。"}, "らーめん。"}};
    for (auto &k : ks) { mk_clear(e); mk_reset_context(e); mk_set_mode(e, k.mode); std::string got;
      for (auto c : k.keys) { if (mk_is_composing(e) && !mk_continues(e, c)) got += std::string(mk_commit_raw(e)) + "|"; mk_input(e, c); auto s = state(e); CHECK(mk_is_composing(e)); CHECK(!s.c.empty()); }
      got += state(e).text; if (got != k.want) { failures++; std::printf("NG 区切り: %s 期待=%s\n", got.c_str(), k.want); } } }
  CHECK(type(e, "(", MK_ENGLISH).c[0].s == "("); CHECK(type(e, "(", MK_ENGLISH).c[1].s == "()"); CHECK(type(e, "（").c[0].s == "（"); CHECK(type(e, "、").c[0].s == "、");
  CHECK(type(e, "1234", MK_ENGLISH).find("1,234") > 0); CHECK(type(e, "120mg/dL").c[0].s == "120mg/dL"); CHECK(type(e, "120mg/dL").find("120myasthenia gravis/dL") < 0);
  CHECK(type(e, "covid-19", MK_ENGLISH).find("COVID-19") > 0);
  // 単位: カーソルの前の項目名と値の大きさで選ぶ。want が空なら、単位を付けた候補が出ないこと
  { struct U { int mode; const char *before, *num, *want; };
    const U us[] = {{MK_KANA, "体重", "60", "60kg"}, {MK_KANA, "体重は", "60.5", "60.5kg"}, {MK_KANA, "出生体重：", "2980", "2980g"}, {MK_KANA, "身長 ", "170", "170cm"}, {MK_KANA, "SpO₂ ", "98", "98%"}, {MK_ENGLISH, "SpO2 ", "98", "98%"}, {MK_ENGLISH, "HR ", "72", "72/min"}, {MK_KANA, "脈拍　", "72", "72/min"},
      {MK_KANA, "血圧は", "120/80", "120/80mmHg"}, {MK_ENGLISH, "BP: ", "120/80", "120/80mmHg"}, {MK_KANA, "", "120/80", "120/80mmHg"}, {MK_KANA, "体温", "36.5", "36.5℃"}, {MK_KANA, "", "36.5", "36.5℃"}, {MK_KANA, "体温", "38", "38℃"}, {MK_KANA, "WBC ", "8600", "8600/μL"}, {MK_KANA, "WBC ", "8.6", "8.6×10³/μL"}, {MK_KANA, "血小板", "25.3", "25.3万/μL"},
      {MK_KANA, "HbA1c ", "6.5", "6.5%"}, {MK_KANA, "ＣＲＰ　", "0.14", "0.14mg/dL"}, {MK_KANA, "K ", "4.2", "4.2mEq/L"}, {MK_KANA, "PaO2 ", "80", "80Torr"}, {MK_KANA, "血圧120/80、脈拍", "60", "60/min"}, {MK_KANA, "BMI ", "36.5", "36.5kg/m²"},
      {MK_KANA, "", "12/25", ""}, {MK_KANA, "", "80/120", ""}, {MK_KANA, "", "60", ""}, {MK_KANA, "体重減少", "5", ""}, {MK_KANA, "静脈", "60", ""}, {MK_KANA, "インスリン", "4", ""}, {MK_KANA, "SpO2 ", "9", ""}, {MK_ENGLISH, "task ", "4", ""}, {MK_KANA, "体重60kg。", "5", ""}, {MK_KANA, "体重", "12/25", ""}};
    const std::vector<std::string> marks = {"kg", "g", "cm", "%", "/min", "mmHg", "℃", "/μL", "mg/dL", "mEq/L", "Torr", "U/L"};
    for (auto &u : us) { type(e, "", u.mode); mk_set_before(e, u.before); for (const char *p = u.num; *p; p++) mk_input(e, std::string(1, *p).c_str()); auto s = state(e); const std::string n = u.num;
      if (*u.want) { if (s.c[0].s != n || s.c[1].s != u.want) { failures++; std::printf("NG 単位: %s%s 期待=%s 実際=%s\n", u.before, u.num, u.want, s.c[1].s.c_str()); } }
      else for (auto &m : marks) if (s.find(n + m) >= 0) { failures++; std::printf("NG 単位: %s%s に %s が出る\n", u.before, u.num, (n + m).c_str()); } } }
  // 確定した直後の予測、続けて打った場合、取り消し、反映の遅れ
  mk_set_option(e, MK_OPT_LEARN, 0);
  type(e, "たいじゅう"); mk_select(e, state(e).find("体重")); mk_input(e, "6"); mk_input(e, "0"); CHECK(state(e).c[1].s == "60kg"); mk_select(e, 0); CHECK(state(e).c[0].s == "kg");
  mk_undo(e); CHECK(state(e).c[1].s == "60kg");
  mk_set_before(e, "古い文章"); CHECK(state(e).c[1].s == "60kg");
  { int p = type(e, "たいじゅう60").find("体重60kg"); CHECK(p >= 0 && p <= 3); } { int p = type(e, "けつあつ120/80").find("血圧120/80mmHg"); CHECK(p >= 0 && p <= 3); } { int p = type(e, "ねつ38.5").find("熱38.5℃"); CHECK(p >= 0 && p <= 3); }
  type(e, ""); mk_set_before(e, "SpO2 "); mk_input(e, "9"); mk_input(e, "8"); mk_commit_raw(e); CHECK(state(e).c[0].s == "%");
  type(e, "120"); mk_select(e, 0); CHECK(state(e).c[0].s == "mg");
  type(e, ""); mk_input(e, "SpO2"); mk_commit_raw(e); CHECK(state(e).find("錠") < 0);
  mk_destroy(e);
  std::printf(failures ? "失敗 %d件\n" : "すべて成功\n", failures);
  return failures != 0;
}
