import Foundation
import Testing
import ZipVaneFiles

@testable import ZipVaneKit

/// 跨页面复用的文件动作：改名、删除、新建文件夹、粘贴，以及置顶迁移。
@MainActor
struct FileActionsTests {

    @Test("改名会移动文件，置顶跟着走")
    func renameKeepsPin() throws {
        let space = TestSpace()
        defer { space.cleanUp() }
        let source = space.makeFile("旧名.txt")
        space.browser.pin(source)

        let item = space.item(at: source)
        try space.actions.rename(item, to: "新名.txt")

        let target = space.root.appendingPathComponent("新名.txt")
        #expect(FileManager.default.fileExists(atPath: target.path))
        #expect(!FileManager.default.fileExists(atPath: source.path))
        #expect(space.browser.isPinned(target))
        #expect(!space.browser.isPinned(source))
    }

    @Test("改名失败会抛出错误，不会悄悄吞掉")
    func renameReportsConflict() {
        let space = TestSpace()
        defer { space.cleanUp() }
        let source = space.makeFile("a.txt")
        space.makeFile("b.txt")

        #expect(throws: FileOperationError.self) {
            try space.actions.rename(space.item(at: source), to: "b.txt")
        }
    }

    @Test("删除文件会连置顶一起清掉")
    func deleteClearsPin() async throws {
        let space = TestSpace()
        defer { space.cleanUp() }
        let source = space.makeFile("删我.txt")
        space.browser.pin(source)

        try await space.actions.delete(space.item(at: source))

        #expect(!FileManager.default.fileExists(atPath: source.path))
        #expect(!space.browser.isPinned(source))
    }

    @Test("批量删除返回失败数量，单项失败不影响其余")
    func batchDeleteCountsFailures() async {
        let space = TestSpace()
        defer { space.cleanUp() }
        let alive = space.makeFile("在.txt")
        let doomed = space.makeFile("亡.txt")
        // 目标已消失的项：删除会失败，但不应中断整批。
        let ghost = space.item(at: space.makeFile("鬼.txt"))
        try? FileManager.default.removeItem(atPath: ghost.url.path)

        let failures = await space.actions.delete([space.item(at: alive), space.item(at: doomed), ghost])

        #expect(failures == 1)
        #expect(!FileManager.default.fileExists(atPath: alive.path))
        #expect(!FileManager.default.fileExists(atPath: doomed.path))
    }

    @Test("新建文件夹会立即出现在下一次列举里")
    func createFolderInvalidates() throws {
        let space = TestSpace()
        defer { space.cleanUp() }

        try space.actions.createFolder(named: "新文件夹", in: space.root)

        #expect(space.browser.items(in: space.root).contains { $0.displayName == "新文件夹" })
    }

    @Test("粘贴结果透传给调用方")
    func pasteForwardsOutcome() async {
        let space = TestSpace()
        defer { space.cleanUp() }
        let source = space.makeFile("搬.txt")
        let target = space.makeFolder("目的地")
        space.clipboard.copy([space.item(at: source)])

        let outcome = await space.actions.paste(into: target)

        #expect(outcome.pasted == 1)
        #expect(outcome.failed == 0)
        #expect(space.clipboard.isEmpty)
    }
}
