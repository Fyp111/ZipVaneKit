import Foundation
import Observation
import ZipVaneFiles

/// 跨页面复用的文件动作：改名、删除、置顶、粘贴，以及动作之后的一致性收尾。
///
/// 视图只问「结果如何」，不自己拼 `browser + library + storage` 三处刷新——
/// 这段收尾以前在 5 个视图里各写了一遍，改一处漏四处。
@MainActor
@Observable
public final class FileActions {

    public let browser: FileBrowser
    public let library: ArchiveLibrary
    public let clipboard: FileClipboard

    /// 删除/粘贴落盘中：视图据此显示轻量进度反馈。
    public private(set) var isWorking = false

    public init(browser: FileBrowser, library: ArchiveLibrary, clipboard: FileClipboard) {
        self.browser = browser
        self.library = library
        self.clipboard = clipboard
    }

    // MARK: - 单项操作

    public func rename(_ item: FileItem, to newName: String) throws {
        try browser.rename(item, to: newName)
        didMutate()
    }

    public func delete(_ item: FileItem) async throws {
        isWorking = true
        defer { isWorking = false }
        try await browser.deleteAsync(item.url)
        didMutate()
    }

    /// 批量删除，返回失败数量。单个失败不影响其余项目。
    /// 落盘全部在后台：删除大文件夹不再冻结主线程。
    @discardableResult
    public func delete(_ items: [FileItem]) async -> Int {
        isWorking = true
        defer { isWorking = false }
        var failures = 0
        for item in items {
            do {
                try await browser.deleteAsync(item.url)
            } catch {
                failures += 1
            }
        }
        didMutate()
        return failures
    }

    public func togglePin(_ item: FileItem) {
        browser.togglePin(item.url)
    }

    public func createFolder(named name: String, in folder: URL) throws {
        try browser.createFolder(named: name, in: folder)
        didMutate()
    }

    @discardableResult
    public func paste(into folder: URL) async -> FileClipboard.Outcome {
        isWorking = true
        defer { isWorking = false }
        let outcome = await clipboard.paste(into: folder)
        didMutate()
        return outcome
    }

    /// 直接写盘（导入、新建文本、扫描件、粘贴、解压…）之后的统一收尾。
    ///
    /// 这些写盘都绕过了 `FileBrowser` 的增删改入口，`revision` 不会自己变；
    /// 必须在这里补一次失效，首页和文件夹页监听的刷新才会立刻触发——否则
    /// 粘贴/解压出的新文件要等下一次无关刷新才出现。
    public func didMutate() {
        browser.invalidate()
        library.reload()
        Task { await browser.refreshStorage() }
    }
}
