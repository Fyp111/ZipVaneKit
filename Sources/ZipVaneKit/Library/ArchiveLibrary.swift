import Foundation
import Observation
import ZipVaneCore
import ZipVaneL10n
import ZipVaneLog

/// 用户导入的压缩包，以及解压结果落在哪个文件夹。
///
/// 这一层只认 URL：`documents` 由调用方传入（App 传真实容器，测试传临时目录），
/// 所以整个类可以在单元测试里跑。导入、命名、解压目标分别放在
/// `+Import` / `+Extraction` 扩展里，主文件只保留列表、缓存与删除。
@MainActor
@Observable
public final class ArchiveLibrary {

    public private(set) var items: [ArchiveItem] = []

    public let archivesRoot: URL
    public let extractedRoot: URL
    /// 用户眼里的空间根（文件 Tab 的「我的文件」）。App 里与 `documents`
    /// 相同；测试里浏览器根可以另指一层。
    public let spaceRoot: URL

    private let fileManager: FileManager
    /// 每次 reload 都嗅探魔数太浪费；按「大小 + 修改时间」记住上次结果。
    private var formatCache: [String: FormatFingerprint] = [:]
    /// 播种器（lazyWarmUp 时保存，待 warmUp 执行）。
    private let seeder: DemoArchiveSeeder?
    /// 首次预热任务。多个调用方 await 同一个任务，而不是各自看一眼
    /// 标志就返回——否则后来者会以为「首扫已完成」，实际还在后台跑。
    private var warmUpTask: Task<Void, Never>?

    private struct FormatFingerprint {
        let size: Int64
        let modified: Date
        let format: ArchiveFormat?
    }

    /// - Parameters:
    ///   - documents: App 容器里的 Documents（或测试用的临时目录）。
    ///   - spaceRoot: 空间根层，散装压缩包会从这里补进列表；`nil` 表示与
    ///     `documents` 相同。
    ///   - seeder: 首次启动时把内置演示包复制进来；`nil` 表示不做播种。
    ///   - lazyWarmUp: true 时 init 不做播种与首扫（启动关键路径零磁盘枚举），
    ///     由调用方在首帧之后调用 `warmUp()`；默认 false 保持原行为（测试用）。
    public init(
        documents: URL,
        spaceRoot: URL? = nil,
        fileManager: FileManager = .default,
        seeder: DemoArchiveSeeder? = nil,
        lazyWarmUp: Bool = false
    ) {
        self.fileManager = fileManager
        self.seeder = seeder
        self.spaceRoot = spaceRoot ?? documents
        self.archivesRoot = documents.appendingPathComponent(
            DefaultsKeys.SpaceFolders.archives, isDirectory: true)
        self.extractedRoot = documents.appendingPathComponent(
            DefaultsKeys.SpaceFolders.extracted, isDirectory: true)
        try? fileManager.createDirectory(at: archivesRoot, withIntermediateDirectories: true)
        try? fileManager.createDirectory(at: extractedRoot, withIntermediateDirectories: true)
        if !lazyWarmUp {
            seeder?.seed(into: archivesRoot)
            reload()
        }
    }

    /// 首帧之后调用：把演示包播种（SHA256 自愈比对）与压缩包首扫挪出
    /// 启动关键路径。磁盘部分在后台队列执行，列表更新回主线程。
    ///
    /// 可以被多个调用方同时 await：任务只创建一次，后来者等的是同一个
    /// 任务的结果。这一点是「启动时不误闪」的前提——首页要等首扫真的
    /// 结束才能建立列表基线。
    public func warmUp() async {
        if let warmUpTask {
            await warmUpTask.value
            return
        }
        let root = archivesRoot
        let seeder = self.seeder
        let task = Task { @MainActor [weak self] in
            await Task.detached(priority: .utility) {
                seeder?.seed(into: root)
            }.value
            self?.reload()
        }
        warmUpTask = task
        await task.value
    }

    // MARK: - 列表

