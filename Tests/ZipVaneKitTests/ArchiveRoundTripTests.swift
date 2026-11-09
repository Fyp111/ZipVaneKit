import Foundation
import Testing
import ZipVaneCore
import ZipVaneFiles

@testable import ZipVaneKit

/// 压缩 → 解压的往返一致性：**压的是文件夹，解出来必须还是文件夹；
/// 压的是散文件，解出来必须还是散文件。**
///
/// 这条规则不靠「解压时猜」，而靠包内路径本身承载：打包时目录项以目录名
/// 开头（`照片/a.jpg`），解压就按包内结构原样还原。这里用真实引擎跑一遍
/// 往返，防止任何一端悄悄把顶层名字削掉。
@MainActor
struct ArchiveRoundTripTests {

    @Test("压缩文件夹：包内有顶层目录项，解压后还原文件夹")
    func folderStaysFolder() async throws {
        let space = TestSpace()
        defer { space.cleanUp() }

        let folder = space.makeFolder("照片")
        space.makeFile("a.jpg", in: folder)
        space.makeFile("Sub/b.jpg", in: folder)
        let empty = space.makeFolder("空目录", in: folder)
        _ = empty

        let archiveURL = space.root.appendingPathComponent("照片.zip")
        let writer = try ArchiveWriter(
            destination: archiveURL,
            options: ArchiveWriteOptions(replaceExisting: true)
        )
        try writer.add(folder)
        _ = try writer.finish()

        let archive = try Archive(url: archiveURL)
        let paths = Set(archive.entries.map(\.path))
        #expect(paths.contains("照片/"))
        #expect(paths.contains("照片/a.jpg"))
        #expect(paths.contains("照片/Sub/b.jpg"))
        #expect(paths.contains("照片/空目录/"))

        // 解到另一个干净的目录，看还原结果。
        let target = space.makeFolder("输出")
        let job = ExtractionJob(
            archive: archive,
            entries: archive.entries,
            destination: target,
            options: ExtractOptions()
        )
        job.start()
        #expect(await waitUntil { job.phase == .finished })

        let fm = FileManager.default
        #expect(fm.fileExists(atPath: target.appendingPathComponent("照片/a.jpg").path))
        #expect(fm.fileExists(atPath: target.appendingPathComponent("照片/Sub/b.jpg").path))
        #expect(fm.fileExists(atPath: target.appendingPathComponent("照片/空目录").path))
        // 顶层目录名不能被削掉：散到根上就是错的。
        #expect(!fm.fileExists(atPath: target.appendingPathComponent("a.jpg").path))
    }

    @Test("压缩散文件：包内没有多出来的目录，解压后也只有一个一个文件")
    func flatFilesStayFlat() async throws {
        let space = TestSpace()
        defer { space.cleanUp() }

        let a = space.makeFile("a.txt")
        let b = space.makeFile("b.txt")

        let archiveURL = space.root.appendingPathComponent("两个文件.zip")
        let writer = try ArchiveWriter(
            destination: archiveURL,
            options: ArchiveWriteOptions(replaceExisting: true)
        )
        try writer.add(a)
        try writer.add(b)
        _ = try writer.finish()

        let archive = try Archive(url: archiveURL)
        let names = Set(archive.entries.map(\.name))
        #expect(names == ["a.txt", "b.txt"])

        let target = space.makeFolder("输出")
        let job = ExtractionJob(
            archive: archive,
            entries: archive.entries,
            destination: target,
            options: ExtractOptions()
        )
        job.start()
        #expect(await waitUntil { job.phase == .finished })

        let fm = FileManager.default
        #expect(fm.fileExists(atPath: target.appendingPathComponent("a.txt").path))
        #expect(fm.fileExists(atPath: target.appendingPathComponent("b.txt").path))
        // 不该凭空多出以包名命名的目录。
        #expect(!fm.fileExists(atPath: target.appendingPathComponent("两个文件").path))
    }

    @Test("同一目录里压缩文件夹再解压：得到一个独立的新文件夹，原文件夹不被塞进副本")
    func folderCollisionGetsFreshFolder() async throws {
        let space = TestSpace()
        defer { space.cleanUp() }

        let source = space.makeFolder("照片")
        space.makeFile("a.jpg", in: source)
        space.makeFile("Sub/b.jpg", in: source)

        let archiveURL = space.root.appendingPathComponent("照片.zip")
        let writer = try ArchiveWriter(
            destination: archiveURL,
            options: ArchiveWriteOptions(replaceExisting: true)
        )
        try writer.add(source)
        _ = try writer.finish()

        // 走真实协调器：包在根目录 → 解到根目录，而根目录里「照片」正躺着。
        let item = ArchiveItem(
            url: archiveURL, name: "照片.zip", size: 0, modified: Date(), format: .zip
        )
        let job = try await space.coordinator.makeJob(for: item)
        job.start()
        #expect(await waitUntil { job.phase == .finished })

        let fm = FileManager.default
        let fresh = space.root.appendingPathComponent("照片 2")
        // 压的是文件夹，解出来必须是文件夹，里面结构完整。
        #expect(fm.fileExists(atPath: fresh.appendingPathComponent("a.jpg").path))
        #expect(fm.fileExists(atPath: fresh.appendingPathComponent("Sub/b.jpg").path))
        // 原文件夹保持原样：没有「a 2.jpg」，也没有空壳「Sub 2」。
        let original = Set((try? fm.contentsOfDirectory(atPath: source.path)) ?? [])
        #expect(original == ["Sub", "a.jpg"])
        let sub = Set((try? fm.contentsOfDirectory(
            atPath: source.appendingPathComponent("Sub").path)) ?? [])
        #expect(sub == ["b.jpg"])
        // 顶层不出现空目录残骸。
        let rootTop = Set((try? fm.contentsOfDirectory(atPath: space.root.path)) ?? [])
        #expect(!rootTop.contains("照片 2 2"))
    }

