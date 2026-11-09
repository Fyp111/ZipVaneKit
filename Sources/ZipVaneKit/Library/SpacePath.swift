import Foundation

/// 用户眼里的「位置」。
///
/// 磁盘上有两个实现细节目录：`Archives/`（压缩包库）与 `Extracted/`（解压
/// 结果）。首页把它们平铺成同一层，所以列表与搜索结果里的路径必须去掉这两
/// 段——否则会冒出「Extracted/解压专家压缩示例」这种用户从没见过的层级。
///
/// 纯字符串运算，不碰磁盘：视图层（`FileRows`）可以放心调用。
public enum SpacePath {

    /// 相对空间根的展示路径。返回空串表示「就在根上」，调用方据此不显示路径。
    ///
    /// - Parameters:
    ///   - url: 条目的绝对路径。
    ///   - root: 空间根（用户眼里的「我的文件」）。
    ///   - internalFolders: 需要被平铺掉的根下一级目录名（`Archives` / `Extracted`）。
    public static func relative(for url: URL, root: URL, internalFolders: [String]) -> String {
        var parts = url.pathComponents
        let rootParts = root.pathComponents
        guard parts.count > rootParts.count,
              Array(parts.prefix(rootParts.count)) == rootParts else { return "" }

        parts.removeFirst(rootParts.count)
        // 平铺的实现细节目录不属于用户视图。
        if let first = parts.first, internalFolders.contains(first) {
            parts.removeFirst()
        }
        // 只剩文件名 = 直接躺在根上，没有「位置」可言。
        guard parts.count > 1 else { return "" }
        parts.removeLast()
        return parts.joined(separator: "/")
    }
}

extension ArchiveLibrary {

    /// 首页被平铺掉的根下一级目录：压缩包库与解压结果。
    public var flattenedFolderNames: [String] {
        [archivesRoot.lastPathComponent, extractedRoot.lastPathComponent]
    }

    /// 条目的展示位置（见 `SpacePath`）。
    ///
    /// 唯一出处在这里：搜索页、文件夹页内搜索都读它，路径口径不会一半带
    /// `Extracted` 一半不带。
    public func displayPath(for url: URL, relativeTo root: URL) -> String {
        SpacePath.relative(for: url, root: root, internalFolders: flattenedFolderNames)
    }
}
