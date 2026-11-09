import Foundation
import Testing
import ZipVaneCore
import ZipVaneFiles

@testable import ZipVaneKit

/// 改名的文件：图标/徽标、压缩包 Tab、解压预检必须说同一件事。
@MainActor
struct RenamedFileTests {

    private let png: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A] + [0x00, 0x00, 0x00, 0x0D]

    private func writePNG(_ name: String, in folder: URL) throws -> URL {
        let url = folder.appendingPathComponent(name)
        try Data(png).write(to: url)
        return url
    }

    @Test("图片改名 .zip：格式判定为 nil，不进压缩包 Tab")
    func renamedImageIsNotAnArchive() throws {
        let space = TestSpace()
        defer { space.cleanUp() }
        let url = try writePNG("笔记截图.zip", in: space.library.archivesRoot)

        #expect(ArchiveLibrary.detectFormat(url: url) == nil)

        space.library.reload()
        #expect(space.makeArchives().items.isEmpty)
        // 首页仍然要能看到它（不能被过滤掉）。
        #expect(space.library.items.map(\.name) == ["笔记截图.zip"])
    }

    @Test("改名文件在列表里是「未知文件」，但仍保留解压入口")
    func renamedEntryIsUnknownButKeepsExtractionEntry() throws {
        let space = TestSpace()
        defer { space.cleanUp() }
        let url = try writePNG("笔记截图.zip", in: space.library.archivesRoot)
        space.library.reload()
        let item = try #require(space.library.items.first)

        let entry = LibraryEntry(archive: item)

        #expect(entry.item.kind.isUnknown, "图标与徽标必须是未知文件")
        #expect(entry.archiveFormat == nil, "不能给出 ZIP 徽标")
        #expect(entry.isArchive, "扩展名是压缩包，仍给解压入口")
    }

    @Test("改名的 .zip 单击解压：直接报「文件已损坏」，不弹确认")
    func extractionPreflightRejectsRenamedFile() throws {
        let space = TestSpace()
        defer { space.cleanUp() }
        let url = try writePNG("笔记截图.zip", in: space.root)
        let item = space.item(at: url)

        let model = FileRowActionsModel(
            browser: space.browser,
            actions: space.actions,
            clipboard: space.clipboard,
            coordinator: space.coordinator
        )
        model.requestExtraction(LibraryEntry(item: item))

        #expect(model.pendingExtract == nil)
        #expect(model.errorMessage?.isEmpty == false)
    }

    @Test("真压缩包仍然走确认弹窗")
    func realArchiveStillAsksForConfirmation() throws {
        let space = TestSpace()
        defer { space.cleanUp() }
        let destination = space.root.appendingPathComponent("真包.zip")
        let writer = try ArchiveWriter(
            destination: destination,
            options: ArchiveWriteOptions(replaceExisting: true)
        )
        try writer.addData(Data("x".utf8), path: "a.txt")
        _ = try writer.finish()

        let item = space.item(at: destination)
        #expect(item.kind.category == .archive)

        let model = FileRowActionsModel(
            browser: space.browser,
            actions: space.actions,
            clipboard: space.clipboard,
            coordinator: space.coordinator
        )
        model.requestExtraction(LibraryEntry(item: item))

        #expect(model.pendingExtract != nil)
        #expect(model.errorMessage == nil)
    }
}
