import Foundation
import Testing
import ZipVaneCore

@testable import ZipVaneKit

/// 「自动生成目录」走完整链路：导入到压缩包库 → 协调器准备任务 → 落盘。
/// 这条路径正是用户「导入的压缩包解压后没看到新目录」时走的那一条。
@MainActor
struct AutoContainerExtractionTests {

    /// 造一个「包里只有一个顶层文件夹」的包——最常见的结构，也是最容易
    /// 被误判成「已经是一个目录、不用加层」的那一种。
    private func makeNestedZip(in space: TestSpace, name: String) throws -> URL {
        let url = space.docs.url.appendingPathComponent(name)
        let writer = try ArchiveWriter(
            destination: url,
            options: ArchiveWriteOptions(replaceExisting: true)
        )
        try writer.addData(Data("aaa".utf8), path: "照片/a.txt")
        try writer.addData(Data("bbb".utf8), path: "照片/b.txt")
        _ = try writer.finish()
        return url
    }

    private func extract(_ item: ArchiveItem, in space: TestSpace) async throws -> URL {
        let job = try await space.coordinator.makeJob(for: item)
        job.start()
        let finished = await waitUntil { job.phase == .finished || job.phase == .failed }
        #expect(finished)
        #expect(job.errorMessage == nil)
        return job.destination
    }

    @Test("默认打开：导入的包解压后多出一层以包名命名的目录")
    func defaultCreatesContainer() async throws {
        let space = TestSpace()
        defer { space.cleanUp() }
        let item = try space.library.importArchive(from: makeNestedZip(in: space, name: "相册.zip"))
        #expect(space.preferences.autoContainer, "这个开关默认是打开的")

        let destination = try await extract(item, in: space)
        let wrapped = destination.appendingPathComponent("相册/照片/a.txt")
        #expect(FileManager.default.fileExists(atPath: wrapped.path))
        // 原来那个「照片」不该直接摊在解压结果里。
        #expect(!FileManager.default.fileExists(
            atPath: destination.appendingPathComponent("照片/a.txt").path))
    }

    @Test("关掉开关：维持原来的结构，不额外加层")
    func offKeepsStructure() async throws {
        let space = TestSpace()
        defer { space.cleanUp() }
        let item = try space.library.importArchive(from: makeNestedZip(in: space, name: "相册.zip"))
        space.preferences.autoContainer = false

        let destination = try await extract(item, in: space)
        #expect(FileManager.default.fileExists(
            atPath: destination.appendingPathComponent("照片/a.txt").path))
        #expect(!FileManager.default.fileExists(
            atPath: destination.appendingPathComponent("相册").path))
    }
}
