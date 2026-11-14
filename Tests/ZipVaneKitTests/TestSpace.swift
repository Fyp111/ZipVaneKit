import Foundation
import ZipVaneFiles

@testable import ZipVaneKit

/// 一个隔离的「应用空间」：临时目录 + 独立 `UserDefaults` 套件，装配出
/// 首页/文件夹页需要的全部服务。
///
/// 每个测试各建一个实例，互不污染；`cleanUp()` 负责删目录和抹掉偏好域。
/// 这样视图模型里任何一条业务规则都能在没有渲染循环的情况下断言。
@MainActor
final class TestSpace {

    let docs: TempDocuments
    /// 浏览器的根（用户眼里的「我的文件」）。
    let root: URL
    let browser: FileBrowser
    let library: ArchiveLibrary
    let preferences: AppPreferences
    let clipboard: FileClipboard
    let actions: FileActions
    let coordinator: ExtractionCoordinator

    private let suiteName: String
    private let defaults: UserDefaults

    init() {
        docs = TempDocuments()
        suiteName = "ZipVaneKitTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName) ?? .standard
        root = docs.url.appendingPathComponent("Root", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)

        browser = FileBrowser(root: root, defaults: defaults, keyPrefix: "test")
        // 与 App 装配一致：空间根 = 浏览器根，库会扫根层散装的压缩包。
        library = ArchiveLibrary(documents: docs.url, spaceRoot: root)
        preferences = AppPreferences(defaults: defaults)
        clipboard = FileClipboard()
        actions = FileActions(browser: browser, library: library, clipboard: clipboard)
        coordinator = ExtractionCoordinator(library: library, preferences: preferences)
    }

    // MARK: - 装配

    func makeHome() -> HomeViewModel {
        HomeViewModel(
            browser: browser,
            library: library,
            preferences: preferences,
            clipboard: clipboard,
            actions: actions,
            extraction: coordinator
        )
    }

    func makeFileList(folder: URL? = nil, title: String = "测试") -> FileListViewModel {
        FileListViewModel(
            folder: folder ?? root,
            title: title,
            browser: browser,
            actions: actions,
            clipboard: clipboard,
            extraction: coordinator
        )
    }

    func makeSearchViewModel() -> SearchViewModel {
        SearchViewModel(browser: browser, library: library, history: SearchHistory(defaults: defaults))
    }

    func makeArchives() -> ArchivesViewModel {
        ArchivesViewModel(library: library, browser: browser, actions: actions, coordinator: coordinator)
    }

    // MARK: - 造物

    @discardableResult
    func makeFile(_ name: String, in folder: URL? = nil, bytes: Int = 8) -> URL {
        let target = (folder ?? root).appendingPathComponent(name)
        try? FileManager.default.createDirectory(
            at: target.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        FileManager.default.createFile(atPath: target.path, contents: Data(repeating: 0x41, count: bytes))
        return target
    }

    @discardableResult
    func makeFolder(_ name: String, in parent: URL? = nil) -> URL {
        let target = (parent ?? root).appendingPathComponent(name, isDirectory: true)
        try? FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        return target
    }

    /// 从磁盘重新取一行（模拟点击前视图拿到的快照）。
    func item(at url: URL) -> FileItem {
        browser.item(at: url) ?? FileItem(
            url: url,
            isDirectory: false,
            size: 0,
            modified: Date(),
            kind: .inferred(for: url)
        )
    }

    // MARK: - 清理

    func cleanUp() {
        defaults.removePersistentDomain(forName: suiteName)
        docs.cleanUp()
    }
}
