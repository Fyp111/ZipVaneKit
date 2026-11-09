import Foundation
import Observation
import ZipVaneCore
import ZipVaneFiles
import ZipVaneL10n
import ZipVanePreview

/// 全屏预览的翻页模型：兄弟文件枚举、当前页、删除后的环重建、元数据与
/// 信息条目。
///
/// 这些此前都写在 `FilePreviewScreen` 里（视图既枚举目录又算旋转量），
/// 现在视图只读 `entries` / `currentItem` 并调动作。
@MainActor
@Observable
public final class PreviewPagerModel {

    /// 进入时的文件；`entries[0]` 加载后恒等于它（环是对齐过的）。
    public let initialItem: FileItem

    /// 循环翻页的兄弟文件：所在文件夹内的普通文件（排除文件夹与压缩包），
    /// 与列表页同序——首页即根文件夹，子文件夹页即所在文件夹。
    public private(set) var entries: [FileItem]

    /// 当前真实页（0..<pageCount）。由分页控件双向同步。
    public var currentPage = 0

    public private(set) var metadata: FileMetadata?
    /// 编辑保存后递增；配合 `editedURL` 只重建被编辑的那份内容。
    public private(set) var revision = 0
    public private(set) var editedURL: URL?

    private let browser: FileBrowser
    private let actions: FileActions

    public init(item: FileItem, browser: FileBrowser, actions: FileActions) {
        self.initialItem = item
        self.entries = [item]
        self.browser = browser
        self.actions = actions
    }

    // MARK: - 当前页

    public var currentItem: FileItem {
        guard !entries.isEmpty else { return initialItem }
        return entries[min(max(currentPage, 0), entries.count - 1)]
    }

    public var pageCount: Int { entries.count }

    /// 一个文件的内容版本：被编辑过的返回递增后的 revision，其余为 0。
    public func version(of file: FileItem) -> Int {
        file.url == editedURL ? revision : 0
    }

    /// 元数据与内容的共同重载键：切换文件或编辑保存后变化。
    public func identity(of file: FileItem) -> String {
        "\(file.url.path)-\(version(of: file))"
    }

    // MARK: - 加载

    /// 用浏览器统一的列表枚举（同隐藏规则、同排序）构建兄弟文件，
    /// 并旋转对齐让当前文件落在 0 号位——0 号页身份不变，加载不闪。
    public func loadSiblings() async {
        let parent = initialItem.url.deletingLastPathComponent()
        let listing = await browser.loadListing(of: parent)
        let files = listing.filter { !$0.isDirectory && !$0.isArchive }
        guard files.count > 1 else { return }
        let position = files.firstIndex { $0.url == initialItem.url } ?? 0
        entries = Array(files[position...] + files[..<position])
    }

    /// 元数据读取含嗅探（512B 头）与图片尺寸探测（ImageIO），都是磁盘 IO，
    /// 下沉后台：iCloud 文件首翻会冻住翻页手势。`FileMetadata` 是 Sendable
    /// 值类型，主线程只做一次赋值。
    public func reloadMetadata() async {
        metadata = await FileMetadata.readAsync(url: currentItem.url, kind: currentItem.previewKind)
    }

    /// 编辑器写回原文件后登记：只让这一份内容重建。
    public func markEdited() {
        editedURL = currentItem.url
        revision += 1
    }

    /// 删除当前文件；返回 `false` 表示列表已空、调用方应关闭页面。
    public func deleteCurrent() async throws -> Bool {
        let target = currentItem
        try await actions.delete(target)
        entries.removeAll { $0.url == target.url }
        guard !entries.isEmpty else { return false }
        // 重建环：把「删除后的下一个」旋转到 0 号位，并回到真实页 0。
        // 删除发生在中间页时，下一个就是原地补位的那个（旋转量 = 原页号）；
        // 发生在最后一页时，下一个就是第一个文件（旋转量 = 0）。
        let rotateBy = (currentPage >= 0 && currentPage < entries.count) ? currentPage : 0
        entries = Array(entries[rotateBy...] + entries[..<rotateBy])
        currentPage = 0
        metadata = nil
        return true
    }

    // MARK: - 信息条目

    /// 文件信息条目（与 Chrome 底栏的信息页共用一份构造）。
    public var infoItems: [MetadataItem] {
        metadata?.infoItems ?? []
    }
}
