import Foundation
import Testing
import ZipVaneCore
import ZipVaneFiles

@testable import ZipVaneKit

/// 解压任务：全量解压落盘、密码重试闭环、取消不留半成品。
/// 用 ArchiveWriter 造真实 ZIP，走的是和真机完全相同的引擎路径。
@MainActor
struct ExtractionJobTests {

    private func makeArchive(in space: TestSpace, name: String, encryption: ArchiveEncryption = .none) throws -> Archive {
        let url = space.docs.url.appendingPathComponent(name)
        let writer = try ArchiveWriter(
            destination: url,
            options: ArchiveWriteOptions(encryption: encryption, replaceExisting: true)        )
        try writer.addData(Data("root".utf8), path: "根目录.txt")
        try writer.addData(Data("aaa".utf8), path: "子目录/a.txt")
        try writer.addData(Data("bb".utf8), path: "子目录/b.txt")
        _ = try writer.finish()
        return try Archive(url: url)
    }

    private func makeJob(_ archive: Archive, destination: URL, password: String? = nil) -> ExtractionJob {
        ExtractionJob(
            archive: archive,
            entries: archive.entries,
            destination: destination,
            options: ExtractOptions(password: password)
        )
    }

    @Test("解压全部条目后结束，文件内容与原始字节一致")
    func extractsAllEntries() async throws {
        let space = TestSpace()
        defer { space.cleanUp() }
        let archive = try makeArchive(in: space, name: "普通.zip")
        let destination = space.docs.url.appendingPathComponent("输出")
        let job = makeJob(archive, destination: destination)

        #expect(job.phase == .confirming)
        #expect(job.totalBytes == Int64("root".utf8.count + "aaa".utf8.count + "bb".utf8.count))
        job.start()
        let finished = await waitUntil { job.phase == .finished }
        #expect(finished)
        #expect(job.progress == 1)
        #expect(job.result?.extractedEntries == 3)
        #expect(job.errorMessage == nil)
        #expect(String(data: try Data(contentsOf: destination.appendingPathComponent("根目录.txt")), encoding: .utf8) == "root")
        #expect(String(data: try Data(contentsOf: destination.appendingPathComponent("子目录/a.txt")), encoding: .utf8) == "aaa")
    }

    @Test("混合结构的包套一层包名：文件夹与散文件一起收进同一目录")
    func extractionKeepsArchiveStructure() async throws {
        let space = TestSpace()
        defer { space.cleanUp() }
        let url = space.docs.url.appendingPathComponent("混装.zip")
        let writer = try ArchiveWriter(
            destination: url,
            options: ArchiveWriteOptions(replaceExisting: true)
        )
        try writer.addData(Data("jpeg".utf8), path: "照片/a.jpg")
        try writer.addData(Data("txt".utf8), path: "说明.txt")
        _ = try writer.finish()

        let item = try space.library.importArchive(from: url)
        let job = try await space.coordinator.makeJob(for: item)
        job.start()
        #expect(await waitUntil { job.phase == .finished })

        let root = space.library.extractedRoot.appendingPathComponent("混装")
        #expect(FileManager.default.fileExists(
            atPath: root.appendingPathComponent("照片/a.jpg").path))
        #expect(FileManager.default.fileExists(
            atPath: root.appendingPathComponent("说明.txt").path))
        // 散文件不许摊到「解压结果」这一层。
        #expect(!FileManager.default.fileExists(
            atPath: space.library.extractedRoot.appendingPathComponent("说明.txt").path))
    }

    @Test("关掉「自动生成目录」时，子目录里的包就地还原、不额外套一层")
    func extractionLandsBesideTheArchive() async throws {
        let space = TestSpace()
        defer { space.cleanUp() }
        // 这条规则属于「原样还原」；「自动生成目录」默认打开，会另加一层，
        // 所以这里显式关掉，只验落点与不加层。
        space.preferences.autoContainer = false
        let folder = space.makeFolder("项目/素材")
        let url = folder.appendingPathComponent("素材包.zip")
        let writer = try ArchiveWriter(
            destination: url,
            options: ArchiveWriteOptions(replaceExisting: true)
        )
        // 压的是一个文件夹：包内只有这一棵子树，解出来就是它。
        try writer.addData(Data("jpeg".utf8), path: "图/a.jpg")
        _ = try writer.finish()

        // 文件树里的包不是库条目，直接构造一个来走协调器。
        let item = ArchiveItem(
            url: url, name: "素材包.zip", size: 0, modified: Date(), format: .zip
        )
        let job = try await space.coordinator.makeJob(for: item)
        #expect(FileOperations.canonicalPath(job.destination) == FileOperations.canonicalPath(folder))
        job.start()
        #expect(await waitUntil { job.phase == .finished })

        #expect(FileManager.default.fileExists(
            atPath: folder.appendingPathComponent("图/a.jpg").path))
        // 不再往「解压结果」里丢一份，也不多套一层「素材包」目录。
        #expect(!FileManager.default.fileExists(
            atPath: space.library.extractedRoot.appendingPathComponent("图/a.jpg").path))
        #expect(!FileManager.default.fileExists(
            atPath: folder.appendingPathComponent("素材包").path))
    }

    @Test("取消后回到确认态，公共解压目录不被删掉")
    func cancelResetsToConfirming() async throws {
        let space = TestSpace()
        defer { space.cleanUp() }
        let archive = try makeArchive(in: space, name: "取消.zip")
        // 目标目录现在是公共的「解压结果」，里面可能有别的包和用户文件，
        // 取消只能停下任务，不能整目录删。
        let destination = space.docs.url.appendingPathComponent("取消输出")
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        let sentinel = destination.appendingPathComponent("别人的文件.txt")
        try Data("keep".utf8).write(to: sentinel)
        let job = makeJob(archive, destination: destination)

        job.start()
        await waitUntil { job.phase == .running }
        job.cancel()

        #expect(job.phase == .confirming)
        #expect(job.progress == 0)
        try await Task.sleep(for: .milliseconds(300))
        #expect(FileManager.default.fileExists(atPath: sentinel.path))
    }

    @Test("加密包先弹密码框，错密码再弹，对密码解压成功")
    func encryptedPasswordFlow() async throws {
        let space = TestSpace()
        defer { space.cleanUp() }
        let archive = try makeArchive(in: space, name: "加密.zip", encryption: .zipCrypto(password: "1234"))
        let destination = space.docs.url.appendingPathComponent("加密输出")
        let job = makeJob(archive, destination: destination)

        job.start()
        #expect(await waitUntil { job.passwordPromptVisible })
        #expect(job.phase == .confirming)

        // 空密码直接忽略，弹窗保持原样。
        job.password = ""
        job.submitPassword()
        #expect(job.passwordPromptVisible)
        #expect(job.phase == .confirming)

        // 错密码：弹窗再次出现。
        job.password = "0000"
        job.submitPassword()
        #expect(await waitUntil(timeout: 3) { job.passwordPromptVisible })

        // 对密码：一次跑完。
        job.password = "1234"
        job.submitPassword()
        #expect(await waitUntil { job.phase == .finished })
        #expect(job.result?.extractedEntries == 3)
    }
}
