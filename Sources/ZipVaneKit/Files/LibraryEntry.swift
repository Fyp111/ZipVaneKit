import Foundation
import ZipVaneCore
import ZipVaneFiles
import ZipVaneL10n

/// 「全部文件」列表的一行。
///
/// 首页把用户拥有的一切放在同一个列表里：散落文件、文件夹，以及压缩包本身。
/// 压缩包有自己的存放目录，以 `ArchiveItem` 的形态到来；这个包装让它们和
/// `FileItem` 同形（一个行视图渲染所有内容），同时保留真实压缩格式做徽标。
public struct LibraryEntry: Identifiable, Hashable {

    public let item: FileItem
    /// 非 nil 表示这是压缩包；nil 表示按文件类型标注。
    public let archiveFormat: ArchiveFormat?

    public var id: String { item.id }
    public var url: URL { item.url }
    /// 这一行是否走压缩包流程（行尾箭头、单击解压、长按解压）。
    ///
    /// 这里看的是**扩展名**而不是内容：用户是照名字点的。改名的 `.zip`
    /// 仍然给解压入口，点了立刻收到「文件已损坏，内容不是压缩包」——
    /// 比让它在列表里假装普通文件、点开只看到一堆乱码要好。
    public var isArchive: Bool { archiveFormat != nil || item.declaresArchive }

    public init(item: FileItem, archiveFormat: ArchiveFormat? = nil) {
        self.item = item
        self.archiveFormat = archiveFormat
    }

    public init(archive: ArchiveItem) {
        // 类型由「扩展名 + 文件头」判定：库里放着改名的图片时，它的图标与
        // 徽标必须还是图片；扩展名与内容打架时一律「未知文件」，两个字段
        // 绝不能一个按内容一个按名字各说各话。
        let inspection = FileTypeInspector.inspect(url: archive.url)
        let isRealArchive = archive.format != nil && inspection.kind.category == .archive
        self.item = FileItem(
            url: archive.url,
            name: archive.name,
            // 列表里显示**真实文件名**（带 .zip / .tar.gz）：用户认的是磁盘上的
            // 那个文件，去掉扩展名会让人以为「这个是压缩包、那个是普通文件」。
            // 需要「不带扩展名的展示名」的地方（解压目录、压缩默认名）另走
            // `ArchiveItem.displayName`。
            displayName: archive.name,
            isDirectory: false,
            size: archive.size,
            modified: archive.modified,
            created: nil,
            kind: isRealArchive ? Self.archiveKind : inspection.kind,
            declaredKind: inspection.declaredKind,
            isHidden: false
        )
        self.archiveFormat = isRealArchive ? archive.format : nil
    }

    /// 与浏览器对压缩包报告的 kind 一致，导航与菜单才会把库里的压缩包
    /// 当成普通文件夹里的压缩包一样处理。
    /// 计算属性而非 `let`：文案跟随运行时切换的语言，不在首次访问时被冻结。
    public static var archiveKind: FileKind {
        FileKind(
            id: "archive",
            displayName: L10n.tr("压缩包"),
            symbolName: "shippingbox.fill",
            category: .archive
        )
    }

    /// 给一批普通条目补上已知的压缩格式（搜索结果用）。
    public static func entries(
        for items: [FileItem],
        formats: [String: ArchiveFormat]
    ) -> [LibraryEntry] {
        items.map { LibraryEntry(item: $0, archiveFormat: formats[$0.url.path]) }
    }

    /// 排序规则与 `FileBrowser` 完全同源（都走 `FileSorting`），合并列表才
    /// 不会和文件夹页互相打脸。
    ///
    /// 与 `FileBrowser.sorted(_:)` 一样先算键再排序：比较闭包里现造
    /// `Row`（取扩展名并小写）在首页上千条时要多做几万次，白付卡顿。
    public static func sorted(
        _ entries: [LibraryEntry],
        key: FileBrowser.SortKey,
        ascending: Bool
    ) -> [LibraryEntry] {
        guard entries.count > 1 else { return entries }
        return entries
            .map { (entry: $0, row: FileSorting.Row($0.item)) }
            .sorted { FileSorting.comesBefore($0.row, $1.row, key: key, ascending: ascending) }
            .map(\.entry)
    }
}
