import Foundation
import Observation
import ZipVaneCore

import ZipVaneL10n
/// 压缩包浏览页的视图模型：打开压缩包、目录树索引、包内搜索、条目预览、
/// 解压与删除。
///
/// 目录树只在打开时索引一次，之后每次点击都是查表，不再重新过滤全量条目。
@MainActor
@Observable
public final class ArchiveBrowserViewModel {

    /// 待预览的条目与它导出的临时文件，配对后交给预览 sheet。
    public struct PreviewPayload: Identifiable {
        public let entry: ArchiveEntry
        public let url: URL
        public var id: Int { entry.index }

        public init(entry: ArchiveEntry, url: URL) {
            self.entry = entry
            self.url = url
        }
    }

    /// 需要密码才能预览的条目。
    public struct PasswordPrompt: Identifiable {
        public let entry: ArchiveEntry
        public var id: Int { entry.index }

        public init(entry: ArchiveEntry) {
            self.entry = entry
        }
    }

    // MARK: - 状态

    public let item: ArchiveItem
    public private(set) var archive: Archive?
    public private(set) var index: ArchiveEntryIndex?
    public private(set) var loadError: String?
    /// 打开 + 索引期间为 true：视图据此显示读取中的反馈而不是「空文件夹」。
    public private(set) var isLoading = false

    /// 当前目录，从根开始逐级追加。
    public private(set) var folderPath: [String] = []
    public var query = ""

    public private(set) var searchResults: [ArchiveEntry] = []
    public private(set) var isPreparingPreview = false
    public var preview: PreviewPayload?
    public var previewError: String?
    /// 最近一次预览导出的临时文件；预览关闭时由 `cleanupPreviewArtifacts()` 清掉。
    private var previewArtifact: URL?
    public var passwordPrompt: PasswordPrompt?
    public var password = ""

    public var showsDeleteConfirm = false
    public var extraction: ExtractionJob?

    // MARK: - 依赖

    private let library: ArchiveLibrary
    private let preferences: AppPreferences
    private let actions: FileActions
    private let coordinator: ExtractionCoordinator

    public init(
        item: ArchiveItem,
        library: ArchiveLibrary,
        preferences: AppPreferences,
        actions: FileActions,
        coordinator: ExtractionCoordinator
    ) {
        self.item = item
        self.library = library
        self.preferences = preferences
        self.actions = actions
        self.coordinator = coordinator
    }

    // MARK: - 派生数据

    public var title: String { item.displayName }
    public var isSearching: Bool { !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    public var isLoaded: Bool { archive != nil && index != nil }
    public var showsBreadcrumb: Bool { !folderPath.isEmpty && !isSearching }

    public var visibleEntries: [ArchiveEntry] {
        guard let index else { return [] }
        if isSearching { return searchResults }
        let parent = folderPath.isEmpty ? nil : folderPath.joined(separator: "/")
        return index.children(of: parent)
    }

    public var emptyMessage: String {
        isSearching ? L10n.tr("没有匹配的文件") : L10n.tr("这个文件夹是空的")
    }

    // MARK: - 打开

    public func load() async {
        guard archive == nil, loadError == nil else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let url = item.url
            // 打开与目录树索引都在后台：几万条目的索引构建是秒级主线程活，
            // 放主线程会让「点开压缩包」直接冻住整个 App。
            let opened = try await Task.detached(priority: .userInitiated) {
                let archive = try Archive(url: url)
                return (archive, ArchiveEntryIndex(entries: archive.entries))
            }.value
            archive = opened.0
            index = opened.1
        } catch {
            loadError = FileErrorPresent.text(for: error)
        }
    }

    // MARK: - 导航

    public func open(_ entry: ArchiveEntry) {
        if entry.isDirectory {
            query = ""
            folderPath.append(entry.name)
        } else {
            export(entry, password: preferences.extractOptions.password)
        }
    }

    public func goToRoot() {
        folderPath.removeAll()
    }

    /// 面包屑：保留到第 `depth` 级。
    public func open(depth: Int) {
        folderPath = Array(folderPath.prefix(depth))
    }

    // MARK: - 搜索

    public func runSearch() async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            searchResults = []
            return
        }
        guard let index else { return }
        await DebouncedSearch.run {
            index.search(trimmed)
        } apply: { found in
            searchResults = found
        }
    }

    // MARK: - 预览

    private func export(_ entry: ArchiveEntry, password: String?) {
        guard let archive else { return }
        isPreparingPreview = true
        Task {
            do {
                let url = try await Task.detached(priority: .userInitiated) {
                    try archive.exportToTemporaryFile(entry: entry, password: password)
                }.value
                isPreparingPreview = false
                cleanupPreviewArtifacts()
                previewArtifact = url
                preview = PreviewPayload(entry: entry, url: url)
            } catch {
                isPreparingPreview = false
                if let archiveError = error as? ArchiveError, archiveError.requiresPassword {
                    passwordPrompt = PasswordPrompt(entry: entry)
                    self.password = ""
                } else {
                    previewError = FileErrorPresent.text(for: error)
                }
            }
        }
    }

    /// 预览关闭后清掉临时导出文件。视图在 sheet 消失时调用，
    /// 真正的磁盘删除留在模型层，视图不碰 FileManager。
    public func cleanupPreviewArtifacts() {
        guard let url = previewArtifact else { return }
        previewArtifact = nil
        let folder = url.deletingLastPathComponent()
        Task.detached(priority: .utility) {
            try? FileManager.default.removeItem(at: folder)
        }
    }

    public func submitPassword() {
        guard let prompt = passwordPrompt, !password.isEmpty else { return }
        let secret = password
        passwordPrompt = nil
        password = ""
        export(prompt.entry, password: secret)
    }

    public func cancelPasswordPrompt() {
        passwordPrompt = nil
        password = ""
    }

    // MARK: - 解压 / 删除

    public func beginExtraction(onlyCurrentFolder: Bool) {
        guard let archive else { return }
        let scope = onlyCurrentFolder && !folderPath.isEmpty ? folderPath : nil
        let job = coordinator.makeJob(archive: archive, item: item, onlyFolder: scope)
        guard job.entryCount > 0 else { return }
        extraction = job
    }

    /// 解压写出新文件之后的收尾，与文件列表走同一条刷新路径。
    public func handleExtractionFinished() {
        actions.didMutate()
    }

    public func deleteArchive() throws {
        try library.delete(item)
        actions.didMutate()
    }
}
