import Foundation
import Testing
import ZipVaneCore
import ZipVaneFiles

@testable import ZipVaneKit

/// 新建压缩包表单的规则：来源去重与命名、格式限制（RAR 仅存储 / 不支持
/// 加密的格式自动关开关）、密码校验、启动后产物入库。
@MainActor
struct CompressViewModelTests {

    private func makeModel(_ space: TestSpace) -> CompressViewModel {
        CompressViewModel(library: space.library)
    }

    @Test("来源去重，包名默认取第一个来源（去扩展名）")
    func addDedupesAndNamesArchive() {
        let space = TestSpace()
        defer { space.cleanUp() }
        let model = makeModel(space)
        let file = space.makeFile("照片.png")

        model.add(urls: [file])
        model.add(urls: [file, space.makeFile("说明.txt")])

        #expect(model.sources.count == 2)
        #expect(model.archiveName == "照片")
        #expect(model.sources[0].name == "照片.png")
        #expect(!model.sources[0].isDirectory)
    }

    @Test("切到不支持加密的格式会关掉加密开关")
    func unsupportedEncryptionFormatDisablesToggle() {
        let space = TestSpace()
        defer { space.cleanUp() }
        let model = makeModel(space)
        model.encrypt = true

        model.format = .sevenZip

        #expect(model.encrypt == false)
    }

    @Test("TAR 没有压缩方式可选，ZIP / 7Z 有；默认停在「一般」")
    func compressionModeVisibilityAndDefault() {
        let space = TestSpace()
        defer { space.cleanUp() }
        let model = makeModel(space)

        #expect(model.compression == .normal)
        #expect(model.showsCompressionPicker)

        model.format = .tar
        #expect(model.showsCompressionPicker == false)
        #expect(model.compressionHint == "需要压缩请改用 ZIP 或 7Z")

        model.format = .zip
        #expect(model.showsCompressionPicker)
        #expect(model.compressionHint == model.compression.shortDescription)

        model.format = .sevenZip
        #expect(model.compressionHint == "BZIP2 实心打包，档位决定块大小")
    }

    @Test("三档落到不同的引擎参数上，且按界面顺序逐档更强")
    func compressionModeMapsToRealParameters() {
        // 界面顺序 = 标准 → 一般 → 强力，压缩强度也按这个顺序递增。
        #expect(CompressionMode.allCases == [.standard, .normal, .strong])
        #expect(CompressionMode.standard.deflateLevel == 1)
        #expect(CompressionMode.normal.deflateLevel == 6)
        #expect(CompressionMode.strong.deflateLevel == 9)
        // 7z 的标准档是 Copy（不压），bzip2BlockSize100k 用 0 表示。
        #expect(CompressionMode.standard.bzip2BlockSize100k == 0)
        #expect(CompressionMode.normal.bzip2BlockSize100k == 6)
        #expect(CompressionMode.strong.bzip2BlockSize100k == 9)
        #expect(CompressionMode.standard.deflateLevel < CompressionMode.normal.deflateLevel)
        #expect(CompressionMode.normal.deflateLevel < CompressionMode.strong.deflateLevel)
    }

    @Test("密码校验：空、过短、不一致都拦下，合法放行")
    func passwordIssueBranches() {
        let space = TestSpace()
        defer { space.cleanUp() }
        let model = makeModel(space)

        // 未开加密：永不校验。
        #expect(model.passwordIssue == nil)

        model.encrypt = true
        #expect(model.passwordIssue != nil)          // 空
        model.password = "abc"
        #expect(model.passwordIssue != nil)          // 少于 4 位
        model.password = "abcd"
        model.confirmation = "abce"
        #expect(model.passwordIssue != nil)          // 不一致
        model.confirmation = "abcd"
        #expect(model.passwordIssue == nil)
    }

    @Test("canStart 门控：没来源或密码不合法都不能开始")
    func canStartGates() {
        let space = TestSpace()
        defer { space.cleanUp() }
        let model = makeModel(space)

        #expect(!model.canStart)

        model.add(urls: [space.makeFile("a.txt")])
        #expect(model.canStart)

        model.encrypt = true
        #expect(!model.canStart)                     // 密码为空
        model.password = "1234"
        model.confirmation = "1234"
        #expect(model.canStart)
    }

    @Test("start 打包完成后 consumeFinishedArchive 把新包交回库")
    func startPacksAndFilesLibrary() async throws {
        let space = TestSpace()
        defer { space.cleanUp() }
        let model = makeModel(space)
        let source = space.makeFile("正文.txt", bytes: 4096)
        model.add(urls: [source])
        model.archiveName = "输出包"
        // 先算目标名再启动，否则 uniqueName 会让位成「输出包 2.zip」。
        let expected = space.library.proposedArchiveURL(name: "输出包", fileExtension: "zip")

        model.start()
        #expect(await waitUntil { model.job.phase == .finished })
        #expect(model.isWorking == false)

        let item = model.consumeFinishedArchive()
        // 临时目录在 /var 下，实际路径会带 /private 前缀，只比文件名。
        #expect(item?.url.lastPathComponent == expected.lastPathComponent)
        #expect(FileManager.default.fileExists(atPath: item?.url.path ?? ""))
    }

    @Test("未完成时 consumeFinishedArchive 返回 nil")
    func consumeBeforeFinishReturnsNil() {
        let space = TestSpace()
        defer { space.cleanUp() }
        let model = makeModel(space)
        model.add(urls: [space.makeFile("a.txt")])

        #expect(model.consumeFinishedArchive() == nil)
    }

    @Test("在子目录里压缩，产物就落在这个子目录，不进压缩包库")
    func startWritesIntoSourcesFolder() async throws {
        let space = TestSpace()
        defer { space.cleanUp() }
        let folder = space.root.appendingPathComponent("项目/素材", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let source = folder.appendingPathComponent("a.txt")
        try Data("hello".utf8).write(to: source)

        let model = CompressViewModel(library: space.library, destinationDirectory: folder)
        model.add(urls: [source])
        model.archiveName = "素材包"

        model.start()
        #expect(await waitUntil { model.job.phase == .finished })

        let produced = folder.appendingPathComponent("素材包.zip")
        #expect(FileManager.default.fileExists(atPath: produced.path))
        // 库（压缩包 Tab）里没有它——它属于文件树。
        space.library.reload()
        #expect(space.library.items.isEmpty)
        #expect(model.consumeFinishedArchive() == nil)
    }
}
