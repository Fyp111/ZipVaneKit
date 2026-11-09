import Foundation

import ZipVaneCore
import ZipVaneFiles
import ZipVaneL10n
import ZipVaneLog

/// 面向用户的错误文案唯一出口。
///
/// 直接弹 `error.localizedDescription` 有两个问题：一是系统错误描述跟随
/// **系统语言**而不是 App 内选定的运行时语言；二是很多域错误把沙盒路径、
/// 底层字符串整段带出来（「The file couldn't be opened because it isn't in
/// the correct format. /private/var/mobile/…」）。这里把常见错误归到几句
/// L10n 文案，映射不了的降级为通用文案——细节走日志，不走弹窗。
///
/// 全仓只有这一处可以把 `Error` 变成用户文案：`ArchiveError.dialogMessage`
/// 是引擎侧默认文案（仅供这里转调），`CloudMaterializer.friendlyMessage`
/// 已并入此处（iCloud 域错误见下），视图与模型一律调 `text(for:)`。
public enum FileErrorPresent {

    /// 弹窗 / 提示条用的那句话。
    public static func text(for error: Error) -> String {
        if error is CancellationError { return L10n.tr("操作已取消") }
        if let archiveError = error as? ArchiveError { return archiveError.dialogMessage }
        // 文件层自带用户文案（改名/移动/已存在…），直接取，不再套系统描述。
        if let fileError = error as? FileOperationError {
            return fileError.errorDescription ?? L10n.tr("操作失败，请重试")
        }

        let nsError = error as NSError
        if nsError.domain == NSFileProviderErrorDomainName {
            return L10n.tr(
                "云端文件暂时无法读取（错误代码 %lld）。请确认网络可用后重试，或先在「文件」App 中打开该文件。",
                nsError.code
            )
        }
        if nsError.domain == NSURLErrorDomain {
            return urlErrorText(code: URLError.Code(rawValue: nsError.code))
        }
        if nsError.domain == NSCocoaErrorDomain {
            return cocoaErrorText(code: CocoaError.Code(rawValue: nsError.code))
        }
        LogWarning("未映射的错误 \(nsError.domain)(\(nsError.code))：\(nsError.localizedDescription)")
        return L10n.tr("操作失败，请重试")
    }

    /// `NSFileProviderErrorDomain`：iCloud 驱动错误的域标识（Foundation 没有
    /// 导出常量，只有字符串）。
    private static let NSFileProviderErrorDomainName = "NSFileProviderErrorDomain"

    /// iCloud / 网络类失败：材料化下载是这里最常见的来源。
    private static func urlErrorText(code: URLError.Code) -> String {
        switch code {
        case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost, .timedOut:
            return L10n.tr("网络不可用，请检查网络后重试")
        case .cancelled:
            return L10n.tr("操作已取消")
        default:
            return L10n.tr("下载失败，请稍后重试")
        }
    }

    private static func cocoaErrorText(code: CocoaError.Code) -> String {
        switch code {
        case .fileNoSuchFile, .fileReadNoSuchFile, .fileReadInvalidFileName:
            return L10n.tr("找不到文件")
        case .fileReadNoPermission, .fileWriteNoPermission:
            return L10n.tr("没有访问权限")
        case .fileWriteFileExists:
            return L10n.tr("已存在同名文件")
        case .fileReadTooLarge:
            return L10n.tr("文件过大，无法处理")
        case .fileReadUnknown, .fileWriteUnknown, .fileReadCorruptFile, .fileWriteInvalidFileName:
            return L10n.tr("文件无法读取，可能已损坏")
        // NSFileWriteOutOfSpaceError 在 Swift 的 CocoaError.Code 里没有成员名，
        // 只能按原始值匹配。
        case CocoaError.Code(rawValue: 640):
            return L10n.tr("存储空间不足，请清理后重试")
        default:
            return L10n.tr("操作失败，请重试")
        }
    }
}
