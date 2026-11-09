import Foundation
import Testing
import ZipVaneCore
import ZipVaneFiles

@testable import ZipVaneKit

/// 压缩包浏览页：打开索引、目录导航、包内搜索、按当前目录解压。
@MainActor
struct ArchiveBrowserViewModelTests {

    /// 在库里造一个真实 ZIP：根目录一个文件，子目录里两个文件。
    private func makeArchive(in space: TestSpace) throws -> ArchiveItem {
        let destination = space.library.archivesRoot.appendingPathComponent("测试.zip")
        let writer = try ArchiveWriter(
            destination: destination,
            options: ArchiveWriteOptions(replaceExisting: true)
        )
        try writer.addData(Data("root".utf8), path: "根目录.txt")
        try writer.addData(Data("a".utf8), path: "子目录/a.txt")
        try writer.addData(Data("b".utf8), path: "子目录/b.txt")
        _ = try writer.finish()
        space.library.reload()
        guard let item = space.library.item(at: destination) else {
            throw ArchiveError.io("测试压缩包未能进入库")
        }
        return item
    }

    private func makeBrowser(_ space: TestSpace, item: ArchiveItem) -> ArchiveBrowserViewModel {
        ArchiveBrowserViewModel(
            item: item,
            library: space.library,
            preferences: space.preferences,
            actions: space.actions,
            coordinator: space.coordinator
        )
    }

    @Test("打开压缩包后能看到根目录的两项")
    func loadShowsRootEntries() async throws {
        let space = TestSpace()
        defer { space.cleanUp() }
        let browser = makeBrowser(space, item: try makeArchive(in: space))

        await browser.load()

        #expect(browser.isLoaded)
        #expect(browser.loadError == nil)
        #expect(Set(browser.visibleEntries.map(\.name)) == ["子目录", "根目录.txt"])
        #expect(!browser.showsBreadcrumb)
    }

    @Test("点文件夹进入子目录，面包屑随之出现")
    func openFolderNavigates() async throws {
        let space = TestSpace()
        defer { space.cleanUp() }
        let browser = makeBrowser(space, item: try makeArchive(in: space))
        await browser.load()
        let folder = try #require(browser.visibleEntries.first { $0.isDirectory })

        browser.open(folder)

        #expect(browser.folderPath == ["子目录"])
        #expect(browser.showsBreadcrumb)
        #expect(Set(browser.visibleEntries.map(\.name)) == ["a.txt", "b.txt"])
    }

    @Test("点文件不会改变目录层级")
    func openFileDoesNotNavigate() async throws {
        let space = TestSpace()
        defer { space.cleanUp() }
        let browser = makeBrowser(space, item: try makeArchive(in: space))
        await browser.load()
        let file = try #require(browser.visibleEntries.first { !$0.isDirectory })

        browser.open(file)

        #expect(browser.folderPath.isEmpty)
    }

    @Test("回到根目录会清空面包屑")
    func goToRootClearsPath() async throws {
        let space = TestSpace()
        defer { space.cleanUp() }
        let browser = makeBrowser(space, item: try makeArchive(in: space))
        await browser.load()
        browser.open(try #require(browser.visibleEntries.first { $0.isDirectory }))
        #expect(!browser.folderPath.isEmpty)

        browser.goToRoot()

        #expect(browser.folderPath.isEmpty)
        #expect(browser.visibleEntries.count == 2)
    }

    @Test("包内搜索跨目录命中")
    func searchFindsNestedEntries() async throws {
        let space = TestSpace()
        defer { space.cleanUp() }
        let browser = makeBrowser(space, item: try makeArchive(in: space))
        await browser.load()

        browser.query = "a.txt"
        await browser.runSearch()

        #expect(browser.isSearching)
        #expect(browser.searchResults.map(\.name) == ["a.txt"])
        #expect(browser.visibleEntries.map(\.name) == ["a.txt"])
    }

    @Test("空白查询不触发搜索")
    func blankQueryKeepsListing() async throws {
        let space = TestSpace()
        defer { space.cleanUp() }
        let browser = makeBrowser(space, item: try makeArchive(in: space))
        await browser.load()

        browser.query = "  "
        await browser.runSearch()

        #expect(!browser.isSearching)
        #expect(browser.visibleEntries.count == 2)
    }

    @Test("只解压当前目录时任务只含该目录的条目")
    func extractionScopedToFolder() async throws {
        let space = TestSpace()
        defer { space.cleanUp() }
        let browser = makeBrowser(space, item: try makeArchive(in: space))
        await browser.load()
        browser.open(try #require(browser.visibleEntries.first { $0.isDirectory }))

        browser.beginExtraction(onlyCurrentFolder: true)

        #expect(browser.extraction?.entryCount == 2)
    }

    @Test("整个压缩包解压包含全部条目")
    func extractionCoversWholeArchive() async throws {
        let space = TestSpace()
        defer { space.cleanUp() }
        let browser = makeBrowser(space, item: try makeArchive(in: space))
        await browser.load()

        browser.beginExtraction(onlyCurrentFolder: false)

        #expect(browser.extraction?.entryCount == 3)
    }

    @Test("删除压缩包会从库中移除")
    func deleteRemovesFromLibrary() async throws {
        let space = TestSpace()
        defer { space.cleanUp() }
        let item = try makeArchive(in: space)
        let browser = makeBrowser(space, item: item)

        try browser.deleteArchive()

        #expect(space.library.items.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: item.url.path))
    }
}
