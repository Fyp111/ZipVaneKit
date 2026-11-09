import Foundation
import Observation
import ZipVaneCore

import ZipVaneL10n
/// 首页的浏览形态。
public enum ViewMode: String, CaseIterable, Identifiable, Sendable {
    case list
    case grid

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .list: return L10n.tr("列表")
        case .grid: return L10n.tr("网格")
        }
    }

    public var symbolName: String {
        switch self {
        case .list: return "list.bullet"
        case .grid: return "square.grid.2x2"
        }
    }
}

/// 用户偏好：解压策略、校验开关、自动生成目录、默认视图。持久化在 `UserDefaults`。
///
/// 只负责「取值 + 落盘」，不关心谁来读；`extractOptions` 把解压相关的偏好
/// 合成为引擎参数，是偏好与核心库之间唯一的桥。
@MainActor
@Observable
public final class AppPreferences {

    public var overwrite: OverwritePolicy {
        didSet { defaults.set(overwrite.rawValue, forKey: Keys.overwrite) }
    }

    public var verifyChecksum: Bool {
        didSet { defaults.set(verifyChecksum, forKey: Keys.verify) }
    }

    /// 「自动生成目录」：解压时把产物统一收进一个以包名命名的目录。
    /// 默认打开；用户关掉后按存储值走，重装/新设备回到默认。
    public var autoContainer: Bool {
        didSet { defaults.set(autoContainer, forKey: Keys.autoContainer) }
    }

    public var viewMode: ViewMode {
        didSet { defaults.set(viewMode.rawValue, forKey: Keys.viewMode) }
    }

    public var extractOptions: ExtractOptions {
        ExtractOptions(
            overwrite: overwrite,
            flatten: false,
            verifyChecksum: verifyChecksum,
            wrapInFolder: autoContainer
        )
    }

    private enum Keys {
        static let overwrite = DefaultsKeys.Preferences.overwrite
        static let verify = DefaultsKeys.Preferences.verify
        static let autoContainer = DefaultsKeys.Preferences.autoContainer
        static let viewMode = DefaultsKeys.Preferences.viewMode
    }

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let stored = defaults.string(forKey: Keys.overwrite).flatMap(OverwritePolicy.init(rawValue:))
        self.overwrite = stored ?? .rename
        self.verifyChecksum = defaults.object(forKey: Keys.verify) as? Bool ?? true
        self.autoContainer = defaults.object(forKey: Keys.autoContainer) as? Bool ?? true
        let storedMode = defaults.string(forKey: Keys.viewMode).flatMap(ViewMode.init(rawValue:))
        self.viewMode = storedMode ?? .list
    }
}
