import Foundation

struct Candidate { let index: Int; let text: String; let consumed: Int; let flags: Int; let note: String
    var medical: Bool { flags & 1 != 0 } }
struct EngineState { var text = ""; var range = 0; var candidates: [Candidate] = [] }
enum InputMode: Int32 { case kana = 0, romaji, english }

/// shared/core の C API を包む
final class Engine {
    static let medical: Int32 = 0, fuzzy: Int32 = 1, learn: Int32 = 2, predict: Int32 = 3
    private let h: OpaquePointer

    init?() {
        guard let dic = Bundle.main.path(forResource: "medikeypad", ofType: "dic") else { return nil }
        // 学習データは拡張機能自身の領域に置く（フルアクセスなしでも保存できる）
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("learning")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        guard let p = mk_create(dic, dir.path) else { return nil }
        h = p
    }
    deinit { mk_destroy(h) }

    func set(_ o: Int32, _ v: Int) { mk_set_option(h, o, Int32(v)) }
    @discardableResult func load(_ slot: Int32, _ url: URL?) -> Int { Int(mk_load_words(h, slot, url?.path ?? "")) }
    func mode(_ m: InputMode) { mk_set_mode(h, m.rawValue) }
    func input(_ s: String) { mk_input(h, s) }
    /// 続けて入力するなら true。先に確定して区切るなら false
    func continues(_ s: String) -> Bool { mk_continues(h, s) != 0 }
    func replaceLast(_ s: String) { mk_replace_last(h, s) }
    func modifyLast() -> Bool { mk_modify_last(h) != 0 }
    @discardableResult func backspace() -> Bool { mk_backspace(h) != 0 }
    func moveRange(_ d: Int) { mk_move_range(h, Int32(d)) }
    var composing: Bool { mk_is_composing(h) != 0 }
    func clear() { mk_clear(h) }
    func select(_ i: Int) -> String { String(cString: mk_select(h, Int32(i))) }
    func commitRaw() -> String { String(cString: mk_commit_raw(h)) }
    func undo() -> String { String(cString: mk_undo(h)) }
    func forget(_ i: Int) -> Bool { mk_forget(h, Int32(i)) != 0 }
    /// カーソルの前の文章。数字の打ち始めに渡すと、項目名（体重など）に合う単位が候補に出る
    func setBefore(_ s: String) { mk_set_before(h, s) }
    func resetContext() { mk_reset_context(h) }
    func clearHistory() { mk_clear_history(h) }
    func save() { mk_save(h) }
    var state: EngineState {
        let rec = String(cString: mk_state(h)).components(separatedBy: "\u{1e}")
        let head = rec[0].components(separatedBy: "\u{1f}")
        return EngineState(text: head[0], range: Int(head[1]) ?? 0, candidates: rec.dropFirst().enumerated().map { i, r in
            let f = r.components(separatedBy: "\u{1f}")
            return Candidate(index: i, text: f[0], consumed: Int(f[1]) ?? 0, flags: Int(f[2]) ?? 0, note: f[3])
        })
    }
}
