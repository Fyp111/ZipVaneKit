import Foundation
import Observation
import ZipVaneCore
import ZipVaneLog

/// 驱动一次解压：进度、密码重试、结果摘要与取消。
///
/// 视图只读 `phase` / `progress` / `result`，不关心任务是怎么起的、取消后
/// 怎么清理——这些规则集中在这里，也是它们能被测试的原因。
@MainActor
@Observable
public final class ExtractionJob: Identifiable {

    public enum Phase: Equatable, Sendable {
        case confirming
        case running
        case finished
        case failed
    }

    public let id = UUID()

    public private(set) var phase: Phase = .confirming
    public private(set) var progress: Double = 0
    public private(set) var currentEntry: String?
    public private(set) var completedBytes: Int64 = 0
    public private(set) var totalBytes: Int64 = 0
    public private(set) var result: ExtractResult?
    public private(set) var errorMessage: String?
    public var passwordPromptVisible = false
    public var password = ""

    public let destination: URL
    public private(set) var entries: [ArchiveEntry]

    private let archive: Archive
    private var options: ExtractOptions
    private var task: Task<Void, Never>?
    /// 标识当前这一轮，避免被取消的旧任务把结果写到新任务上。
    private var runID = UUID()

    public init(archive: Archive, entries: [ArchiveEntry], destination: URL, options: ExtractOptions) {
        self.archive = archive
        self.entries = entries
        self.destination = destination
        self.options = options
        self.totalBytes = entries.reduce(0) { $0 + $1.uncompressedSize }
    }

    public var entryCount: Int { entries.count }
    public var destinationName: String { destination.lastPathComponent }

    /// 这次解压真正写出来的文件。解压是原样还原到公共的「解压结果」，
    /// 目标目录不代表本次结果，所以「导出全部」只认这份清单。
    public var producedURLs: [URL] { result?.writtenURLs ?? [] }

    // MARK: - 生命周期

    public func start() {
        guard task == nil else { return }
        run(password: options.password)
    }

    public func retry() {
        phase = .confirming
        errorMessage = nil
        // 上次失败可能已经写出一部分文件。直接重解会撞上它们，撞名策略把
        // 整批改写成「a.jpg」「a 2.jpg」两套副本；先把**自己上一次写出的**
        // 文件删掉（只认 producedURLs，不碰用户原有文件），再原样重解。
        let previous = result?.writtenURLs ?? []
        result = nil
        if !previous.isEmpty {
            let fileManager = FileManager.default
            for url in previous where url.isFileURL {
                try? fileManager.removeItem(at: url)
            }
        }
        start()
    }

    public func cancel() {
        runID = UUID()
        task?.cancel()
        task = nil
        phase = .confirming
        progress = 0
        completedBytes = 0
        currentEntry = nil
        // 目标目录是「解压结果」这一层公共目录，不能整删——里面还有别的包
        // 和用户自己的文件。已完成的条目保留下来（它们本身是完整的文件），
        // 写到一半的那一个走 `<名字>.part` 临时文件，引擎 abort 时自己清掉。
        LogInfo("解压已取消：\(archive.url.lastPathComponent)")
    }

    // MARK: - 密码

    public func submitPassword() {
        guard !password.isEmpty else { return }
        options.password = password
        passwordPromptVisible = false
        run(password: password)
    }

    public func cancelPasswordPrompt() {
        passwordPromptVisible = false
        password = ""
        phase = .confirming
    }

    // MARK: - 运行

    private func run(password: String?) {
        let currentRun = UUID()
        runID = currentRun
        phase = .running
        errorMessage = nil
        progress = 0
        LogInfo("解压开始：\(archive.url.lastPathComponent) → \(destinationName)（\(entries.count) 条目）")

        var request = options
        request.password = password

        let entries = self.entries
        let destination = self.destination
        task = Task { [weak self] in
            do {
                let summary = try await self?.archive.extract(
                    entries: entries,
                    to: destination,
                    options: request,
                    progress: { [weak self] update in
                        guard let self else { return }
                        Task { @MainActor in
                            // 取消后旧任务还会送来几次进度：不校验世代的话，
                            // 刚清零的进度条会被拉回旧值、行名也跳回去。
                            guard self.runID == currentRun else { return }
                            self.progress = update.fraction
                            self.currentEntry = update.currentEntry
                            self.completedBytes = update.completedBytes
                            self.totalBytes = max(update.totalBytes, 1)
                        }
                    }
                )
                await MainActor.run {
                    guard let self, self.runID == currentRun else { return }
                    self.result = summary
                    self.progress = 1
                    self.phase = .finished
                    self.task = nil
                    if let summary {
                        if summary.warnings.isEmpty {
                            LogInfo("解压完成：\(summary.extractedEntries) 个文件，\(FileSizeFormat.text(summary.writtenBytes))，耗时 \(String(format: "%.1f", summary.duration))s")
                        } else {
                            LogWarning("解压部分完成：\(summary.extractedEntries) 个文件，跳过 \(summary.skippedEntries) 项——\(summary.warnings.prefix(3).joined(separator: "；"))")
                        }
                    }
                }
            } catch {
                await MainActor.run {
                    guard let self, self.runID == currentRun else { return }
                    self.task = nil
                    // 用户取消不是失败：回到确认态。
                    if error as? ArchiveError == .cancelled {
                        self.phase = .confirming
                        self.progress = 0
                        LogInfo("解压已取消：\(self.archive.url.lastPathComponent)")
                        return
                    }
                    if let archiveError = error as? ArchiveError,
                       archiveError.requiresPassword {
                        self.passwordPromptVisible = true
                        self.phase = .confirming
                        self.password = ""
                        LogWarning("解压需要密码：\(self.archive.url.lastPathComponent)")
                        return
                    }
                    self.errorMessage = FileErrorPresent.text(for: error)
                    self.phase = .failed
                    LogError("解压失败：\(self.archive.url.lastPathComponent) — \(error)")
                }
            }
        }
    }
}
