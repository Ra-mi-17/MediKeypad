import CryptoKit
import Foundation

/// 追加辞書 DMiME（GPL-2.0）を配布元から直接取得する。アプリには同梱しない
enum Dmime {
    static func download() async throws -> Int {
        let base = "https://github.com/c-colloid/DMiME/releases/latest/download/"
        func get(_ n: String) async throws -> Data {
            guard let (d, r) = try? await URLSession(configuration: .ephemeral).data(from: URL(string: base + n)!) else { throw Claude.Failure("通信できませんでした。接続を確認してください") }
            let c = (r as? HTTPURLResponse)?.statusCode ?? 0
            if c != 200 { throw Claude.Failure("ダウンロードに失敗しました（\(c)）") }
            return d
        }
        let manifest = String(decoding: try await get("dmime-manifest.json"), as: UTF8.self).lowercased(), data = try await get("DMiME.tsv")
        guard manifest.contains(SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()) else { throw Claude.Failure("ファイルの検証に失敗しました") }
        try data.write(to: Store.addonURL, options: .atomic)
        return String(decoding: data, as: UTF8.self).split(separator: "\n").filter { !$0.hasPrefix("#") }.count
    }
}
