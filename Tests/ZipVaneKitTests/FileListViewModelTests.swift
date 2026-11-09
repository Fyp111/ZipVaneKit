import Foundation
import Testing
import ZipVaneFiles

@testable import ZipVaneKit

/// 文件夹页视图模型：快照、搜索态、粘贴。
@MainActor
struct FileListViewModelTests {

    @Test("加载后填充列表并关闭搜索态")
    func loadFillsItems() async {
        let space = TestSpace()
        defer { space.cleanUp() }
        space.makeFile("a.txt")
        space.makeFile("b.txt")

        let list = space.makeFileList()
        await list.load()

        #expect(list.items.count == 2)
        #expect(!list.isSearching)
        #expect(!list.showsPath)
        #expect(list.visibleItems.count == 2)
    }

    @Test("只有空白的查询不算搜索")
    func blankQueryIsNotSearching() async {
        let space = TestSpace()
        defer { space.cleanUp() }
        space.makeFile("a.txt")
        let list = space.makeFileList()
        await list.load()

        list.query = "   \n "

        #expect(!list.isSearching)
        #expect(list.visibleItems.map(\.displayName) == list.items.map(\.displayName))
    }

    @Test("以空间根打开时，搜索覆盖整棵树并显示相对路径")
    func searchFindsNestedFiles() async {
        let space = TestSpace()
        defer { space.cleanUp() }
        space.makeFile("报告.txt")
        let sub = space.makeFolder("归档")
        space.makeFile("季度报告.txt", in: sub)

        let list = space.makeFileList()
        await list.load()
        list.query = "报告"
        await list.runSearch()

        #expect(list.isSearching)
        #expect(list.showsPath)
        #expect(Set(list.visibleItems.map(\.displayName)) == ["报告.txt", "季度报告.txt"])
    }

    @Test("文件夹页的搜索只覆盖本层及以下，别处的同名文件不出现")
    func searchStaysInsideFolder() async {
        let space = TestSpace()
        defer { space.cleanUp() }
        let project = space.makeFolder("项目")
        space.makeFile("报告.txt", in: project)
        space.makeFile("季度报告.txt", in: space.makeFolder("归档", in: project))
        // 同一时间空间里还有别的「报告」：不该被这层搜到。
        space.makeFile("外部报告.txt")
        space.makeFile("他人报告.txt", in: space.makeFolder("别处"))

        let list = space.makeFileList(folder: project)
        await list.load()
        list.query = "报告"
        await list.runSearch()

        #expect(list.showsPath)
        #expect(Set(list.visibleItems.map(\.displayName)) == ["报告.txt", "季度报告.txt"])
        // 路径基准是当前这一层：直接躺在本层的文件没有「位置」。
        #expect(list.searchPathBase == project)
    }

    @Test("清空查询后回退到目录快照")
    func clearingQueryRestoresListing() async {
        let space = TestSpace()
        defer { space.cleanUp() }
        space.makeFile("报告.txt")
        let list = space.makeFileList()
        await list.load()

        list.query = "报告"
        await list.runSearch()
        list.query = ""
        await list.runSearch()

        #expect(list.searchResults.isEmpty)
        #expect(list.visibleItems.map(\.displayName) == list.items.map(\.displayName))
    }

    @Test("切换排序 chip 后就地重排快照（不重扫目录）")
    func resortFollowsSortKey() async {
        let space = TestSpace()
        defer { space.cleanUp() }
        space.makeFile("a.txt", bytes: 8)
        space.makeFile("b.txt", bytes: 512)

        let list = space.makeFileList()
        space.browser.sortKey = .name
        await list.load()
        #expect(list.items.map(\.displayName) == ["a.txt", "b.txt"])

        // 大小默认降序：b 更大，排到前面。重排只用内存里的快照。
        space.browser.sortKey = .size
        list.resort()
        #expect(list.items.map(\.displayName) == ["b.txt", "a.txt"])

        // 同一个 chip 再点一次翻转方向。
        space.browser.ascending.toggle()
        list.resort()
        #expect(list.items.map(\.displayName) == ["a.txt", "b.txt"])
    }

