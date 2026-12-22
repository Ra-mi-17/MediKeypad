// 文字コード・かな・ローマ字まわり
#pragma once
#include <string>
#include <string_view>
#include <vector>

namespace mk {

std::u32string toU32(std::string_view s);
std::string toU8(std::u32string_view s);
void appendU8(std::string &out, char32_t c);

std::u32string toKatakana(std::u32string_view s);
std::u32string toHiragana(std::u32string_view s);
std::u32string toHalfKatakana(std::u32string_view s);
std::u32string toFullWidth(std::u32string_view s);

// 辞書キー(1バイト/文字)。表せない文字は 0
unsigned char keyByte(char32_t c);
std::string toKey(std::u32string_view s);
std::u32string keyToKana(std::string_view key);
// 濁点・小書きを省略した入力とみなして許す代替キー
const std::vector<unsigned char> &fuzzyAlternatives(unsigned char b);

char32_t nextVariant(char32_t c);  // 小゛゜キー

struct RomajiResult { std::u32string kana; std::string rest; };
// pending(末尾の未変換英字) + c を解釈する。変換が起きれば true
bool romajiStep(const std::string &pending, char c, RomajiResult &out);

}  // namespace mk
