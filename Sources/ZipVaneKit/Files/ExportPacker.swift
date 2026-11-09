import Foundation
import ZipVaneCore

/// 导出链路的打包器：系统分享面板无法直接分享文件夹，
/// 所以目录导出先打包成临时 zip（App 退出后由系统自动清理）。
///
/// 归属说明：纯磁盘 + 压缩引擎工作，属于业务层，放在 `ZipVaneKit`；
/// 视图只负责调用与展示进度。
public enum ExportPacker {

    /// 把一个目录打包为同名 `.zip`，返回临时文件 URL。
    /// iCloud 占位文件先材料化，否则读字节会报 NSFileProviderError。
    ///
    /// 落进 `ZipVaneExport/` 子目录：设置页的「清理预览缓存」按 `ZipVane`
    /// 前缀白名单清 tmp/，裸放在 tmp/ 根下要么被误删（分享到一半文件没了）、
    /// 要么为了不误删就得把导出包排除在清理外（泄漏）。进白名单目录两全。
    /// 目录名唯一出处 `ZipVaneTemp.exportPack`。
    public nonisolated static func zipForExport(_ folder: URL) async throws -> URL {
        try await CloudMaterializer.materialize([folder], onProgress: { _ in })
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(ZipVaneTemp.exportPack, isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let target = root.appendingPathComponent(folder.lastPathComponent + ".zip")
        try? FileManager.default.removeItem(at: target)
        _ = try ArchiveWriter.create(
            at: target,
            // 导出优先「快」而不是「小」：标准档把已压内容直接存储、其余
            // deflate 1，用户点导出后几乎立刻能拿到分享面板。
            options: ArchiveWriteOptions(format: .zip, compression: .standard),
            items: [folder]
        )
        return target
    }
}
