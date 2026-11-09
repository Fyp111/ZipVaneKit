import Foundation
import ZipVaneCore

/// 压缩包库中的一项。顶层类型（不嵌在 `@MainActor` 类里），因此不带 actor
/// 隔离，可以自由跨并发域传递。
public struct ArchiveItem: Identifiable, Hashable, Sendable {

    public let url: URL
    public let name: String
    public let size: Int64
    public let modified: Date
    public let format: ArchiveFormat?

    public init(url: URL, name: String, size: Int64, modified: Date, format: ArchiveFormat?) {
        self.url = url
        self.name = name
        self.size = size
        self.modified = modified
        self.format = format
    }

    public var id: String { url.path }

    /// 展示名去掉了压缩包的复合扩展名（`备份.tar.gz` → `备份`）。
    public var displayName: String {
        let lower = name.lowercased()
        for suffix in [".tar.gz", ".tar.bz2", ".tar.xz", ".tgz", ".tbz2", ".txz"]
        where lower.hasSuffix(suffix) {
            return String(name.dropLast(suffix.count))
        }
        return (name as NSString).deletingPathExtension
    }
}
