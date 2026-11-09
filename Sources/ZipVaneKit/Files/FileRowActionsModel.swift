import Foundation
import Observation
import ZipVaneCore
import ZipVaneFiles

import ZipVaneL10n
/// 单个文件行的动作：重命名、删除、置顶、复制/剪切、压缩、解压、属性。
///
/// 首页、文件夹页和搜索结果页共用同一套行菜单，所以「点一下之后发生什么」
/// 必须只有一份实现。视图把用户意图翻译成这里的方法调用，再由这里决定
/// 弹哪个确认框、调哪个服务、失败怎么报——`pending*` 就是弹窗的唯一真相。
@MainActor
@Observable
public final class FileRowActionsModel {

    // MARK: - 弹窗状态

    public var pendingRename: FileItem?
    public var renameText = ""
    /// 重命名弹窗打开时默认选中的区间（主文件名，不含扩展名）。
    /// 详见 `FileNameEditing.baseNameRange`：少一次手滑删掉 `.jpg` 的机会。
    public var renameSelection: Range<Int>?
    public var pendingDelete: FileItem?
    /// 单击压缩包行的解压确认目标；调试钩子（`-zipvaneHomeExtract`）也预置它。
    public var pendingExtract: LibraryEntry?
    /// 文件夹导出：需要先打包 zip，再唤起系统分享面板（见 ExportFolderSheet）。
    public var pendingExportFolder: FileItem?
    /// 单文件 / 压缩包导出：直接唤起系统分享面板（见 FileShareSheet）。
    public var pendingShare: FileItem?
    public var propertiesItem: FileItem?
    public var compressItem: FileItem?
    public var errorMessage: String?

    public var extraction: ExtractionJob?

    private let browser: FileBrowser
    private let actions: FileActions
    private let clipboard: FileClipboard
    private let coordinator: ExtractionCoordinator

    public init(
        browser: FileBrowser,
        actions: FileActions,
        clipboard: FileClipboard,
        coordinator: ExtractionCoordinator
    ) {
        self.browser = browser
        self.actions = actions
        self.clipboard = clipboard
        self.coordinator = coordinator
    }

    // MARK: - 查询

    public func isPinned(_ item: FileItem) -> Bool {
        browser.isPinned(item.url)
    }

    public func togglePin(_ item: FileItem) {
        browser.togglePin(item.url)
    }

    // MARK: - 剪贴板

    public func copy(_ item: FileItem) {
        clipboard.copy([item])
    }

    public func cut(_ item: FileItem) {
        clipboard.cut([item])
    }

    // MARK: - 重命名

    public func requestRename(_ item: FileItem) {
        renameText = item.name
        renameSelection = FileNameEditing.baseNameRange(of: item.name)
        pendingRename = item
    }

    public func confirmRename() {
        guard let target = pendingRename else { return }
        pendingRename = nil
        renameSelection = nil
        do {
            try actions.rename(target, to: renameText)
        } catch {
            errorMessage = FileErrorPresent.text(for: error)
        }
    }

    // MARK: - 删除

    public func requestDelete(_ item: FileItem) {
        pendingDelete = item
    }

    public func confirmDelete() {
        guard let target = pendingDelete else { return }
        pendingDelete = nil
        Task {
            do {
                try await actions.delete(target)
            } catch {
                errorMessage = FileErrorPresent.text(for: error)
            }
        }
    }

    // MARK: - 导出

    /// 单个文件 / 压缩包的导出：先记下目标，由 `FileRowPresentations`
    /// 用**原生 UIKit 模态**唤起系统分享面板（不再套 SwiftUI sheet）。
    ///
    /// 为什么不用菜单里的 `ShareLink`：`ShareLink` 在菜单**构建时**就要把
    /// 分享项（含系统分享扩展列表与分享预览）准备好，长按到菜单出现之间
    /// 会在主线程上多停一拍；改成「点了才准备」，菜单只剩纯文字按钮。
    public func requestShare(_ item: FileItem) {
        pendingShare = item
    }

    /// 文件夹导出要先打包成 zip（系统分享面板不能直接分享目录）。
    public func requestExportFolder(_ item: FileItem) {
        pendingExportFolder = item
    }

    // MARK: - 属性 / 压缩

    public func requestProperties(_ item: FileItem) {
        propertiesItem = item
    }

    public func requestCompress(_ item: FileItem) {
        compressItem = item
    }

    // MARK: - 解压

    /// 单击压缩包行：先预检再弹确认。
    ///
    /// 预检放在弹窗之前，是为了改名的文件不被问「要解压吗」——用户点了
    /// 「解压」才被告知「这不是压缩包」，白点一次。这里直接给结果。
    public func requestExtraction(_ entry: LibraryEntry) {
        if let failure = unreadableArchiveError(for: entry) {
            errorMessage = FileErrorPresent.text(for: failure)
            return
        }
        pendingExtract = entry
    }

    /// 直接开任务，不经确认：长按菜单的「解压缩」与确认弹窗的「解压缩」
    /// 按钮都落到这里（单击压缩包行走 `pendingExtract` → alert → 这里）。
    public func requestExtract(_ entry: LibraryEntry) {
        if let failure = unreadableArchiveError(for: entry) {
            errorMessage = FileErrorPresent.text(for: failure)
            return
        }
        Task { await confirmExtract(entry: entry) }
    }

    /// 确认之后真正开任务：打开压缩包在后台完成，失败落到 `errorMessage`。
    ///
    /// - Parameter entry: 显式传入的目标。确认弹窗收起时 SwiftUI 会先把
    ///   `isPresented` 置 false（即清空 `pendingExtract`），再执行按钮回调；
    ///   若回调又是延迟执行的，届时 `pendingExtract` 已经是 nil——所以
    ///   延迟路径必须在延迟前捕获并传参，不能依赖弹窗状态。
    public func confirmExtract(entry given: LibraryEntry? = nil) async {
        guard let entry = given ?? pendingExtract else { return }
        pendingExtract = nil
        if let failure = unreadableArchiveError(for: entry) {
            errorMessage = FileErrorPresent.text(for: failure)
            return
        }
        do {
            let job = try await coordinator.makeJob(for: entry.item.archiveItem)
            guard job.entryCount > 0 else {
                errorMessage = L10n.tr("这个压缩包里没有可解压的条目")
                return
            }
            extraction = job
        } catch {
            errorMessage = FileErrorPresent.text(for: error)
        }
    }

    /// 扩展名是压缩包、内容却不是：解压前就判死，免得引擎报一句含糊的
    /// 「找不到中央目录」，用户以为只是文件下坏了。
    private func unreadableArchiveError(for entry: LibraryEntry) -> ArchiveError? {
        guard entry.item.declaresArchive else { return nil }
        let inspection = FileTypeInspector.inspect(url: entry.url)
        return inspection.isUnreadableArchive ? .notAnArchive : nil
    }

    /// 解压写出新文件之后的收尾：列表快照、库与占用统计一起刷新。
    public func handleExtractionFinished() {
        actions.didMutate()
    }
}