    @Test("关掉「自动生成目录」时，多个顶层文件夹各归各位、不额外套包名目录")
    func multipleFoldersStayFlat() async throws {
        let space = TestSpace()
        defer { space.cleanUp() }
        // 这条是「原样还原」的基线；开关默认打开会另加一层，故先关掉。
        space.preferences.autoContainer = false

        let archiveURL = space.root.appendingPathComponent("两套素材.zip")
        let writer = try ArchiveWriter(
            destination: archiveURL,
            options: ArchiveWriteOptions(replaceExisting: true)
        )
        try writer.addData(Data("a".utf8), path: "文档/说明.txt")
        try writer.addData(Data("b".utf8), path: "图片/封面.png")
        _ = try writer.finish()

        let item = ArchiveItem(
            url: archiveURL, name: "两套素材.zip", size: 0, modified: Date(), format: .zip
        )
        let job = try await space.coordinator.makeJob(for: item)
        job.start()
        #expect(await waitUntil { job.phase == .finished })

        let fm = FileManager.default
        #expect(fm.fileExists(atPath: space.root.appendingPathComponent("文档/说明.txt").path))
        #expect(fm.fileExists(atPath: space.root.appendingPathComponent("图片/封面.png").path))
        #expect(!fm.fileExists(atPath: space.root.appendingPathComponent("两套素材").path))
    }

    @Test("混合结构（文件夹 + 散文件）解压后整体落进一个以包名命名的文件夹")
    func mixedStructureGetsContainer() async throws {
        let space = TestSpace()
        defer { space.cleanUp() }

        // 和内置演示包同构：一个图片文件夹 + 几个散文件。
        let archiveURL = space.root.appendingPathComponent("混装.zip")
        let writer = try ArchiveWriter(
            destination: archiveURL,
            options: ArchiveWriteOptions(replaceExisting: true)
        )
        try writer.addData(Data("png".utf8), path: "精美图片/封面.png")
        try writer.addData(Data("txt".utf8), path: "说明.txt")
        try writer.addData(Data("mp4".utf8), path: "演示.mp4")
        _ = try writer.finish()

        let item = ArchiveItem(
            url: archiveURL, name: "混装.zip", size: 0, modified: Date(), format: .zip
        )
        let job = try await space.coordinator.makeJob(for: item)
        job.start()
        #expect(await waitUntil { job.phase == .finished })

        let fm = FileManager.default
        let container = space.root.appendingPathComponent("混装")
        #expect(fm.fileExists(atPath: container.appendingPathComponent("精美图片/封面.png").path))
        #expect(fm.fileExists(atPath: container.appendingPathComponent("说明.txt").path))
        #expect(fm.fileExists(atPath: container.appendingPathComponent("演示.mp4").path))
        // 散文件不许摊到包所在的目录里。
        #expect(!fm.fileExists(atPath: space.root.appendingPathComponent("说明.txt").path))
        #expect(!fm.fileExists(atPath: space.root.appendingPathComponent("精美图片").path))
    }

    @Test("关掉「自动生成目录」时，散文件只重命名冲突文件，不额外套文件夹")
    func fileCollisionOnlyRenamesFiles() async throws {
        let space = TestSpace()
        defer { space.cleanUp() }
        // 同上：验的是「原样还原」这条基线。
        space.preferences.autoContainer = false

        let a = space.makeFile("a.txt")
        let b = space.makeFile("b.txt")
        let archiveURL = space.root.appendingPathComponent("两个文件.zip")
        let writer = try ArchiveWriter(
            destination: archiveURL,
            options: ArchiveWriteOptions(replaceExisting: true)
        )
        try writer.add(a)
        try writer.add(b)
        _ = try writer.finish()

        let item = ArchiveItem(
            url: archiveURL, name: "两个文件.zip", size: 0, modified: Date(), format: .zip
        )
        let job = try await space.coordinator.makeJob(for: item)
        job.start()
        #expect(await waitUntil { job.phase == .finished })

        let fm = FileManager.default
        #expect(fm.fileExists(atPath: space.root.appendingPathComponent("a 2.txt").path))
        #expect(fm.fileExists(atPath: space.root.appendingPathComponent("b 2.txt").path))
        #expect(!fm.fileExists(atPath: space.root.appendingPathComponent("两个文件").path))
    }
}
