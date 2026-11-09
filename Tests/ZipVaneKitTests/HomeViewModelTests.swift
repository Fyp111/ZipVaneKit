import Foundation
import Testing
import ZipVaneFiles

@testable import ZipVaneKit

/// 首页视图模型：三源合并、置顶分区、多选与批量动作。
@MainActor
struct HomeViewModelTests {

    @Test("加载后把根目录、解压结果与压缩包库合并成一张表")
    func loadMergesThreeSources() async throws {
        let space = TestSpace()
        defer { space.cleanUp() }
        space.makeFile("散落.txt")
        // 「解压结果」目录由库自己的 Extracted 根目录承载。
        space.makeFile("解压出来的.txt", in: space.library.extractedRoot)
        _ = try space.library.importArchive(from: space.makeFile("外部.zip", in: space.docs.url))

        let home = space.makeHome()
        await home.load()

        let names = Set(home.listEntries.map(\.item.name))
        #expect(names.contains("散落.txt"))
        #expect(names.contains("解压出来的.txt"))
        #expect(names.contains("外部.zip"))
        #expect(!home.isEmpty)
    }

    @Test("同一路径不会出现两次")
    func loadDeduplicatesByPath() async throws {
        let space = TestSpace()
        defer { space.cleanUp() }
        _ = try space.library.importArchive(from: space.makeFile("去重.zip", in: space.docs.url))

        let home = space.makeHome()
        await home.load()

        let paths = home.listEntries.map(\.url.path)
        #expect(paths.count == Set(paths).count)
    }

    @Test("置顶项浮到最前，其余保持原顺序")
    func pinnedEntriesFloatToTop() async {
        let space = TestSpace()
        defer { space.cleanUp() }
        let newer = space.makeFile("a.txt")
        let target = space.makeFile("z.txt")
        // 固定修改时间，排除「同一秒创建」导致顺序不定的干扰。
        try? FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSinceNow: -3_600)], ofItemAtPath: target.path)
        try? FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSinceNow: -60)], ofItemAtPath: newer.path)

        let home = space.makeHome()
        await home.load()
        let before = home.listEntries.map(\.item.displayName)
        #expect(before == ["a.txt", "z.txt"])

        space.browser.pin(target)
        await home.rebuild()

        #expect(home.listEntries.map(\.item.displayName) == ["z.txt", "a.txt"])
    }

    @Test("多选的三种入口：全选、反选、清空")
    func selectionToggles() async {
        let space = TestSpace()
        defer { space.cleanUp() }
        space.makeFile("a.txt")
        space.makeFile("b.txt")
        let home = space.makeHome()
        await home.load()

        home.enterSelectionMode()
        #expect(home.selectionMode)
        #expect(home.selectedIDs.isEmpty)

        home.toggleSelectAll()
        #expect(home.allSelected)
        #expect(home.selectedItems.count == 2)

        home.toggleSelectAll()
        #expect(home.selectedIDs.isEmpty)
        #expect(!home.allSelected)

        guard let first = home.listEntries.first else {
            Issue.record("列表为空，无法验证单行选中")
            return
        }
        home.toggleSelection(first.id)
        #expect(home.selectedIDs == [first.id])
        home.toggleSelection(first.id)
        #expect(home.selectedIDs.isEmpty)
    }

    @Test("批量删除后退出多选并刷新列表")
    func deleteSelectionRemovesFiles() async {
        let space = TestSpace()
        defer { space.cleanUp() }
        space.makeFile("留着.txt")
        space.makeFile("删掉.txt")
        let home = space.makeHome()
        await home.load()

        home.enterSelectionMode()
        let victim = home.listEntries.first { $0.item.displayName == "删掉.txt" }!
        home.toggleSelection(victim.id)
        await home.deleteSelection()
        await home.load()

        #expect(!home.selectionMode)
        #expect(home.selectedIDs.isEmpty)
        #expect(!home.listEntries.contains { $0.item.displayName == "删掉.txt" })
        #expect(home.listEntries.contains { $0.item.displayName == "留着.txt" })
    }

    @Test("没有选中项时请求删除不会弹确认框")
    func emptyDeleteRequestIsIgnored() async {
        let space = TestSpace()
        defer { space.cleanUp() }
        let home = space.makeHome()
        await home.load()

        home.requestDeleteSelection()

        #expect(!home.pendingBatchDelete)
    }

    @Test("选中的不是压缩包时给出提示，而不是启动空任务")
    func extractWithoutArchivesReportsError() async {
        let space = TestSpace()
        defer { space.cleanUp() }
        space.makeFile("普通.txt")
        let home = space.makeHome()
        await home.load()

        home.enterSelectionMode()
        home.toggleSelectAll()
        home.extractSelection()

        #expect(home.batchJob == nil)
        #expect(home.errorMessage != nil)
    }

    @Test("批量压缩请求携带全部选中项的 URL")
    func compressSelectionCarriesURLs() async {
        let space = TestSpace()
        defer { space.cleanUp() }
        space.makeFile("a.txt")
        space.makeFile("b.txt")
        let home = space.makeHome()
        await home.load()

        home.enterSelectionMode()
        home.toggleSelectAll()
        home.compressSelection()

        // 列举可能带回 /private 前缀，按文件名比对而不是逐字节比 URL。
        let names = Set((home.compressRequest?.urls ?? []).map(\.lastPathComponent))
        #expect(names == ["a.txt", "b.txt"])
    }

    @Test("粘贴到根目录会把文件落盘并计入结果")
    func pasteIntoRoot() async {
        let space = TestSpace()
        defer { space.cleanUp() }
        let sub = space.makeFolder("子目录")
        let source = space.makeFile("a.txt", in: sub)
        space.clipboard.copy([space.item(at: source)])

        let home = space.makeHome()
        await home.load()
        await home.paste()
        await home.load()

        #expect(home.errorMessage == nil)
        #expect(FileManager.default.fileExists(atPath: space.root.appendingPathComponent("a.txt").path))
        #expect(home.listEntries.contains { $0.item.displayName == "a.txt" })
    }
}
