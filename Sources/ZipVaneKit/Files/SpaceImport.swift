import Foundation
import ZipVaneFiles

import ZipVaneL10n
/// 把外部内容落进 ZipVane 空间的唯一入口：取一个可用名，然后写入。
///
/// 它不关心内容来自相册、相机、扫描还是剪贴板——来源适配在 App 的 Picker
/// 桥接里，落盘规则只有这一份。
public enum SpaceImport {

    /// 复制一个外部文件进 `folder`。调用方负责安全作用域的获取与释放。
    @discardableResult
    public static func importFile(at url: URL, into folder: URL) throws -> URL {
        let name = FileOperations.uniqueName(proposed: url.lastPathComponent, in: folder)
        let target = folder.appendingPathComponent(name)
        try FileManager.default.copyItem(at: url, to: target)
        return target
    }

    /// 写入一段二进制（相册图片、扫描页、拍摄照片、粘贴内容…）。
    @discardableResult
    public static func write(_ data: Data, name: String, into folder: URL) throws -> URL {
        let unique = FileOperations.uniqueName(proposed: name, in: folder)
        let target = folder.appendingPathComponent(unique)
        try data.write(to: target, options: .atomic)
        return target
    }

    /// 新建文本：`name` 不带扩展名时自动补 `.txt`，重名自动顺延。
    @discardableResult
    public static func createTextFile(into folder: URL, name: String? = nil) throws -> URL {
        var proposed = normalized(name) ?? L10n.tr("新建文本.txt")
        if (proposed as NSString).pathExtension.isEmpty { proposed += ".txt" }
        return try write(Data(), name: proposed, into: folder)
    }

    /// 新建目录：重名自动顺延。
    @discardableResult
    public static func createFolder(into folder: URL, name: String? = nil) throws -> URL {
        let proposed = normalized(name) ?? L10n.tr("新建目录")
        let unique = FileOperations.uniqueName(proposed: proposed, in: folder)
        return try FileOperations.createFolder(named: unique, in: folder)
    }

    /// 相册资源没有可靠文件名时用它生成：`图片 20261028-154309.jpg`。
    public static func datedName(prefix: String, ext: String) -> String {
        "\(prefix) \(timestamp()).\(ext)"
    }

    /// `20261028-154309` 形式的时间戳，供导入类文件命名。
    public static func timestamp(_ date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter.string(from: date)
    }

    private static func normalized(_ name: String?) -> String? {
        guard let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else { return nil }
        return trimmed
    }
}
