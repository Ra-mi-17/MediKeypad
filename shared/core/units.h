// 数値の前にある項目名（体重、SpO2 など）から、続く単位を選ぶ。
// 検査項目の単位は、名古屋医療センターと浜松医科大学医学部附属病院が公開している検査の一覧と照らし合わせた。
// 載っていないもの（バイタル、血液ガス、呼吸器の設定など）は一般的な書き方による。
// 範囲は単位を出すかどうかの目安で、正常・異常の判定ではない。
#pragma once
#include <algorithm>
#include <cstdlib>
#include <string>
#include <string_view>
#include <vector>
#include "kana.h"

namespace mk {

inline bool isLower(char32_t c) { return c >= 'a' && c <= 'z'; }
inline bool isAsciiAlpha(char32_t c) { return isLower(c) || (c >= 'A' && c <= 'Z'); }
inline bool isDigit(char32_t c) { return c >= '0' && c <= '9'; }
inline bool isKana(char32_t c) { return (c >= 0x3041 && c <= 0x3096) || c == U'ー'; }

struct UnitRule { const char *names; double lo, hi; const char *units; };   // 名前と単位は | 区切り。先に書いた単位を先に出す

inline const UnitRule kUnitRules[] = {
  {"血圧|BP|収縮期|拡張期|SBP|DBP|MAP|平均動脈圧", 10, 300, "mmHg"},   // この行だけ 120/80 の形も受ける
  {"体温|BT|KT|熱|発熱|腋窩温|直腸温|深部体温", 25, 45, "℃|度"},
  {"脈拍|脈拍数|脈|心拍|心拍数|HR|PR", 15, 350, "/min|回/分|bpm"},
  {"呼吸数|RR", 2, 100, "/min|回/分"},
  {"SpO2|SaO2|SvO2|ScvO2|酸素飽和度|サチュレーション|サット", 20, 100, "%"},
  {"FiO2", 21, 100, "%"}, {"酸素|O2", 0.1, 60, "L/min|L"},
  {"体重|BW", 0.3, 300, "kg"}, {"体重|BW|出生体重", 301, 6500, "g"}, {"身長|BH", 20, 250, "cm"}, {"BMI", 8, 80, "kg/m²"}, {"腹囲|頭囲|胸囲", 10, 200, "cm"},
  {"年齢", 0, 130, "歳"},
  {"尿量|飲水量|水分量|UO", 1, 20000, "mL|mL/day|mL/h"}, {"出血量|排液量|ドレーン|輸液量|輸血量", 1, 20000, "mL"},
  {"眼圧|IOP|ICP|頭蓋内圧", 1, 80, "mmHg"}, {"CVP|中心静脈圧", 1, 40, "mmHg|cmH₂O"}, {"PEEP", 1, 30, "cmH₂O"},
  {"EF|LVEF|駆出率", 5, 90, "%"},
  // 血算
  {"白血球|白血球数|WBC", 100, 1000000, "/μL"}, {"白血球|白血球数|WBC", 0.1, 99.9, "×10³/μL"},
  {"赤血球|赤血球数|RBC", 50, 900, "万/μL|×10⁴/μL"}, {"赤血球|赤血球数|RBC", 0.5, 9.9, "×10⁶/μL"},
  {"ヘモグロビン|Hb|Hgb", 1, 25, "g/dL"}, {"ヘマトクリット|Ht|Hct", 5, 75, "%"}, {"Ht", 100, 250, "cm"}, {"MCV", 40, 150, "fL"},
  {"血小板|血小板数|PLT", 0.1, 99.9, "万/μL|×10⁴/μL"}, {"血小板|血小板数|PLT", 100, 3000, "×10³/μL"}, {"血小板|血小板数|PLT", 3001, 3000000, "/μL"},
  {"好中球|リンパ球|好酸球|好塩基球|単球|Neut|Lym|Eos|網赤血球", 0, 100, "%"},
  // 凝固
  {"PT", 5, 200, "秒|%"}, {"APTT", 10, 300, "秒"}, {"フィブリノゲン|フィブリノーゲン|Fib|Fbg", 10, 1500, "mg/dL"}, {"FDP|Dダイマー|D-ダイマー|D-dimer|Dimer", 0.1, 1000, "μg/mL"},
  // 生化学
  {"AST|GOT|ALT|GPT|LDH|LD|ALP|γ-GTP|γ-GT|γGTP|GGT|CK|CPK|CK-MB|AMY|アミラーゼ|リパーゼ|ChE|コリンエステラーゼ", 1, 200000, "U/L"},
  {"ビリルビン|総ビリルビン|T-Bil|D-Bil|Bil", 0.1, 60, "mg/dL"},
  {"TP|総蛋白|総タンパク|Alb|アルブミン", 0.5, 15, "g/dL"},
  {"BUN|UN|尿素窒素", 1, 400, "mg/dL"}, {"クレアチニン|Cr|Cre", 0.1, 40, "mg/dL"}, {"eGFR", 1, 200, "mL/min/1.73m²"}, {"CCr|クレアチニンクリアランス", 1, 250, "mL/min"}, {"尿酸|UA", 0.5, 40, "mg/dL"},
  {"Na|ナトリウム", 90, 200, "mEq/L|mmol/L"}, {"K|カリウム", 1, 12, "mEq/L|mmol/L"}, {"Cl|クロール", 50, 160, "mEq/L|mmol/L"},
  {"Ca|カルシウム|補正Ca", 3, 25, "mg/dL"}, {"IP|リン|無機リン|Mg|マグネシウム", 0.3, 20, "mg/dL"}, {"Fe|血清鉄|亜鉛|Zn|TIBC|NH3|アンモニア", 1, 1000, "μg/dL"}, {"フェリチン", 1, 100000, "ng/mL"},
  {"血糖|血糖値|BS|FBS|Glu|グルコース", 5, 2000, "mg/dL"}, {"HbA1c|A1c", 3, 20, "%"},
  {"総コレステロール|TC|T-Cho|LDL|LDL-C|HDL|HDL-C|TG|中性脂肪", 5, 10000, "mg/dL"},
  {"CRP", 0, 60, "mg/dL"}, {"プロカルシトニン|PCT", 0, 1000, "ng/mL"}, {"BNP|NT-proBNP", 1, 100000, "pg/mL"}, {"トロポニンI|トロポニンT|TnI|TnT", 0, 100000, "pg/mL|ng/mL"},
  {"IgG|IgA|IgM|C3|C4", 1, 20000, "mg/dL"}, {"KL-6", 10, 50000, "U/mL"}, {"βDグルカン|β-D-グルカン", 1, 5000, "pg/mL"},
  {"TSH", 0, 1000, "μIU/mL"}, {"FT3", 0.1, 50, "pg/mL"}, {"FT4", 0.1, 20, "ng/dL"},
  {"CEA|AFP|PSA", 0, 1000000, "ng/mL"}, {"CA19-9|CA125|CA15-3", 0, 1000000, "U/mL"},
  {"血沈|赤沈|ESR", 1, 200, "mm/h"}, {"浸透圧|血漿浸透圧|尿浸透圧", 40, 1400, "mOsm/kg"},
  // 血液ガス
  {"PaO2|PaCO2|pO2|pCO2|PvCO2|ETCO2|EtCO2", 5, 700, "Torr|mmHg"}, {"HCO3", 2, 60, "mEq/L|mmol/L"}, {"乳酸|乳酸値|Lac", 0.1, 30, "mmol/L|mg/dL"},
};

struct ItemUnits { bool item = false; std::vector<std::string> units; };

inline std::vector<std::string> splitBar(std::string_view s) {
  std::vector<std::string> v(1);
  for (char c : s) { if (c == '|') v.emplace_back(); else v.back() += c; }
  return v;
}

/// 比べるための形: 全角英数は半角に、下付きの数字は普通の数字に、英字は小文字に
inline std::u32string itemForm(std::string_view s) {
  std::u32string o;
  for (char32_t c : toU32(s)) {
    if (c >= 0xff01 && c <= 0xff5e) c -= 0xfee0; else if (c == 0x3000) c = ' '; else if (c >= 0x2080 && c <= 0x2089) c = '0' + (c - 0x2080);
    else if (c == U'⁺' || c == U'⁻') continue;
    if (c >= 'A' && c <= 'Z') c += 32;
    o += c;
  }
  return o;
}

/// before: 数値の直前までの文章、value: 数値（120/80 も可）
inline ItemUnits unitsFor(std::string_view before, const std::string &value) {
  static const std::vector<std::pair<std::u32string, const UnitRule *>> names = [] {
    std::vector<std::pair<std::u32string, const UnitRule *>> v;
    for (const UnitRule &r : kUnitRules) for (auto &n : splitBar(r.names)) v.push_back({itemForm(n), &r});
    std::stable_sort(v.begin(), v.end(), [](auto &a, auto &b) { return a.first.size() > b.first.size(); });   // 長い名前を優先（PaO2 と O2）
    return v;
  }();
  static const std::vector<std::u32string> joints = {U"およそ", U"では", U"値", U"は", U"が", U"も", U"で", U"約", U" ", U"\t", U":", U"=", U"(", U"[", U"、", U",", U"→", U"「", U"【", U"】"};
  ItemUnits o;
  std::u32string t = itemForm(before);
  auto alnum = [](char32_t c) { return isDigit(c) || isAsciiAlpha(c); };
  auto kanji = [](char32_t c) { return c >= 0x3400 && c <= 0x9fff; };
  std::vector<const UnitRule *> rules;
  for (int i = 0; i < 12 && !t.empty() && rules.empty(); i++) {
    size_t len = 0;
    for (auto &[n, r] : names) {
      if (len && n.size() != len) break;
      if (t.size() < n.size() || t.compare(t.size() - n.size(), n.size(), n) != 0) continue;
      if (t.size() > n.size()) {   // 語の途中は除く（静脈 の 脈、低酸素 の 酸素、task の K）
        const char32_t p = t[t.size() - n.size() - 1];
        if (alnum(n[0]) ? alnum(p) || p == '-' : kanji(p) && (n.size() == 1 || n == U"酸素" || n == U"リン")) continue;
        if (n == U"リン" && (isKana(p) || (p >= 0x30a1 && p <= 0x30fa))) continue;   // インスリン、ヘパリン
      }
      len = n.size(); rules.push_back(r);
    }
    if (!rules.empty()) break;
    bool cut = false;
    for (auto &j : joints) if (t.size() >= j.size() && t.compare(t.size() - j.size(), j.size(), j) == 0) { t.resize(t.size() - j.size()); cut = true; break; }
    if (!cut) break;
  }
  if (rules.empty()) return o;
  o.item = true;
  std::string v; for (char c : value) if (c != ',') v += c;
  const size_t sl = v.find('/');
  char *end = nullptr;
  const double x = std::strtod(v.c_str(), &end);
  if (v.empty() || !isDigit(static_cast<unsigned char>(v[0]))) return o;
  if (sl != std::string::npos ? end != v.c_str() + sl : *end) return o;
  for (const UnitRule *r : rules) {
    if (sl != std::string::npos && r != &kUnitRules[0]) continue;
    if (sl == std::string::npos && (x < r->lo || x > r->hi)) continue;
    for (auto &u : splitBar(r->units)) if (std::find(o.units.begin(), o.units.end(), u) == o.units.end()) o.units.push_back(u);
  }
  return o;
}

/// 血圧らしい値か（日付の 12/25 や、上下が逆の値を除く）
inline bool bloodPressure(const std::string &a) {
  const size_t sl = a.find('/');
  if (sl == std::string::npos || sl < 2 || sl > 3 || a.size() - sl - 1 < 2 || a.size() - sl - 1 > 3 || a.find_first_not_of("0123456789/") != std::string::npos || a.find('/', sl + 1) != std::string::npos) return false;
  const int hi = std::atoi(a.c_str()), lo = std::atoi(a.c_str() + sl + 1);
  return hi >= 40 && hi <= 300 && lo >= 10 && lo <= 200 && hi > lo;
}

}  // namespace mk
