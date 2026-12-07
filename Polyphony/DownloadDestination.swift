import Foundation

/// ダウンロードの保存先ディレクトリと、保存に使うファイル名を決める。
enum DownloadDestination {
    static let fallbackFilename = "download.html"

    /// APFS のファイル名長（255 バイト）に収まるよう、余裕を持たせる。
    private static let maximumFilenameBytes = 200

    #if os(macOS)
    /// 既定の保存先。サンドボックス外なのでユーザーの Downloads を返す。
    static func defaultDirectory(fileManager: FileManager = .default) -> URL {
        if let downloads = fileManager.urls(for: .downloadsDirectory, in: .userDomainMask).first {
            return downloads
        }
        return URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
            .appendingPathComponent("Downloads", isDirectory: true)
    }
    #endif

    /// サイトが提案したファイル名を、保存に使える名前に整える。
    ///
    /// - 空・空白のみは `download.html`
    /// - パス区切り（`/`、`\`）と `:` は `_` にする
    /// - 制御文字を除去し、前後の空白と `.` を落とす
    /// - 長すぎる名前は拡張子を残して切り詰める
    static func sanitizedFilename(_ suggestedFilename: String) -> String {
        var name = suggestedFilename.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return fallbackFilename }

        let forbiddenScalars: Set<UnicodeScalar> = ["/", "\\", ":"]
        let replacement: UnicodeScalar = "_"
        name = String(String.UnicodeScalarView(
            name.unicodeScalars.map { forbiddenScalars.contains($0) ? replacement : $0 }
        ))
        name = String(String.UnicodeScalarView(
            name.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }
        ))
        name = name.trimmingCharacters(in: CharacterSet(charactersIn: " ."))
        guard !name.isEmpty, name != ".", name != ".." else { return fallbackFilename }

        return truncating(name, toUTF8Bytes: maximumFilenameBytes)
    }

    /// 既存ファイルと予約済みパスを避け、`name-1.ext`、`name-2.ext` の順で空き名を返す。
    static func uniqueFileURL(
        in directory: URL,
        filename: String,
        reservedPaths: Set<String> = [],
        fileManager: FileManager = .default
    ) -> URL {
        let path = filename as NSString
        let fileExtension = path.pathExtension
        let base = path.deletingPathExtension
        let suffix = fileExtension.isEmpty ? "" : "." + fileExtension

        var index = 0
        while true {
            let candidate = index == 0 ? filename : "\(base)-\(index)\(suffix)"
            let url = directory.appendingPathComponent(candidate, isDirectory: false)
            if !reservedPaths.contains(url.path),
               !fileManager.fileExists(atPath: url.path) {
                return url
            }
            index += 1
        }
    }

    private static func truncating(_ name: String, toUTF8Bytes limit: Int) -> String {
        guard name.utf8.count > limit else { return name }

        let path = name as NSString
        let fileExtension = path.pathExtension
        let base = path.deletingPathExtension
        let suffix = fileExtension.isEmpty ? "" : "." + fileExtension
        guard suffix.utf8.count < limit else { return fallbackFilename }

        var truncated = base
        while !truncated.isEmpty, (truncated + suffix).utf8.count > limit {
            truncated.removeLast()
        }

        let result = truncated + suffix
        guard !result.isEmpty, result != ".", result != ".." else { return fallbackFilename }
        return result
    }
}