    @Test("粘贴到当前文件夹")
    func pasteIntoTargetFolder() async {
        let space = TestSpace()
        defer { space.cleanUp() }
        let source = space.makeFile("来源.txt")
        let target = space.makeFolder("目标")
        space.clipboard.copy([space.item(at: source)])

        let list = space.makeFileList(folder: target)
        await list.load()
        await list.paste()
        await list.load()

        #expect(list.errorMessage == nil)
        #expect(list.items.map(\.displayName) == ["来源.txt"])
    }

    // MARK: - 多选（与首页同一套语义）

    @Test("进多选会收起搜索，选中池只看这一层")
    func enteringSelectionClearsQuery() async {
        let space = TestSpace()
        defer { space.cleanUp() }
        space.makeFile("报告.txt")
        let sub = space.makeFolder("归档")
        space.makeFile("季度报告.txt", in: sub)

        let list = space.makeFileList()
        await list.load()
        list.query = "报告"
        await list.runSearch()
        #expect(list.isSearching)

        list.enterSelectionMode()

        #expect(!list.isSearching)
        #expect(list.selectionMode)
        #expect(list.selectedIDs.isEmpty)
        // 只剩当前这一层的条目，子目录里的「季度报告.txt」不在选中池里。
        #expect(Set(list.visibleItems.map(\.displayName)) == ["报告.txt", "归档"])
    }

    @Test("全选在「全选 / 清空」之间切换，以可见条目为准")
    func toggleSelectAllUsesVisibleItems() async {
        let space = TestSpace()
        defer { space.cleanUp() }
        space.makeFile("a.txt")
        space.makeFile("b.txt")

        let list = space.makeFileList()
        await list.load()
        list.enterSelectionMode()

        list.toggleSelectAll()
        #expect(list.allSelected)
        #expect(list.selectedItems.count == 2)

        list.toggleSelectAll()
        #expect(!list.allSelected)
        #expect(list.selectedIDs.isEmpty)
    }

    @Test("批量删除后退出多选，选中集合清空")
    func deleteSelectionClearsMode() async {
        let space = TestSpace()
        defer { space.cleanUp() }
        space.makeFile("a.txt")
        space.makeFile("b.txt")

        let list = space.makeFileList()
        await list.load()
        list.enterSelectionMode()
        list.toggleSelectAll()
        list.requestDeleteSelection()
        #expect(list.pendingBatchDelete)

        await list.deleteSelection()

        #expect(!list.selectionMode)
        #expect(list.selectedIDs.isEmpty)
        await list.load()
        #expect(list.items.isEmpty)
    }

    @Test("没有压缩包时批量解压给出提示，不建任务")
    func extractWithoutArchivesReportsError() async {
        let space = TestSpace()
        defer { space.cleanUp() }
        space.makeFile("a.txt")

        let list = space.makeFileList()
        await list.load()
        list.enterSelectionMode()
        list.toggleSelectAll()
        list.extractSelection()

        #expect(list.batchJob == nil)
        #expect(list.errorMessage != nil)
    }

    @Test("重新取数后，已经不存在的条目会退出选中集合")
    func loadPrunesStaleSelection() async {
        let space = TestSpace()
        defer { space.cleanUp() }
        let doomed = space.makeFile("a.txt")
        space.makeFile("b.txt")

        let list = space.makeFileList()
        await list.load()
        list.enterSelectionMode()
        list.toggleSelectAll()
        #expect(list.selectedIDs.count == 2)

        try? FileManager.default.removeItem(at: doomed)
        await list.load()

        #expect(list.selectedIDs.count == 1)
        #expect(list.selectedItems.map(\.displayName) == ["b.txt"])
    }
}
