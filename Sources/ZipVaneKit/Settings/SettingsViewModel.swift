import Foundation
import Observation

import ZipVaneCore
import ZipVaneL10n
/// 设置页的视图模型：预览缓存统计 / 清理、清空解压结果。
///
/// 偏好本身由 `AppPreferences` 直接绑定（它就是设置项的存储），这里只放
/// 「需要算一算」的动作，避免把磁盘遍历写进视图。
@MainActor
@Observable
public final class SettingsViewModel {

    public private(set) var cacheBytes: Int64 = 0
    public var notice: String?
    /// 统计进行中：设置页每次出现都会调一次，别让重复的枚举叠起来。
    private var isMeasuring = false

    private let library: ArchiveLibrary
    private let actions: FileActions

    public init(library: ArchiveLibrary, actions: FileActions) {
        self.library = library
        self.actions = actions
    }

    public var archiveCount: Int { library.items.count }

    // MARK: - 预览缓存

    /// 统计预览缓存大小。
    ///
    /// **必须离开主线程**：设置页每次切回来都会调它，而 `tmp/` 里可能躺着
    /// 预览导出的成百上千个文件。原来在主 actor 上同步枚举，切 Tab 那一下
    /// 就要等遍历完，看起来就是"卡一下才出内容"。
    public func measureCache() {
        guard !isMeasuring else { return }
        isMeasuring = true
        Task {
            let bytes = await Task.detached(priority: .utility) {
                Self.cacheBytes()
            }.value
            cacheBytes = bytes
            isMeasuring = false
        }
    }

    /// 预览与解压导出的临时文件都在 `tmp/` 下；这里清白名单内的部分。
    /// 清完**自己**重新统计并落值：走 `measureCache()` 会被 `isMeasuring`
    /// 拦掉（入口统计还在飞），界面就会一直显示清理前的旧数字。
    public func clearPreviewCache() {
        let directory = FileManager.default.temporaryDirectory
        Task {
            let outcome = await Task.detached(priority: .utility) { () -> (removed: Int, remaining: Int64) in
                let removed = Self.removeChildren(of: directory)
                return (removed, Self.cacheBytes())
            }.value
            cacheBytes = outcome.remaining
            isMeasuring = false
            notice = L10n.tr("已清理预览缓存（%lld 项）", outcome.removed)
        }
    }

    // MARK: - 解压结果

    public func cleanExtracted() {
        Task {
            let result = await library.clearExtracted()
            actions.didMutate()
            // 失败也报「已清空」是假成功：删不掉就说删不掉。
            notice = result.failed == 0
                ? L10n.tr("已清空 %lld 个文件夹", result.removed)
                : L10n.tr("%lld 项删除失败", result.failed)
        }
    }

    /// 「预览缓存」统计与清理都只认 **`ZipVane` 前缀的白名单**。
    ///
    /// `tmp/` 是系统共享的：在途分享包（`ZipVaneExport/`）、压缩 staging、
    /// 压缩包解包缓冲（`ZipVaneRead-`/`ZipVane7z-`/`ZipVanePayload-`）、
    /// 预览导出（`ZipVanePreview/`）全都躺在里面。整个 tmp/ 一把清会删掉
    /// 正在分享的 zip——用户分享面板还开着，文件先没了。
    /// 前缀唯一出处 `ZipVaneTemp.prefix`。
    nonisolated private static let cacheNamePrefixes = [ZipVaneTemp.prefix]

    nonisolated private static func isOurs(_ name: String) -> Bool {
        cacheNamePrefixes.contains { name.hasPrefix($0) }
    }

    nonisolated private static func cacheBytes() -> Int64 {
        let fileManager = FileManager.default
        var total: Int64 = 0
        guard let enumerator = fileManager.enumerator(
            at: fileManager.temporaryDirectory,
            includingPropertiesForKeys: [.fileSizeKey, .totalFileAllocatedSizeKey]
        ) else { return 0 }
        for case let url as URL in enumerator where isOurs(url.lastPathComponent) {
            let values = try? url.resourceValues(forKeys: [.fileSizeKey, .totalFileAllocatedSizeKey])
            total += Int64(values?.fileSize ?? values?.totalFileAllocatedSize ?? 0)
        }
        return total
    }

    nonisolated private static func removeChildren(of directory: URL) -> Int {
        let fileManager = FileManager.default
        let children = (try? fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.contentModificationDateKey]
        )) ?? []
        var removed = 0
        for child in children where isOurs(child.lastPathComponent) {
            // 5 分钟内动过的不清：很可能是正在打包、正在分享的在途文件。
            let recent = (try? child.resourceValues(forKeys: [.contentModificationDateKey]))?
                .contentModificationDate.map { Date().timeIntervalSince($0) < 300 } ?? true
            guard !recent else { continue }
            if (try? fileManager.removeItem(at: child)) != nil {
                removed += 1
            }
        }
        return removed
    }
}
