import Foundation
import Observation
import ZipVaneCore
import ZipVaneFiles

/// 独立搜索页的视图模型：防抖全空间搜索 + 本地历史。
@MainActor
@Observable
public final class SearchViewModel {

    public var query = ""
    public private(set) var results: [FileItem] = []
    public private(set) var isSearching = false

    public let history: SearchHistory
    private let browser: FileBrowser
    private let library: ArchiveLibrary
    /// 压缩包路径 → 格式。`resultEntries` 会在每次击键的 body 重算中被访问，
    /// 不缓存的话每次都重扫 `library.items`；改为搜索前刷新一次。
    private var formats: [String: ArchiveFormat] = [:]
    /// 第几次搜索，用于判定「当前结果是否还被需要」。
    private var searchRun = 0

    public init(browser: FileBrowser, library: ArchiveLibrary, history: SearchHistory) {
        self.browser = browser
        self.library = library
        self.history = history
        self.formats = Self.buildFormats(library.items)
    }

    public var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var showsHistory: Bool { trimmedQuery.isEmpty }

    /// 结果补上压缩格式，行上才会出现 ZIP/7Z 徽标。
    public var resultEntries: [LibraryEntry] {
        LibraryEntry.entries(for: results, formats: formats)
    }

    /// 输入即搜：防抖 220ms，`task(id:)` 负责取消上一条。
    ///
    /// `isSearching` 必须在**每条退出路径**上复位：`task(id:)` 每次击键都会
    /// 取消上一条，被取消的那条会从 sleep / searchAsync 直接 return，之前
    /// 就在这里把转圈状态永久留在了 true。用自增序号判定「我还是最新那条」，
    /// 免得旧任务的收尾把新任务刚点亮的转圈关掉。
    ///
    /// 这里**不写搜索历史**：防抖搜索是「打字过程的副产品」，写进去就会留下
    /// 「照」「照片」「照片备」这种半截词，十条上限一次输入就占满。历史只在
    /// 用户提交时记（见 `submit()`）。
    public func runSearch() async {
        guard !trimmedQuery.isEmpty else {
            results = []
            isSearching = false
            return
        }
        searchRun += 1
        let run = searchRun
        isSearching = true
        defer { if run == searchRun { isSearching = false } }
        await DebouncedSearch.run {
            await browser.searchAsync(trimmedQuery)
        } apply: { found in
            formats = Self.buildFormats(library.items)
            results = found
        }
    }

    private static func buildFormats(_ items: [ArchiveItem]) -> [String: ArchiveFormat] {
        var formats: [String: ArchiveFormat] = [:]
        for item in items {
            if let format = item.format { formats[item.url.path] = format }
        }
        return formats
    }

    /// 点历史条目：回填并立即记录到最前。
    public func useHistory(_ term: String) {
        query = term
        history.record(term)
    }

    /// 回车提交：历史只在这里落笔——「用户按了回车」才算真的用过这个词。
    public func submit() {
        history.record(trimmedQuery)
    }

    public func clearQuery() {
        query = ""
    }

    public func removeHistory(_ term: String) {
        history.remove(term)
    }

    public func clearHistory() {
        history.removeAll()
    }
}
