import Foundation
import Observation
import ZipVaneFiles

import ZipVaneL10n
/// 任意一层文件夹页的视图模型：列表快照、防抖搜索、粘贴。
///
/// `body` 不枚举目录——快照在 `@Observable` 里，视图只读。
@MainActor
@Observable
public final class FileListViewModel {

    public let folder: URL
    public let title: String

    public var query = "" {
        didSet { isSearching = !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }
    public private(set) var isSearching = false
    public private(set) var items: [FileItem] = []
    public private(set) var searchResults: [FileItem] = []
    public private(set) var isLoading = false
    public var errorMessage: String?

    // MARK: - 多选 / 批量
    //
    // 与首页同一套语义（`HomeViewModel+Selection`）：文件夹页的「更多」里
    // 也有「选择」，行为不能两边各写一套。状态放这里，动作在同名 extension。

    public var selectionMode = false
    public var selectedIDs: Set<String> = []
    public var pendingBatchDelete = false
    public var compressRequest: CompressRequest?
    public var batchJob: BatchExtractionJob?

    private let browser: FileBrowser
    /// 多选切片（`FileListViewModel+Selection`）复用；视图只经 `copySelection()`
    /// 一类方法触达，没有别的入口。
    let actions: FileActions
    let clipboard: FileClipboard
    let extraction: ExtractionCoordinator

    public init(
        folder: URL,
        title: String,
        browser: FileBrowser,
        actions: FileActions,
        clipboard: FileClipboard,
        extraction: ExtractionCoordinator
    ) {
        self.folder = folder
        self.title = title
        self.browser = browser
        self.actions = actions
        self.clipboard = clipboard
        self.extraction = extraction
    }

    public var visibleItems: [FileItem] {
        isSearching ? searchResults : items
    }

    /// 搜索时结果可能来自子目录，所以要显示相对路径。
    public var showsPath: Bool { isSearching }

    /// 搜索结果的「位置」基准：当前这一层。
    ///
    /// 文件夹页的搜索只覆盖本目录及其子目录（见 `runSearch`），路径因此相对
    /// 当前目录算——标题已经报过目录名，行内再重复一遍没有意义；直接躺在本层
    /// 的文件不显示路径（`SpacePath` 返回空串）。
    public var searchPathBase: URL { folder }

    /// 第几次取数。导航进入子目录、批量动作后的刷新都会起 `load()`；
    /// 枚举是后台的，旧快照后到会把新目录的内容盖掉（明明已经点进了
    /// 「照片」，列表还停在上一个文件夹）。只让最后一次的结果落地。
    private var loadGeneration = 0

    public func load() async {
        loadGeneration += 1
        let generation = loadGeneration
        isLoading = true
        let listing = await browser.loadListing(of: folder)
        guard generation == loadGeneration else { return }
        items = listing
        isLoading = false
        // 批量动作后条目已经不在磁盘上：选中集合里不能留着不存在的 id，
        // 否则「已选 N 项」再也退不回去。
        if selectionMode {
            selectedIDs.formIntersection(items.map(\.id))
        }
    }

    /// 排序 chip 切换：就地重排手里的快照，不重扫目录。
    public func resort() {
        items = browser.sorted(items)
        searchResults = browser.sorted(searchResults)
    }

    /// 防抖（`DebouncedSearch`）后搜索本层及以下，被取消的那条不写回结果。
    ///
    /// 范围限定在**当前这一层及以下**：站在 `照片/2026` 里搜「报告」，只该找出
    /// 这个目录树里的东西，不该把空间别处的同名文件也翻出来——那些会让人以为
    /// 结果就在当前目录里。整空间搜索是首页搜索页（`SearchViewModel`）的事。
    public func runSearch() async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            searchResults = []
            return
        }
        await DebouncedSearch.run {
            await browser.searchAsync(trimmed, in: folder)
        } apply: { found in
            searchResults = found
        }
    }

    public func paste() async {
        let outcome = await actions.paste(into: folder)
        if outcome.failed > 0 {
            errorMessage = L10n.tr("%lld 项粘贴失败", outcome.failed)
        }
    }
}
