import Foundation
import Testing

@testable import ZipVaneKit

/// 搜索 / 列表里的「位置」文案：`Archives`、`Extracted` 是实现细节目录，
/// 首页把它们平铺掉了，路径里也不能出现。
struct SpacePathTests {

    private let root = URL(fileURLWithPath: "/Users/x/Documents", isDirectory: true)

    private func path(_ absolute: String, internalFolders: [String] = ["Archives", "Extracted"]) -> String {
        SpacePath.relative(
            for: URL(fileURLWithPath: absolute),
            root: root,
            internalFolders: internalFolders
        )
    }

    @Test("根上的文件没有位置可显示")
    func rootFileHasNoPath() {
        #expect(path("/Users/x/Documents/产品介绍.docx") == "")
    }

    @Test("普通子文件夹只报文件夹名")
    func plainFolder() {
        #expect(path("/Users/x/Documents/精美图片/海边.jpg") == "精美图片")
    }

    @Test("解压结果里的文件不显示 Extracted")
    func extractedIsFlattened() {
        #expect(path("/Users/x/Documents/Extracted/解压专家压缩示例/产品介绍.docx") == "解压专家压缩示例")
    }

    @Test("解压结果的散文件等同于放在根上")
    func extractedLooseFile() {
        #expect(path("/Users/x/Documents/Extracted/产品介绍.docx") == "")
    }

    @Test("压缩包库里的包也不显示 Archives")
    func archivesIsFlattened() {
        #expect(path("/Users/x/Documents/Archives/演示包.zip") == "")
    }

    @Test("深层目录保留相对层级")
    func nestedFolders() {
        #expect(path("/Users/x/Documents/归档/2026/报告.txt") == "归档/2026")
    }

    @Test("不在空间里的文件不报位置")
    func outsideSpace() {
        #expect(path("/tmp/别的.txt") == "")
    }

    /// 文件夹页的搜索以「当前这一层」为基准：标题已经报过目录名，行内不再重复。
    @Test("以子目录为基准时只报它下面的层级")
    func relativeToSubfolder() {
        let folder = URL(fileURLWithPath: "/Users/x/Documents/项目", isDirectory: true)
        func scoped(_ absolute: String) -> String {
            SpacePath.relative(
                for: URL(fileURLWithPath: absolute),
                root: folder,
                internalFolders: ["Archives", "Extracted"]
            )
        }
        #expect(scoped("/Users/x/Documents/项目/报告.txt") == "")
        #expect(scoped("/Users/x/Documents/项目/归档/季度报告.txt") == "归档")
        #expect(scoped("/Users/x/Documents/项目/归档/2026/报告.txt") == "归档/2026")
        // 反过来的方向不成立：别处的文件不该被算成「就在本层」。
        #expect(scoped("/Users/x/Documents/别处/报告.txt") == "")
    }

    @MainActor
    @Test("ArchiveLibrary 的展示路径与空间根一致")
    func libraryUsesSpaceRoot() {
        let space = TestSpace()
        defer { space.cleanUp() }
        let deep = space.library.extractedRoot
            .appendingPathComponent("示例", isDirectory: true)
            .appendingPathComponent("a.txt")

        // 测试里 `root` 是文档目录下的子目录，空间根取文档目录本身。
        #expect(space.library.displayPath(for: deep, relativeTo: space.docs.url) == "示例")
    }
}
