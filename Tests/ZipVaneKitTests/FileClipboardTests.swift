import Foundation
import Testing
import ZipVaneFiles

@testable import ZipVaneKit

/// 应用级剪贴板：复制、剪切、同名顺延、失败保留。
@MainActor
struct FileClipboardTests {

    @Test("复制粘贴保留内容并在同名时顺延")
    func copyPastesWithUniqueName() async throws {
        let space = TestSpace()
        defer { space.cleanUp() }
        let source = space.makeFile("报告.txt", bytes: 12)
        let target = space.makeFolder("归档")
        space.makeFile("归档/报告.txt", bytes: 3)

        space.clipboard.copy([space.item(at: source)])
        let outcome = await space.clipboard.paste(into: target)

        #expect(outcome == FileClipboard.Outcome(pasted: 1, failed: 0))
        // 原有文件不被覆盖，新文件叫「报告 2.txt」。
        #expect(FileManager.default.fileExists(atPath: target.appendingPathComponent("报告 2.txt").path))
        let original = target.appendingPathComponent("报告.txt")
        #expect(try Data(contentsOf: original).count == 3)
        // 复制后源文件仍在。
        #expect(FileManager.default.fileExists(atPath: source.path))
        #expect(space.clipboard.isEmpty)
    }

    @Test("剪切粘贴后源文件消失")
    func cutMovesFile() async throws {
        let space = TestSpace()
        defer { space.cleanUp() }
        let source = space.makeFile("移动.txt", bytes: 20)
        let target = space.makeFolder("目的地")

        space.clipboard.cut([space.item(at: source)])
        #expect(space.clipboard.mode == .cut)
        let outcome = await space.clipboard.paste(into: target)

        #expect(outcome.pasted == 1)
        #expect(!FileManager.default.fileExists(atPath: source.path))
        #expect(FileManager.default.fileExists(atPath: target.appendingPathComponent("移动.txt").path))
    }

    @Test("剪切到原文件夹视为已完成，不报失败")
    func cutIntoSameFolderIsNoop() async {
        let space = TestSpace()
        defer { space.cleanUp() }
        let source = space.makeFile("原地.txt")

        space.clipboard.cut([space.item(at: source)])
        let outcome = await space.clipboard.paste(into: space.root)

        #expect(outcome == FileClipboard.Outcome(pasted: 0, failed: 0))
        #expect(FileManager.default.fileExists(atPath: source.path))
        #expect(space.clipboard.isEmpty)
    }

    @Test("粘贴失败的项留在剪贴板里可以重试")
    func failedPasteKeepsItems() async {
        let space = TestSpace()
        defer { space.cleanUp() }
        let source = space.makeFile("留下.txt")

        space.clipboard.copy([space.item(at: source)])
        // 目标目录不存在：复制一定失败。
        let missing = space.docs.url.appendingPathComponent("不存在", isDirectory: true)
        let outcome = await space.clipboard.paste(into: missing)

        #expect(outcome == FileClipboard.Outcome(pasted: 0, failed: 1))
        #expect(space.clipboard.items.count == 1)
        // 源文件毫发无损。
        #expect(FileManager.default.fileExists(atPath: source.path))
    }

    @Test("空选择不清空已有剪贴板")
    func emptySelectionKeepsClipboard() {
        let space = TestSpace()
        defer { space.cleanUp() }
        space.clipboard.copy([space.item(at: space.makeFile("a.txt"))])

        space.clipboard.copy([])

        #expect(space.clipboard.items.count == 1)
        #expect(space.clipboard.mode == .copy)
    }
}
