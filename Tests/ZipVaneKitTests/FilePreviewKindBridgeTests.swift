import Foundation
import Testing
import ZipVaneFiles
import ZipVanePreview

@testable import ZipVaneKit

/// `FileKind.id` ↔ `FilePreviewKind` 的桥：两套词表曾靠「碰巧同名」对齐，
/// 这里把每一档的期望写成表，任何一边改词都会在这里红。
struct FilePreviewKindBridgeTests {

    private func item(_ kind: FileKind) -> FileItem {
        FileItem(
            url: URL(fileURLWithPath: "/tmp/example"),
            isDirectory: kind.category == .folder,
            size: 0,
            modified: Date(timeIntervalSince1970: 0),
            kind: kind
        )
    }

    private func kind(_ preset: FileKind.Preset) -> FileKind {
        FileKind(
            id: preset.rawValue,
            displayName: preset.rawValue,
            symbolName: "doc",
            category: .other,
            preset: preset
        )
    }

    @Test("内置词表逐档映射")
    func presetMapping() {
        let expected: [FileKind.Preset: FilePreviewKind] = [
            .folder: .folder,
            .unknown: .unsupported,
            .archive: .archive,
            .office: .office,
            .image: .image,
            .video: .video,
            .audio: .audio,
            .pdf: .pdf,
            .json: .json,
            .xml: .xml,
            .sourceCode: .sourceCode,
            .csv: .csv,
            .spreadsheet: .csv,
            .presentation: .office,
            .font: .font,
            .database: .database,
            .text: .text,
            .binary: .binary
        ]
        // 表必须覆盖全部 preset：新增种类时先在这里表态映射到哪儿。
        #expect(Set(expected.keys) == Set(FileKind.Preset.allCases))
        for preset in FileKind.Preset.allCases {
            #expect(item(kind(preset)).previewKind == expected[preset], "preset \(preset.rawValue)")
        }
    }

    @Test("改名文件落到 unsupported，不再冒充二进制")
    func unknownIsUnsupported() {
        let renamed = FileItem(
            url: URL(fileURLWithPath: "/tmp/photo.txt"),
            isDirectory: false,
            size: 1,
            modified: Date(timeIntervalSince1970: 0),
            kind: .unknown
        )
        #expect(renamed.previewKind == .unsupported)
    }

    @Test("预览词表经 id 直通（App 层的 FileKind(FilePreviewKind) 路径）")
    func previewVocabularyRoundTrip() {
        for preview in FilePreviewKind.allCases {
            let bridged = FileKind(
                id: preview.rawValue,
                displayName: preview.displayName,
                symbolName: preview.symbolName,
                category: .other
            )
            #expect(item(bridged).previewKind == preview, "preview \(preview.rawValue)")
        }
    }

    @Test("宿主自定义 id 按类目兜底")
    func customIDFallsBackByCategory() {
        let cases: [(FileKind.Category, FilePreviewKind)] = [
            (.folder, .folder),
            (.archive, .archive),
            (.image, .image),
            (.document, .text),
            (.media, .binary),
            (.other, .binary)
        ]
        for (category, preview) in cases {
            let custom = FileKind(
                id: "com.example.custom.\(category.rawValue)",
                displayName: "自定义",
                symbolName: "doc",
                category: category
            )
            #expect(item(custom).previewKind == preview, "category \(category.rawValue)")
        }
    }
}
