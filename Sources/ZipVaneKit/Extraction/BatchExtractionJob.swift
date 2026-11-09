import Foundation
import Observation
import ZipVaneCore
import ZipVaneLog

import ZipVaneL10n
/// 多压缩包批量解压（首页多选 → 批量解压）。
///
/// 每个包通过库的「不冲突命名」拿到自己的目标目录；一个包坏掉只损失它自己，
/// 摘要同时报告成功与失败数量。
@MainActor
@Observable
public final class BatchExtractionJob: Identifiable {

    public let id = UUID()

    public private(set) var total = 0
    public private(set) var done = 0
    public private(set) var currentName = ""
    public private(set) var finished = false
    /// 结束后是「成功 X 个，失败 Y 个」。
    public private(set) var summary: String?
    public private(set) var failures: [String] = []
    /// 与 `failures` 一一对应的原因（「xx.zip：密码错误」）。
    ///
    /// 只记文件名的话，批量解一堆加密包永远是「成功 0 个，失败 N 个」，
    /// 用户无从判断该重输密码还是包坏了。
    public private(set) var failureReasons: [String] = []

    private var task: Task<Void, Never>?
    /// 第几轮批量解压。取消后循环还要走完 break 与收尾那几行，
    /// 不校验世代就会把「已取消」改写成「已解压 N 个」，还会再触发一次 onFinish。
    private var runID = UUID()

    public init() {}

    public var progress: Double {
        total == 0 ? 0 : Double(done) / Double(total)
    }

    /// - Parameters:
    ///   - archives: 要解压的包。
    ///   - destinations: 与 `archives` 一一对应的目标目录。
    ///   - options: 引擎参数（密码、覆盖策略、校验开关）。
    ///   - onFinish: 全部结束后的刷尾（刷新快照、存储统计）。
    public func start(
        archives: [ArchiveItem],
        destinations: [URL],
        options: ExtractOptions,
        onFinish: (@MainActor () -> Void)? = nil
    ) {
        guard task == nil, !archives.isEmpty else { return }
        let run = UUID()
        runID = run
        total = archives.count
        done = 0
        finished = false
        summary = nil
        failures = []
        failureReasons = []
        LogInfo("批量解压开始：\(archives.count) 个包")

        task = Task { [weak self] in
            var succeeded = 0
            var failures: [String] = []
            var reasons: [String] = []
            for (index, archive) in archives.enumerated() {
                if Task.isCancelled { break }
                guard let self, self.runID == run else { return }
                self.currentName = archive.displayName
                let url = archive.url
                let destination = destinations[index]
                // 取消必须能穿透到引擎：`Task.detached` 不继承取消状态，
                // `extractSync` 用的是自己新建、没人 cancel 的 control。
                // 以前按取消只是把 UI 标成「已取消」，几 GB 的包照样解完。
                let control = ExtractionControl()
                do {
                    // 每个包各自带包名：混合结构的包要套一层同名目录。
                    var perArchive = options
                    perArchive.containerName = archive.displayName
                    let jobOptions = perArchive
                    try await withTaskCancellationHandler {
                        try await Task.detached(priority: .userInitiated) {
                            let handle = try Archive(url: url)
                            _ = try handle.extractSync(
                                to: destination,
                                options: jobOptions,
                                control: control
                            )
                        }.value
                    } onCancel: {
                        control.cancel()
                    }
                    succeeded += 1
                } catch {
                    // 取消不算失败：直接退出循环，交给 cancel() 收尾。
                    if error is CancellationError || (error as? ArchiveError) == .cancelled { break }
                    failures.append(archive.displayName)
                    reasons.append("\(archive.displayName)：\(Self.reason(for: error))")
                }
                guard self.runID == run else { return }
                self.done += 1
            }
            guard let self, self.runID == run else { return }
            self.failures = failures
            self.failureReasons = reasons
            self.summary = failures.isEmpty
                ? L10n.tr("已解压 %lld 个压缩包", succeeded)
                : L10n.tr("成功 %lld 个，失败 %lld 个", succeeded, failures.count)
            self.finished = true
            self.task = nil
            if failures.isEmpty {
                LogInfo("批量解压完成：成功 \(succeeded) 个")
            } else {
                LogWarning("批量解压完成：成功 \(succeeded) 个，失败 \(failures.count) 个——\(failures.prefix(5).joined(separator: "、"))")
            }
            onFinish?()
        }
    }

    public func cancel() {
        // 换世代：在途循环即使已经从 break 出来，也不能再写状态或回调。
        runID = UUID()
        task?.cancel()
        task = nil
        finished = true
        summary = L10n.tr("已取消")
    }

    /// 单包失败原因，走统一文案出口。
    private static func reason(for error: Error) -> String {
        FileErrorPresent.text(for: error)
    }
}
