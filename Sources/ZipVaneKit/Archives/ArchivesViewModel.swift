import Foundation
import Observation
import ZipVaneFiles

import ZipVaneL10n
/// 压缩包 Tab 的视图模型：库列表（置顶优先）、导入、删除、双击解压。
@MainActor
@Observable
public final class ArchivesViewModel {

    public private(set) var isImporting = false
    public var errorMessage: String?
    public var pendingDelete: ArchiveItem?
    /// 双击压缩包行触发的解压任务（sheet 展示进度与结果）。
    public var extractionJob: ExtractionJob?

    private let library: ArchiveLibrary
    private let browser: FileBrowser
    private let actions: FileActions
    private let coordinator: ExtractionCoordinator

    public init(
        library: ArchiveLibrary,
        browser: FileBrowser,
        actions: FileActions,
        coordinator: ExtractionCoordinator
    ) {
        self.library = library
        self.browser = browser
        self.actions = actions
        self.coordinator = coordinator
    }

    /// 压缩包 Tab 只呈现真正的压缩包：放进压缩包目录但嗅探不出格式的
    /// 文件（改名的图片等）不是压缩包，在首页按普通文件呈现。
    public var items: [ArchiveItem] { library.items.filter { $0.format != nil } }

    /// 置顶的压缩包留在最前，其余按修改时间倒序。
    public var orderedItems: [ArchiveItem] {
        items.sorted { lhs, rhs in
            let lhsPinned = browser.isPinned(lhs.url)
            let rhsPinned = browser.isPinned(rhs.url)
            if lhsPinned != rhsPinned { return lhsPinned }
            return lhs.modified > rhs.modified
        }
    }

    public func isPinned(_ item: ArchiveItem) -> Bool {
        browser.isPinned(item.url)
    }

    public func togglePin(_ item: ArchiveItem) {
        browser.togglePin(item.url)
    }

    public func reload() {
        library.reload()
    }

    /// 导入一个外部压缩包：复制在后台完成，结束后刷新列表与占用统计。
    /// iCloud 占位文件先材料化——直接复制占位符会报
    /// NSFileProviderErrorDomain -5009；这段流程与「打开方式」共用
    /// `ArchiveLibrary.importFromOutside`。
    public func importArchive(at url: URL) async {
        isImporting = true
        do {
            try await library.importFromOutside(url)
            isImporting = false
            actions.didMutate()
        } catch {
            isImporting = false
            errorMessage = FileErrorPresent.text(for: error)
        }
    }

    public func requestDelete(_ item: ArchiveItem) {
        pendingDelete = item
    }

    public func confirmDelete() {
        guard let target = pendingDelete else { return }
        pendingDelete = nil
        do {
            try library.delete(target)
            actions.didMutate()
        } catch {
            errorMessage = FileErrorPresent.text(for: error)
        }
    }

    // MARK: - 解压

    /// 单击压缩包行的解压确认目标（弹「解压文件」alert 用）。
    public var pendingExtract: ArchiveItem?

    /// 压缩包行确认弹窗的「解压缩」与长按菜单共用：直接开任务。
    public func requestExtract(_ item: ArchiveItem) {
        Task { await extract(item) }
    }

    private func extract(_ item: ArchiveItem) async {
        do {
            let job = try await coordinator.makeJob(for: item)
            guard job.entryCount > 0 else {
                errorMessage = L10n.tr("这个压缩包里没有可解压的条目")
                return
            }
            extractionJob = job
        } catch {
            errorMessage = FileErrorPresent.text(for: error)
        }
    }

    /// 解压收尾：刷新列表快照与占用统计，新文件进入首页列表。
    public func handleExtractionFinished() {
        actions.didMutate()
    }
}
