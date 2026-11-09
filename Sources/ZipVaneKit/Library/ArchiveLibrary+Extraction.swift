import Foundation
import ZipVaneFiles

/// 解压落盘的规则。
///
/// **两个「就地」**：
/// 1. 压缩包在文件树里（子目录、根目录都算）→ 解到**包所在的这一层**。
///    在「项目/素材」里解压，产物就出现在「项目/素材」里，和 Finder 的解压
///    一致；用户不会再遇到「解压完了却在别的地方」。
/// 2. 压缩包还在隐藏的「压缩包库」里（从压缩包 Tab 导入的那些）→ 落到
///    `Documents/解压结果`，首页会把这个目录的内容平铺展示。否则产物会写进
///    一个在界面上看不见的目录。
///
/// 包内结构原样还原，不多套一层：包里有文件夹就得到那个文件夹，包里全散文件
/// 就直接得到那些文件，多个文件夹各归各位。**混装**（顶层既有文件夹又有散
/// 文件）例外——不兜一层的话文件夹和散文件会一起摊在当前目录，用户看到的是
/// 「文件怎么散落一地」，所以这时套一层以包名命名的目录（macOS 归档实用工具
/// 同样这么做）。判断逻辑在 `ZipVaneCore/Support/ExtractionLayout.swift`。
///
/// 代价是解压目标可能是**已经存在**的目录：取消时不能整删（里面还有别的
/// 文件），同名文件按用户偏好自动改名（默认保留两者）。
extension ArchiveLibrary {

    /// 解压根目录（压缩包库里的包、以及批量解压的兜底落点）。
    public func makeExtractionDestination() -> URL {
        try? FileManager.default.createDirectory(
            at: extractedRoot, withIntermediateDirectories: true)
        return extractedRoot
    }

    /// 这个包该解到哪：包所在目录；包在隐藏库里时退回「解压结果」。
    public func makeExtractionDestination(for item: ArchiveItem) -> URL {
        let parent = item.url.deletingLastPathComponent()
        if FileOperations.canonicalPath(parent) == FileOperations.canonicalPath(archivesRoot) {
            return makeExtractionDestination()
        }
        return parent
    }
}