    public func reload() {
        var merged = listing(at: archivesRoot)
        // 空间根层的散装压缩包也要认：文件页根目录里新建的包、从别的 App
        // 直接拷进来的包都不在 Archives/ 里，压缩包 Tab 不能装作看不见。
        // 非压缩包（图片、文档）不收，它们在文件页按真实类型呈现。
        var seen = Set(merged.map(\.url.path))
        for item in listing(at: spaceRoot)
        where item.format != nil && seen.insert(item.url.path).inserted {
            merged.append(item)
        }
        items = merged.sorted { $0.modified > $1.modified }

        // 已删除文件不再占用缓存。
        let live = Set(items.map(\.url.path))
        formatCache = formatCache.filter { live.contains($0.key) }
    }

    /// 单层目录 listing：跳过目录，带上大小 / 修改时间 / 格式判定。
    private func listing(at directory: URL) -> [ArchiveItem] {
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey, .isDirectoryKey]
        let urls = (try? fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles]
        )) ?? []

        return urls.compactMap { url -> ArchiveItem? in
            let values = try? url.resourceValues(forKeys: Set(keys))
            guard values?.isDirectory != true else { return nil }
            let size = Int64(values?.fileSize ?? 0)
            let date = values?.contentModificationDate ?? Date.distantPast
            return ArchiveItem(
                url: url,
                name: url.lastPathComponent,
                size: size,
                modified: date,
                format: cachedFormat(for: url, size: size, modified: date)
            )
        }
    }

    public func item(at url: URL) -> ArchiveItem? {
        items.first { $0.url.standardizedFileURL == url.standardizedFileURL }
    }

    // MARK: - 删除

    /// 删除压缩包本身。压缩包删不掉时抛错，让界面如实告知。
    ///
    /// 不再连带删「解压结果」：解压是原样还原到公共目录，产出的文件既可能
    /// 和别的包重名（自动改名后的名字也对不上），也可能已经被用户当成普通
    /// 文件在用。要清理解压内容走 `clearExtracted()`。
    public func delete(_ item: ArchiveItem) throws {
        if fileManager.fileExists(atPath: item.url.path) {
            do {
                try fileManager.removeItem(at: item.url)
            } catch {
                // 系统原始描述（含沙盒路径）不入弹窗，细节走日志。
                LogError("文件操作失败：\(error)")
                throw ArchiveError.io(L10n.tr("操作失败，请重试"))
            }
        }
        formatCache[item.url.path] = nil
        reload()
    }

    /// 清空所有解压结果，返回移除数量与失败数量。
    ///
    /// 删除必须离开主线程：解压结果动辄上千文件，同步 `removeItem` 递归删
    /// 会把界面冻住；而 `try?` 吞掉失败再返回 `children.count` 等于「删不掉
    /// 也报已清空」，用户以为清干净了、空间却没变。
    @discardableResult
    public func clearExtracted() async -> (removed: Int, failed: Int) {
        let root = extractedRoot
        return await Task.detached(priority: .utility) {
            let fileManager = FileManager.default
            let children = (try? fileManager.contentsOfDirectory(
                at: root,
                includingPropertiesForKeys: nil
            )) ?? []
            var removed = 0
            var failed = 0
            for child in children {
                do {
                    try fileManager.removeItem(at: child)
                    removed += 1
                } catch {
                    failed += 1
                }
            }
            return (removed, failed)
        }.value
    }

    // MARK: - 格式缓存

    private func cachedFormat(for url: URL, size: Int64, modified: Date) -> ArchiveFormat? {
        if let cached = formatCache[url.path], cached.size == size, cached.modified == modified {
            return cached.format
        }
        let format = Self.detectFormat(url: url)
        formatCache[url.path] = FormatFingerprint(size: size, modified: modified, format: format)
        return format
    }

    /// 库里的一项到底是不是压缩包：**文件头说了算**。
    ///
    /// - 魔数命中 → 就是它（`.jpg` 里装着 ZIP 也照样认）；
    /// - 有把握是别的类型 → `nil`，这个文件在首页按真实类型呈现，不进压缩包 Tab；
    /// - 认不出 → 退回扩展名，让引擎/解压去给真实报错。
    static func detectFormat(url: URL) -> ArchiveFormat? {
        let content = ContentSniffer.sniff(url: url)
        if let format = content.archiveFormat { return format }

        let name = url.lastPathComponent
        guard let byExtension = ArchiveFormatDetector.detectByExtension(name) else { return nil }
        switch ContentInspector.verdict(declared: .archive, fileName: name, content: content) {
        case .conflict: return nil
        case .consistent, .undetermined: return byExtension
        }
    }
}
