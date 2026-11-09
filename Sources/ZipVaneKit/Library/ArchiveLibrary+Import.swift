import Foundation
import ZipVaneCore
import ZipVaneFiles

import ZipVaneL10n
import ZipVaneLog
/// 导入：把外部安全作用域 URL 复制进容器。
///
/// 命名去重复用 `FileOperations.uniqueName`——App 层不再有第二套「名称 2.ext」
/// 逻辑，冲突规则全项目只有一份。
extension ArchiveLibrary {

    /// 复制一个选中的压缩包进容器，返回库条目。
    ///
    /// 多 GB 的包复制很慢，所以真正的复制在后台线程执行；这里只负责
    /// 拉起任务、刷新列表并把结果映射回条目。
    public func importPicked(_ url: URL) async throws -> ArchiveItem {
        let root = archivesRoot
        let copied = try await Task.detached(priority: .userInitiated) {
            try ArchiveLibrary.copyIntoLibrary(from: url, root: root)
        }.value
        reload()
        guard let item = item(at: copied) else {
            throw ArchiveError.io(L10n.tr("导入后找不到文件"))
        }
        return item
    }

    /// 外部 URL（文件选择器、系统「打开方式」交来的安全作用域 URL）导入的
    /// 唯一入口：先拒收坏掉的 iCloud 记录，再把云端占位符真正下载下来，
    /// 最后才复制进库。
    ///
    /// 直接复制占位符会得到 `NSFileProviderErrorDomain -5009`，所以材料化
    /// 不能省；安全作用域也要在整个「下载 + 复制」期间保持，否则大包复制到
    /// 一半就失去访问权。调用方只负责自己的「导入中」状态与错误展示。
    @discardableResult
    public func importFromOutside(_ url: URL) async throws -> ArchiveItem {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }

        // 冷启动的「打开方式」会早于首扫（`warmUp`）：列表此刻还是空的，
        // 直接查重必然落空，同一个包会被复制成第二份。先同步刷一次——
        // 只枚举目录项，代价很小。
        reload()

