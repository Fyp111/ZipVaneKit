import Foundation
import Testing
import ZipVaneCore
import ZipVaneFiles

@testable import ZipVaneKit

@MainActor
struct ArchiveLibraryTests {

    @Test("导入压缩包会复制进库并出现在列表里")
    func importCopiesIntoLibrary() throws {
        let docs = TempDocuments()
        defer { docs.cleanUp() }
        let source = docs.makeFile("外部包.zip", bytes: 32)
        let library = ArchiveLibrary(documents: docs.url.appendingPathComponent("App"))

        let item = try library.importArchive(from: source)

        #expect(item.name == "外部包.zip")
        #expect(library.items.count == 1)
        #expect(FileManager.default.fileExists(atPath: item.url.path))
        // 库内路径不能等于来源路径。
        #expect(item.url.path != source.path)
    }

    @Test("同名导入自动顺延，不覆盖已有压缩包")
    func importDeduplicatesNames() throws {
        let docs = TempDocuments()
        defer { docs.cleanUp() }
        let library = ArchiveLibrary(documents: docs.url.appendingPathComponent("App"))
        let a = docs.makeFile("包.zip", bytes: 16)
        let b = docs.makeFile("包.zip", bytes: 24)

        _ = try library.importArchive(from: a)
        let second = try library.importArchive(from: b)

        #expect(second.name == "包 2.zip")
        #expect(library.items.count == 2)
    }

    @Test("解压目标是「解压结果」这一层，不再给每个包建目录")
    func extractionDestinationIsSharedRoot() {
        let docs = TempDocuments()
        defer { docs.cleanUp() }
        let library = ArchiveLibrary(documents: docs.url.appendingPathComponent("App"))

        let destination = library.makeExtractionDestination()

        #expect(destination.standardizedFileURL == library.extractedRoot.standardizedFileURL)
        #expect(FileManager.default.fileExists(atPath: destination.path))
    }

    @Test("解压落点跟着包走：包在子目录就解到子目录，包在库就进解压结果")
    func extractionDestinationFollowsArchive() {
        let space = TestSpace()
        defer { space.cleanUp() }
        let folder = space.makeFolder("项目/素材")
        let inTree = space.makeFile("素材包.zip", in: folder, bytes: 16)
        let treeItem = ArchiveItem(
            url: inTree, name: "素材包.zip", size: 16, modified: Date(), format: .zip
        )
        #expect(FileOperations.canonicalPath(space.library.makeExtractionDestination(for: treeItem))
                == FileOperations.canonicalPath(folder))

        // 库里的包解在原地会写进一个界面上看不见的目录，所以退回「解压结果」。
        let inLibrary = ArchiveItem(
            url: space.library.archivesRoot.appendingPathComponent("库里的包.zip"),
            name: "库里的包.zip", size: 16, modified: Date(), format: .zip
        )
        #expect(FileOperations.canonicalPath(space.library.makeExtractionDestination(for: inLibrary))
                == FileOperations.canonicalPath(space.library.extractedRoot))
    }

    @Test("新建压缩包的重名处理")
    func proposedArchiveURLIsUnique() throws {
        let docs = TempDocuments()
        defer { docs.cleanUp() }
        let library = ArchiveLibrary(documents: docs.url.appendingPathComponent("App"))
        docs.makeFile("App/Archives/设计稿.zip", bytes: 1)

        let proposed = library.proposedArchiveURL(name: "设计稿", fileExtension: "zip")

        #expect(proposed.lastPathComponent == "设计稿 2.zip")
    }

    @Test("压缩包 Tab 只列出嗅探出格式的压缩包，改名图片不混入")
    func archivesTabFiltersNonArchives() throws {
        let space = TestSpace()
        defer { space.cleanUp() }
        // 一个真 ZIP（ArchiveWriter 写出真实结构，嗅探器认得出）。
        let destination = space.library.archivesRoot.appendingPathComponent("真包.zip")
        let writer = try ArchiveWriter(
            destination: destination,
            options: ArchiveWriteOptions(replaceExisting: true)
        )
        try writer.addData(Data("x".utf8), path: "a.txt")
        _ = try writer.finish()
        // 一个改名的图片：占着压缩包目录，但它不是压缩包。
        space.makeFile("kkds.jpg", in: space.library.archivesRoot, bytes: 64)
        space.library.reload()

        let model = space.makeArchives()

        #expect(space.library.items.count == 2)
        #expect(model.items.map(\.name) == ["真包.zip"])
        #expect(model.orderedItems.map(\.name) == ["真包.zip"])
    }

    @Test("空间根层散装的压缩包也进列表，非压缩包不混入")
    func rootLevelArchivesJoinLibrary() throws {
        let space = TestSpace()
        defer { space.cleanUp() }
        // 模拟「文件页根目录新建压缩包」：产物直接落在空间根，不在库里。
        let produced = space.root.appendingPathComponent("根目录包.zip")
        let writer = try ArchiveWriter(
            destination: produced,
            options: ArchiveWriteOptions(replaceExisting: true)
        )
        try writer.addData(Data("x".utf8), path: "a.txt")
        _ = try writer.finish()
        // 走导入路径的包在 Archives/ 里（真 ZIP，嗅探器认得出）。
        let imported = space.docs.url.appendingPathComponent("库里的包.zip")
        let libraryWriter = try ArchiveWriter(
            destination: imported,
            options: ArchiveWriteOptions(replaceExisting: true)
        )
        try libraryWriter.addData(Data("y".utf8), path: "b.txt")
        _ = try libraryWriter.finish()
        _ = try space.library.importArchive(from: imported)
        // 根层的普通文件不是压缩包。
        space.makeFile("照片.jpg", bytes: 32)

        space.library.reload()

        #expect(Set(space.library.items.map(\.name)) == ["根目录包.zip", "库里的包.zip"])
        #expect(Set(space.makeArchives().orderedItems.map(\.name)) == ["根目录包.zip", "库里的包.zip"])
    }

    @Test("清空解压结果只删 Extracted 里的东西，保留压缩包与目录本身")
    func clearExtractedKeepsArchives() async throws {
        let docs = TempDocuments()
        defer { docs.cleanUp() }
        let library = ArchiveLibrary(documents: docs.url.appendingPathComponent("App"))
        let archive = try library.importArchive(from: docs.makeFile("保留.zip", bytes: 8))
        let extracted = library.makeExtractionDestination()
        docs.makeFile("App/Extracted/解压出来的.txt")

        let result = await library.clearExtracted()

        #expect(result.removed + result.failed == 1)
        #expect(result.removed == 1)
        #expect(FileManager.default.fileExists(atPath: archive.url.path))
        #expect(FileManager.default.fileExists(atPath: extracted.path))
        #expect(!FileManager.default.fileExists(
            atPath: extracted.appendingPathComponent("解压出来的.txt").path))
    }
}
