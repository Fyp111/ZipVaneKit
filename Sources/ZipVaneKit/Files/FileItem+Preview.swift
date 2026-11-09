import Foundation
import ZipVaneFiles
import ZipVanePreview

extension FileItem {
    /// 列表种类 → 预览种类。
    ///
    /// 这条桥历史上是 `FilePreviewKind(rawValue: kind.id) ?? .binary`：靠两套
    /// 词表「碰巧长得一样」对齐，改名文件（id = "unknown"）会静默降级成
    /// `.binary`，新增种类也没有任何提示。现在分三层，且都是显式的：
    ///
    /// 1. 直通：App 层的 `FileKind(FilePreviewKind)` 会把预览词表原样写进 id
    ///    （markdown / propertyList / unsupported 只能这样传过来）；
    /// 2. 内置词表：对 `FileKind.Preset` 穷举——新增 preset 会编译失败；
    /// 3. 兜底：宿主自定义种类（`preset == nil`，id 即扩展名）按类目降级。
    public var previewKind: FilePreviewKind {
        if let direct = FilePreviewKind(rawValue: kind.id) {
            return direct
        }
        guard let preset = kind.preset else {
            return Self.fallbackPreviewKind(for: kind.category)
        }
        switch preset {
        case .folder: return .folder
        // 认不出 / 名字撒谎：预览层明确的「无可信渲染方式」，不是二进制。
        case .unknown: return .unsupported
        case .archive: return .archive
        case .office: return .office
        case .image: return .image
        case .video: return .video
        case .audio: return .audio
        case .pdf: return .pdf
        case .json: return .json
        case .xml: return .xml
        case .sourceCode: return .sourceCode
        case .csv: return .csv
        case .spreadsheet: return .csv
        case .presentation: return .office
        case .font: return .font
        case .database: return .database
        case .text: return .text
        case .binary: return .binary
        }
    }

    private static func fallbackPreviewKind(for category: FileKind.Category) -> FilePreviewKind {
        switch category {
        case .folder: return .folder
        case .archive: return .archive
        case .image: return .image
        case .document: return .text
        case .media, .other: return .binary
        }
    }
}
