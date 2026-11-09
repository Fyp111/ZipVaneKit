import Foundation
import Observation
import ZipVaneCore
import ZipVaneLog

import ZipVaneL10n

/// 驱动一次打包任务，并把状态映射给界面。
@MainActor
@Observable
public final class CompressionJob: Identifiable {

    public enum Phase: Equatable, Sendable {
        case idle
        case working
        case finished
        case failed
        case cancelled
    }

    public let id = UUID()

    public private(set) var phase: Phase = .idle
    public private(set) var progress: PackProgress?
    public private(set) var result: ArchiveWriteResult?
    public private(set) var errorMessage: String?
    /// 非致命提示（如个别云端文件下载不了被跳过），任务仍算成功。
    public private(set) var warningMessage: String?

    private var writer: ArchiveWriter?
    /// 打包任务的句柄。材料化（下载云端文件）阶段还没有 writer，只靠
    /// `writer.cancel()` 取消不到任何东西，必须能取消整个任务。
    private var task: Task<Void, Never>?
    /// 第几轮打包。取消后旧任务的完成块还会跑到主线程，必须拦住它改写
    /// 新一轮的 `phase` / `result`（否则新一轮进行中会突然显示「已取消」）。
    private var runID = UUID()

    public init() {}

    public func start(items: [URL], destination: URL, options: ArchiveWriteOptions) {
        guard phase != .working else { return }
        let run = UUID()
        runID = run
        phase = .working
        result = nil
        errorMessage = nil
        warningMessage = nil
        LogInfo("打包开始：\(items.count) 项 → \(destination.lastPathComponent)")

        progress = PackProgress(
            completedBytes: 0, totalBytes: 0,
            completedEntries: 0, totalEntries: items.count,
            currentEntry: nil
        )

        task = Task.detached(priority: .userInitiated) { [weak self] in
            // 整个任务期间持有 self：取消需要 writer 句柄。
            guard let self else { return }
            // open 模式选择器交回的是带安全作用域的原始 URL：任务全程保持
            // 访问，材料化（下载云端文件）与读字节都依赖它。
            let scoped = items.map { (url: $0, accessed: $0.startAccessingSecurityScopedResource()) }
            defer { scoped.forEach { if $0.accessed { $0.url.stopAccessingSecurityScopedResource() } } }
            do {
                // 「文件」App 挑中的 iCloud 占位文件必须先落到本地，
                // 否则读句柄会抛 NSFileProviderError（-5009 之类）。
                // 下载不了的（iCloud 记录损坏、断网超时）跳过，不毁整批。
                let outcome = try await CloudMaterializer.materializeSkipping(items) { name in
                    await MainActor.run {
                        guard self.runID == run else { return }
                        self.noteMaterializing(name)
                    }
                }
                // 用户可能在材料化阶段就按了取消：这里必须停手，不能继续压。
                try Task.checkCancellation()
                guard !outcome.packed.isEmpty else {
                    throw CloudMaterializer.Failure.download(
                        outcome.skipped.joined(separator: "、"),
                        underlying: NSError(
                            domain: "NSFileProviderErrorDomain", code: -5009
                        )
                    )
                }
                if !outcome.skipped.isEmpty {
                    let names = outcome.skipped.joined(separator: "、")
                    await MainActor.run {
                        guard self.runID == run else { return }
                        self.warningMessage = L10n.tr("%@ 个云端文件无法下载，已跳过：%@", outcome.skipped.count, names)
                    }
                    LogInfo("打包跳过云端文件：\(names)")
                }

                let writer = try ArchiveWriter(destination: destination, options: options)
                // 先算总量：不预扫描的话进度条只能拿「已完成」当分母，永远 100%。
                try writer.plan(outcome.packed)
                await MainActor.run {
                    guard self.runID == run else { return }
                    self.writer = writer
                }
                writer.onProgress = { [weak self] update in
                    guard let self else { return }
                    Task { @MainActor in
                        guard self.runID == run else { return }
                        self.progress = update
                    }
                }

                for item in outcome.packed {
                    // 安全作用域已在任务开头统一开启，这里直接读。
                    try Task.checkCancellation()
                    try writer.add(item)
                }

                let outcome2 = try writer.finish()
                await MainActor.run {
                    guard self.runID == run else { return }
                    self.result = outcome2
                    self.writer = nil
                    self.task = nil
                    // 收尾把进度填满：节流可能吞掉最后一次上报。
                    self.progress = PackProgress(
                        completedBytes: outcome2.archiveBytes,
                        totalBytes: max(outcome2.archiveBytes, 1),
                        completedEntries: outcome2.entryCount,
                        totalEntries: outcome2.entryCount,
                        currentEntry: nil
                    )
                    self.phase = .finished
                    LogInfo("打包完成：\(destination.lastPathComponent)（\(FileSizeFormat.text(outcome2.archiveBytes))，\(outcome2.entryCount) 条目）")
                }
            } catch {
                let message = FileErrorPresent.text(for: error)
                // 取消有两种形态：writer 内部抛 `.cancelled`，或任务在等
                // 云端文件时被 `Task.cancel()` 打断（CancellationError）。
                let cancelled = (error as? ArchiveError) == .cancelled || error is CancellationError
                await MainActor.run {
                    guard self.runID == run else { return }
                    self.writer = nil
                    self.task = nil
                    if cancelled {
                        self.phase = .cancelled
                        LogInfo("打包已取消：\(destination.lastPathComponent)")
                    } else {
                        self.phase = .failed
                        self.errorMessage = message
                        LogError("打包失败：\(destination.lastPathComponent) — \(message)")
                    }
                }
            }
        }
    }

    public func cancel() {
        // 材料化阶段 writer 还不存在，只调 writer.cancel() 会变成空操作，
        // 用户按了取消但云端文件还在一个个下载、最后照样打出成品。
        task?.cancel()
        writer?.cancel()
    }

    /// 材料化阶段把进度行换成「正在下载：<文件名>」。
    func noteMaterializing(_ name: String) {
        guard let progress else { return }
        self.progress = PackProgress(
            completedBytes: progress.completedBytes,
            totalBytes: progress.totalBytes,
            completedEntries: progress.completedEntries,
            totalEntries: progress.totalEntries,
            currentEntry: L10n.tr("正在下载：%@", name)
        )
    }

    public func reset() {
        // 复位也可能是「任务还在跑的时候」发生的（面板关掉再打开）：
        // 先把在途任务收掉并换世代，否则它稍后会把这个面板改成「已完成」。
        task?.cancel()
        writer?.cancel()
        task = nil
        writer = nil
        runID = UUID()
        phase = .idle
        progress = nil
        result = nil
        errorMessage = nil
        warningMessage = nil
    }
}
