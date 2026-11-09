import Foundation
import ZipVaneCore

import ZipVaneL10n

/// iCloud 云端占位文件的材料化。
///
/// 「文件」App（尤其「最近项目」）挑中的文件常常只是云端占位符——头部
/// 元数据在、字节不在。压缩器直接读句柄会得到
/// `NSFileProviderErrorDomain -5009` 这类「未能完成操作」。这里在打包前
/// 把每个源（文件夹则递归到每个后代文件）真正下载到本地：
/// `startDownloadingUbiquitousItem` 触发下载 → 轮询下载状态 → 已在本地
/// （`.current`）或失败/超时即报可读的错误。
public enum CloudMaterializer {

    public enum Failure: LocalizedError {
        /// 下载超时（网络慢或文件极大）。
        case timeout(String)
        /// 系统报的下载错误（无网络、未登录 iCloud、配额不足…）。
        case download(String, underlying: Error)
        /// iCloud 记录本身就是坏的（「文件」App 里也显示下载错误），
        /// 不必再尝试下载或复制。
        case unreadable(name: String, reason: String)

        public var errorDescription: String? {
            switch self {
            case .timeout(let name):
                return L10n.tr("云端文件「%@」下载超时，请检查网络后重试。", name)
            case .download(let name, _):
                // 底层系统描述不入弹窗（系统语言 + 技术细节），细节走日志。
                return L10n.tr("云端文件「%@」下载失败：请确认已联网并登录 iCloud，或先在「文件」App 中打开该文件再试。", name)
            case .unreadable(let name, let reason):
                return L10n.tr("「%@」无法读取：%@", name, reason)
            }
        }
    }

    /// 确保列表里每个 URL（含目录后代）都已在本地。
    public static func materialize(
        _ urls: [URL],
        onProgress: @escaping @Sendable (String) async -> Void
    ) async throws {
        for url in urls {
            try await materialize(url, onProgress: onProgress)
        }
    }

    /// 逐个材料化但**跳过下载不了的文件**（返回它们的文件名），
    /// 让「一个坏云端文件」不至于毁掉整批压缩/导入。
    ///
    /// 取消必须原样抛出去：把 `CancellationError` 当成「下载失败」跳过，
    /// 用户按下取消后任务会继续把剩下的文件下完、最后照样打出成品。
    public static func materializeSkipping(
        _ urls: [URL],
        onProgress: @escaping @Sendable (String) async -> Void
    ) async throws -> (packed: [URL], skipped: [String]) {
        var packed: [URL] = []
        var skipped: [String] = []
        for url in urls {
            try Task.checkCancellation()
            do {
                try await materialize(url, onProgress: onProgress)
                packed.append(url)
            } catch is CancellationError {
                throw CancellationError()
            } catch let error as ArchiveError where error == .cancelled {
                throw error
            } catch {
                skipped.append(url.lastPathComponent)
            }
        }
        return (packed, skipped)
    }

    /// 选中即校验：iCloud 记录损坏（文件 App 里也显示「下载错误」）的文件
    /// 根本读不出字节，不该进入待压缩列表——返回拒收原因，`nil` 表示可用。
    /// 只查资源元数据，不读文件，因此可以放心在主线程同步调用。
    public static func rejectionReason(for url: URL) -> String? {
        guard url.isFileURL else { return nil }
        let keys: Set<URLResourceKey> = [.isUbiquitousItemKey, .ubiquitousItemDownloadingErrorKey]
        guard let values = try? url.resourceValues(forKeys: keys),
              values.isUbiquitousItem == true,
              values.ubiquitousItemDownloadingError != nil
        else { return nil }
        return L10n.tr("iCloud 下载失败，文件可能已损坏")
    }

    /// 注意：错误文案统一走 `FileErrorPresent.text(for:)`（iCloud 域错误已在
    /// 那里处理）。这里不再提供第二套映射——两个出口并存时，调用方总会挑
    /// 顺手的那一个，最后两套文案各自漂移。

    public static func materialize(
        _ url: URL,
        onProgress: @escaping @Sendable (String) async -> Void
    ) async throws {
        guard url.isFileURL else { return }
        let fm = FileManager.default

        let root = try? url.resourceValues(forKeys: [.isDirectoryKey, .isUbiquitousItemKey])
        guard root?.isUbiquitousItem == true else { return }

        if root?.isDirectory == true {
            // 目录：枚举全部后代文件逐个确认。占位目录本身不持有字节。
            let enumerator = fm.enumerator(
                at: url,
                includingPropertiesForKeys: [.isDirectoryKey, .isUbiquitousItemKey]
            )
            while let next = enumerator?.nextObject() as? URL {
                try Task.checkCancellation()
                try await downloadIfNeeded(next, onProgress: onProgress)
            }
        } else {
            try await downloadIfNeeded(url, onProgress: onProgress)
        }
    }

    // MARK: - 单文件

    private static func downloadIfNeeded(
        _ url: URL,
        onProgress: @escaping @Sendable (String) async -> Void
    ) async throws {
        let values = try? url.resourceValues(forKeys: [
            .isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey, .ubiquitousItemDownloadingErrorKey,
        ])
        guard values?.isUbiquitousItem == true else { return }
        if values?.ubiquitousItemDownloadingStatus == .current { return }
        if let error = values?.ubiquitousItemDownloadingError {
            throw Failure.download(url.lastPathComponent, underlying: error)
        }

        await onProgress(url.lastPathComponent)
        try FileManager.default.startDownloadingUbiquitousItem(at: url)

        // 下载没有回调，轮询状态；上限 5 分钟。
        let deadline = Date().addingTimeInterval(300)
        while Date() < deadline {
            try Task.checkCancellation()
            let v = try? url.resourceValues(forKeys: [
                .ubiquitousItemDownloadingStatusKey, .ubiquitousItemDownloadingErrorKey,
            ])
            if v?.ubiquitousItemDownloadingStatus == .current { return }
            if let error = v?.ubiquitousItemDownloadingError {
                throw Failure.download(url.lastPathComponent, underlying: error)
            }
            try await Task.sleep(for: .milliseconds(400))
        }
        throw Failure.timeout(url.lastPathComponent)
    }
}
