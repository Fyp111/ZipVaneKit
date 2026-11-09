import Foundation
import Observation
import ZipVaneCore
import ZipVaneFiles

import ZipVaneL10n
/// 首页（文件 Tab）的视图模型：把三个数据源（松散文件、解压结果、压缩包库）
/// 合成一张列表，并承载多选与批量动作。
///
/// 视图只做三件事：渲染 `listEntries`、把点击转成方法调用、把状态映射成
/// 弹窗。所有「取数 / 合并 / 排序 / 动作后刷新」都在这里，所以它们可测。
@MainActor
@Observable
public final class HomeViewModel {

    /// 既不是文件也不是压缩包的路由。
    public enum Route: Hashable {
        case search
    }

    // MARK: - 依赖

    public let browser: FileBrowser
    public let library: ArchiveLibrary
    public let preferences: AppPreferences
    public let clipboard: FileClipboard
    public let actions: FileActions
    /// 批量解压由多选切片（`HomeViewModel+Selection`）复用，所以是 internal
    /// 而不是 private；视图通过 `extractSelection()` 触达，没有别的入口。
    let extraction: ExtractionCoordinator

    // MARK: - 状态

    /// 文件、文件夹与压缩包合成的一行一条。
    public private(set) var entries: [LibraryEntry] = []
    public private(set) var isLoading = false
    public var errorMessage: String?

    // 多选 / 批量
    public var selectionMode = false
    public var selectedIDs: Set<String> = []
    public var pendingBatchDelete = false
    public var compressRequest: CompressRequest?
    public var batchJob: BatchExtractionJob?

    private var rootItems: [FileItem] = []
    /// 「解压结果」目录的子项，平铺进首页而不是藏在一个文件夹行后面。
    private var extractedItems: [FileItem] = []
    /// 第几次取数。解压 / 粘贴 / 删除会连续 bump `revision`，每次都起一个
    /// `load()`；两个后台枚举谁先回来并不确定，旧的快照后到就会把新的盖掉
    /// （刚删掉的文件又出现在列表里）。只让最后一次的结果落地。
    private var loadGeneration = 0

    public init(
        browser: FileBrowser,
        library: ArchiveLibrary,
        preferences: AppPreferences,
        clipboard: FileClipboard,
        actions: FileActions,
        extraction: ExtractionCoordinator
    ) {
        self.browser = browser
        self.library = library
        self.preferences = preferences
        self.clipboard = clipboard
        self.actions = actions
        self.extraction = extraction
    }

    // MARK: - 派生数据

    /// 置顶项浮到最前（彼此保持原有顺序），其余沿用合并后的排序。
    /// 存储快照、`rebuild()` 时一次性重排：此前是计算属性，每次视图求值
    /// 都要重建数组并逐条查置顶，还被 `.animation(value:)`/`.onChange`
    /// 反复求值，大列表下是首页卡顿来源。
    public private(set) var listEntries: [LibraryEntry] = []

    public var isEmpty: Bool { listEntries.isEmpty }

    // MARK: - 取数

    public func load() async {
        loadGeneration += 1
        let generation = loadGeneration
        isLoading = true
        async let rootListing = browser.loadListing(of: browser.root)
        async let extractedListing = browser.loadListing(of: library.extractedRoot)
        let (root, extracted) = await (rootListing, extractedListing)
        // 期间又开始了新的一次取数：这份快照已经过期，别覆盖更新的那份。
        guard generation == loadGeneration else { return }
        rootItems = root
        extractedItems = extracted
        await rebuild()
        isLoading = false
    }

    /// 从别的页面 / 别的 App 回来：容器可能已经变了。
    public func reloadFromDisk() async {
        library.reload()
        await load()
        await browser.refreshStorage()
    }

    /// 把三个来源合并成一张表并排序。文件 revision、压缩包库、排序 chip
    /// 任一变化都会走到这里，列表不会是某一源的空快照。
    ///
    /// 行构造里的 `FileTypeInspector.inspect` 会对每个压缩包开一次文件读
    /// 512 字节头（嗅探在 archive/image/media 上开启），这属于磁盘 IO，
    /// 不留在主线程：行构造下沉后台，主线程只做去重、排序和落位。
    /// 两次 rebuild 并发时只让最后一次的结果落地（与 `loadGeneration` 同理）。
    private var rebuildGeneration = 0