        if let reason = CloudMaterializer.rejectionReason(for: url) {
            throw CloudMaterializer.Failure.unreadable(
                name: url.lastPathComponent, reason: reason)
        }
        try await CloudMaterializer.materialize([url], onProgress: { _ in })
        // 从「文件」App 反复打开同一个包时不该每次都多一份「备份 2.zip」：
        // 库里已有同名同大小的副本就直接复用。
        if let existing = copyInLibrary(of: url) {
            discardInboxCopy(of: url)
            return existing
        }
        let item = try await importPicked(url)
        discardInboxCopy(of: url)
        return item
    }

    /// 库里与 `url` 指向同一个文件的条目。
    ///
    /// 判据是**同名 + 同字节数 + 内容指纹一致**：系统投递到 `Inbox` 的副本
    /// 会带上新的修改时间，比时间会让同一个包每次都被当成新文件；但只比
    /// 名字和大小会把「同名同大的不同包」误判成旧包丢掉（用户重新导出一份
    /// 同名报表是真实场景），所以命中预筛后再比对头尾各 256KB 的内容——
    /// 不一致就放行导入，由复制逻辑自己改名成「xx 2」。
    private func copyInLibrary(of url: URL) -> ArchiveItem? {
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize else {
            return nil
        }
        guard let existing = items.first(where: {
            $0.name == url.lastPathComponent && $0.size == Int64(size)
        }) else { return nil }
        return Self.haveSameFingerprint(url, existing.url) ? existing : nil
    }

    /// 头尾各 256KB 的内容指纹。散列一遍整个文件对大包太贵（GB 级要读盘
    /// 数秒），头尾窗口对「内容不同」的误放行率已经低到可以接受：还要求
    /// 同名同大小才走到这里。
    static func haveSameFingerprint(_ a: URL, _ b: URL) -> Bool {
        let window = 256 * 1024
        guard let handleA = try? FileHandle(forReadingFrom: a),
              let handleB = try? FileHandle(forReadingFrom: b) else { return false }
        defer { try? handleA.close(); try? handleB.close() }
        do {
            let sizeA = try handleA.seekToEnd()
            let sizeB = try handleB.seekToEnd()
            guard sizeA == sizeB else { return false }
            let head = min(Int64(window), Int64(sizeA))
            try handleA.seek(toOffset: 0)
            try handleB.seek(toOffset: 0)
            guard (try handleA.read(upToCount: Int(head))) == (try handleB.read(upToCount: Int(head))) else {
                return false
            }
            if sizeA > UInt64(window) {
                let tailOffset = sizeA - UInt64(window)
                try handleA.seek(toOffset: tailOffset)
                try handleB.seek(toOffset: tailOffset)
                guard (try handleA.read(upToCount: window)) == (try handleB.read(upToCount: window)) else {
                    return false
                }
            }
            return true
        } catch {
            return false
        }
    }

    /// 系统投递目录：不能原地打开的文件会被拷到 `<Documents>/Inbox`，再把
    /// 那里的 URL 交给我们。复制进库之后这份副本已无用，留着还会让首页多出
    /// 一个「Inbox」文件夹。
    private func discardInboxCopy(of url: URL) {
        let inbox = archivesRoot.deletingLastPathComponent()
            .appendingPathComponent("Inbox", isDirectory: true)
        guard FileOperations.canonicalPath(url.deletingLastPathComponent())
            == FileOperations.canonicalPath(inbox) else { return }

        try? FileManager.default.removeItem(at: url)
        let leftovers = (try? FileManager.default.contentsOfDirectory(atPath: inbox.path)) ?? []
        if leftovers.isEmpty {
            try? FileManager.default.removeItem(at: inbox)
        }
    }

    /// 同步导入：来源已经在容器内（分享扩展、复制的文件）时用。
    @discardableResult
    public func importArchive(from url: URL) throws -> ArchiveItem {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }

        if url.path.hasPrefix(archivesRoot.path) {
            reload()
            guard let existing = item(at: url) else {
                throw ArchiveError.io(L10n.tr("无法读取该压缩包"))
            }
            return existing
        }

        do {
            let target = try Self.copyIntoLibrary(from: url, root: archivesRoot)
            reload()
            guard let item = item(at: target) else {
                throw ArchiveError.io(L10n.tr("导入后找不到文件"))
            }
            return item
        } catch let error as ArchiveError {
            throw error
        } catch {
            // 系统原始描述（含沙盒路径）不入弹窗，细节走日志。
                LogError("文件操作失败：\(error)")
                throw ArchiveError.io(L10n.tr("操作失败，请重试"))
        }
    }

    /// 新建压缩包的目标路径：`设计稿.zip`，重名时 `设计稿 2.zip`。
    ///
    /// `directory` 是「用户此刻所在的那一层」：在文件 Tab 的子目录里压缩，
    /// 包就应该落在那个子目录里（像 Finder 的「压缩」），否则用户压缩完
    /// 在原地什么也看不到。`nil` 表示收进压缩包库（从压缩包 Tab 新建）。
    public func proposedArchiveURL(
        name: String,
        fileExtension: String,
        in directory: URL? = nil
    ) -> URL {
        let target = directory ?? archivesRoot
        // 子目录可能是新建的（粘贴/解压刚产生的），写之前保证它在。
        try? FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = trimmed.isEmpty ? L10n.tr("未命名") : trimmed
        let proposed = "\(base).\(fileExtension)"
        return target.appendingPathComponent(
            FileOperations.uniqueName(proposed: proposed, in: target)
        )
    }

    /// 静态 + nonisolated：调用方可以在后台线程跑复制。
    public nonisolated static func copyIntoLibrary(from url: URL, root: URL) throws -> URL {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }

        let fileManager = FileManager.default
        try fileManager.createDirectory(at: root, withIntermediateDirectories: true)
        let name = FileOperations.uniqueName(proposed: url.lastPathComponent, in: root)
        let target = root.appendingPathComponent(name)
        try fileManager.copyItem(at: url, to: target)
        return target
    }
}
