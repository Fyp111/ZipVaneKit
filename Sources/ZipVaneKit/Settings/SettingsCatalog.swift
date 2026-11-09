import Foundation

/// 设置页的一项设置。
///
/// 这里只有「有哪几项」，不含任何视图信息：行怎么画、用哪个图标、是不是
/// 开关，都在视图层的 `SettingsItemRow` 里。所以这个文件可以留在
/// ZipVaneKit（不依赖 SwiftUI，门禁 R1），也可以直接单测。
///
/// 新增一项设置要改三处：这里加 case、`SettingsCatalog` 里加一行、
/// 渲染器里加一个分支。分隔线和顺序在目录里，不会再漏。
public enum SettingsItem: String, CaseIterable, Identifiable, Sendable {
    case overwrite
    case verifyChecksum
    case autoContainer
    case viewMode
    case language
    case archiveCount
    case cacheSize
    case clearCache
    case cleanExtracted
    case version
    case privacy

    public var id: String { rawValue }

    /// 行标题的 L10n 键（= 简中源文案）。
    ///
    /// 存键而不是译文：目录是 `static let`，首次访问就固化了；存译文的话
    /// 切语言之后这几行不会跟着变。
    public var titleKey: String {
        switch self {
        case .overwrite: return "同名文件"
        case .verifyChecksum: return "校验完整性（CRC）"
        case .autoContainer: return "自动生成目录"
        case .viewMode: return "默认视图"
        case .language: return "语言"
        case .archiveCount: return "已导入"
        case .cacheSize: return "预览缓存"
        case .clearCache: return "清理预览缓存"
        case .cleanExtracted: return "清空已解压内容"
        case .version: return "版本"
        case .privacy: return "隐私政策"
        }
    }
}

/// 一个设置分区：标题 + 内容 + 是否带一次性提示。
///
/// 分区的排列顺序就是 `SettingsCatalog.sections` 的数组顺序，视图直接
/// `ForEach` 它，不再手写 `extractionSection` / `generalSection` 这些
/// 私有属性。
public struct SettingsSectionSpec: Identifiable, Sendable {

    public enum Content: Sendable {
        /// 通用行列表：行与行之间由渲染器自动插分隔线。
        case items([SettingsItem])
        /// 「格式支持」矩阵：每行来自 `ArchiveFormat.allCases`，不是固定枚举，
        /// 所以整块交给专用的 `SettingsFormatSection`。
        case formatMatrix
    }

    public let id: String
    public let titleKey: String
    public let content: Content
    /// 分区末尾是否显示一次性操作提示（存储分区清理后的「已清理…」）。
    public let showsNotice: Bool

    public init(
        id: String,
        titleKey: String,
        content: Content,
        showsNotice: Bool = false
    ) {
        self.id = id
        self.titleKey = titleKey
        self.content = content
        self.showsNotice = showsNotice
    }
}

/// 设置页的目录：这一页有哪些分区、分区里有哪些行、顺序如何。
///
/// 页面本体只剩一句 `ForEach(SettingsCatalog.sections)`。改顺序、删一行、
/// 插一行，都在这个数组里完成，不用再去视图里确认分隔线有没有漏。
public enum SettingsCatalog {

    public static let sections: [SettingsSectionSpec] = [
        SettingsSectionSpec(
            id: "extraction",
            titleKey: "解压偏好",
            content: .items([.viewMode, .overwrite, .verifyChecksum, .autoContainer])
        ),
        SettingsSectionSpec(
            id: "language",
            titleKey: "语言",
            content: .items([.language])
        ),
        SettingsSectionSpec(
            id: "storage",
            titleKey: "存储",
            content: .items([.archiveCount, .cacheSize, .clearCache, .cleanExtracted]),
            showsNotice: true
        ),
        SettingsSectionSpec(
            id: "formats",
            titleKey: "格式支持",
            content: .formatMatrix
        ),
        // 「隐私政策」是 App 内页（`PrivacyPolicySheet`），正文随包，不跳浏览器：
        // 线上那套页在 doc.calfacc.top，只有 HTTP 且证书不匹配。用户条款还没
        // 到必要的时候，等它上线再按同一模式补 `terms`。
        SettingsSectionSpec(
            id: "about",
            titleKey: "关于",
            content: .items([.version, .privacy])
        ),
    ]
}