    public func rebuild() async {
        rebuildGeneration += 1
        let generation = rebuildGeneration
        let root = rootItems
        let extracted = extractedItems
        let archives = library.items
        var formats: [String: ArchiveFormat] = [:]
        for item in archives {
            if let format = item.format { formats[item.url.path] = format }
        }
        var merged = await Task.detached(priority: .userInitiated) { () -> [LibraryEntry] in
            var rows = LibraryEntry.entries(for: root + extracted, formats: formats)
            rows += archives.map { LibraryEntry(archive: $0) }
            return rows
        }.value
        guard generation == rebuildGeneration else { return }
        var seen = Set<String>()
        merged.removeAll { !seen.insert($0.id).inserted }
        entries = LibraryEntry.sorted(
            merged,
            key: browser.sortKey,
            ascending: browser.ascending
        )

        // 同步维护置顶分区快照（置顶变化总会走到 rebuild）。
        var pinned: [LibraryEntry] = []
        var rest: [LibraryEntry] = []
        for entry in entries {
            if browser.isPinned(entry.url) {
                pinned.append(entry)
            } else {
                rest.append(entry)
            }
        }
        listEntries = pinned + rest
    }

    // MARK: - 外部打开（系统「打开方式」）

    /// 外部 App 交来的压缩包：已经复制进压缩包库，等用户在确认弹窗里点
    /// 「解压缩」。
    ///
    /// 先复制进库、再解压，而不是原地读外部 URL：解压要反复随机读同一个
    /// 文件，而外部安全作用域在前后台切换后可能失效；落点规则也依赖「包在
    /// 不在隐藏库」这一判断（见 `ArchiveLibrary+Extraction`）。
    public struct IncomingArchive: Identifiable, Hashable {
        public let item: ArchiveItem
        public var id: String { item.id }

        public init(item: ArchiveItem) { self.item = item }
    }

    /// 待确认解压的外部文件。确认弹窗绑定它：用户点确认或取消后由弹窗置空。
    public var incoming: IncomingArchive?
    /// 确认之后的任务，交给 `ExtractionSheet`——和行级解压同一个面板。
    public var incomingJob: ExtractionJob?
    /// 正在把外部文件复制进容器（首页底部借 `WorkingHint` 给个反馈）。
    public private(set) var isImportingIncoming = false

    /// 系统可能对同一路径重投（前后台切换、scene 重连），按路径去重，
    /// 免得同一个包被复制成两份。
    private var importingIncoming: Set<String> = []

    /// 系统把文件交给本 App（`.onOpenURL`）：导入完成之后在首页弹「解压文件」。
    ///
    /// 导入（含 iCloud 材料化与复制）可能要几秒，全部在后台；期间首页底部
    /// 有「正在处理…」，避免点了「打开方式」却像没反应。
    public func receiveOpenedFile(_ url: URL) {
        guard url.isFileURL else { return }
        let path = FileOperations.canonicalPath(url)
        guard importingIncoming.insert(path).inserted else { return }
        isImportingIncoming = true

        Task {
            defer {
                importingIncoming.remove(path)
                isImportingIncoming = !importingIncoming.isEmpty
                // 导入会改根目录快照（库多一条、系统投递的 Inbox 副本被清掉），
                // 而这条路径绕过了浏览器的增删改入口，得手动补一次失效。
                actions.didMutate()
            }
            do {
                acceptIncoming(try await library.importFromOutside(url))
            } catch let error as ArchiveError {
                errorMessage = FileErrorPresent.text(for: error)
            } catch {
                errorMessage = FileErrorPresent.text(for: error)
            }
        }
    }

    /// 导入完成后的分流：只有「文件头确认是压缩包」的才值得问一句要不解压；
    /// 改名 / 改坏的文件当场报错（与单击压缩包行同一套判据），其他类型
    /// 安静地留在列表里，当普通文件用。
    private func acceptIncoming(_ item: ArchiveItem) {
        guard item.format != nil else {
            if FileTypeInspector.inspect(url: item.url).isUnreadableArchive {
                errorMessage = FileErrorPresent.text(for: ArchiveError.notAnArchive)
            }
            return
        }
        // 已经在等确认的那一个先不替换：多选打开时其余文件安静入列表，
        // 用户可以在首页逐个点开，不会被一串弹窗连环打断。
        guard incoming == nil else { return }
        incoming = IncomingArchive(item: item)
    }

    /// 确认弹窗的「解压缩」：后台打开压缩包并准备任务。
    ///
    /// - Parameter request: 显式传入的目标。弹窗收起时会先清空 `incoming`，
    ///   再执行按钮回调，所以回调不能依赖那一刻的弹窗状态。
    public func extractIncoming(_ request: IncomingArchive) async {
        do {
            let job = try await extraction.makeJob(for: request.item)
            guard job.entryCount > 0 else {
                errorMessage = L10n.tr("这个压缩包里没有可解压的条目")
                return
            }
            incomingJob = job
        } catch {
            errorMessage = FileErrorPresent.text(for: error)
        }
    }

    // MARK: - 粘贴

    /// 首页的粘贴目标是根目录；子文件夹页用自己的文件夹。
    public func paste(into folder: URL? = nil) async {
        let outcome = await actions.paste(into: folder ?? browser.root)
        if outcome.failed > 0 {
            errorMessage = L10n.tr("%lld 项粘贴失败", outcome.failed)
        }
    }
}
