// MediKeypad 変換エンジンの公開API（C）。Android(JNI) と iOS(Swift) の両方から使う。
// すべて同一スレッドから呼ぶこと。戻り値の文字列は次の呼び出しまで有効。
#ifndef MK_CORE_H
#define MK_CORE_H
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif

typedef struct mk_engine mk_engine;

enum mk_mode { MK_KANA = 0, MK_ROMAJI = 1, MK_ENGLISH = 2 };
enum mk_option {
  MK_OPT_MEDICAL = 0,   // 0: 一般語優先 1: 標準 2: 医学用語を強く優先
  MK_OPT_FUZZY = 1,     // 濁点・小書きの省略を許す
  MK_OPT_LEARN = 2,     // 学習する
  MK_OPT_PREDICT = 3    // 予測候補を出す
};
enum mk_cand_flag {
  MK_F_MEDICAL = 1, MK_F_HISTORY = 2, MK_F_PREDICTION = 4, MK_F_PARTIAL = 8, MK_F_USER = 16
};

mk_engine *mk_create(const char *dict_path, const char *user_dir);
mk_engine *mk_create_fd(int fd, int64_t offset, int64_t length, const char *user_dir);
void mk_destroy(mk_engine *);
void mk_set_option(mk_engine *, int option, int value);

// ユーザー辞書(slot 0)・追加辞書(slot 1..3) を読み込む。TSV: 読み<TAB>表記[<TAB>品詞]。戻り値は語数、失敗は-1
int mk_load_words(mk_engine *, int slot, const char *tsv_path);

void mk_set_mode(mk_engine *, int mode);
void mk_input(mk_engine *, const char *utf8);        // 1文字以上を追加
int mk_continues(mk_engine *, const char *utf8);     // 続けて入力するなら1。先に mk_commit_raw で区切るなら0（語の後の記号など）
void mk_replace_last(mk_engine *, const char *utf8); // トグル入力用: 末尾1文字を差し替え
int mk_modify_last(mk_engine *);                     // 小゛゜。変化したら1
int mk_backspace(mk_engine *);                       // 未確定文字を消したら1
void mk_move_range(mk_engine *, int delta);          // 変換範囲(文節)の伸縮
int mk_is_composing(mk_engine *);
void mk_clear(mk_engine *);

// 状態: 1件目 = 未確定文字列 US 変換範囲の文字数、2件目以降 = 候補(表記 US 消費文字数 US フラグ US 注釈)。区切りは RS(0x1e)
const char *mk_state(mk_engine *);
const char *mk_select(mk_engine *, int index);  // 候補を確定し、確定文字列を返す。残りは未確定のまま
const char *mk_commit_raw(mk_engine *);         // 未確定文字列をそのまま確定
const char *mk_undo(mk_engine *);               // 直前の確定を取り消す。削除すべき文字列を返す(なければ空)
int mk_forget(mk_engine *, int index);          // 学習から削除
void mk_set_before(mk_engine *, const char *utf8); // カーソルの前の文章（40文字ほど）。数字の打ち始めに渡すと、項目名に合う単位を候補に出す
void mk_reset_context(mk_engine *);             // カーソル移動時など、前後関係を忘れる
void mk_clear_history(mk_engine *);
int mk_save(mk_engine *);

#ifdef __cplusplus
}
#endif
#endif
