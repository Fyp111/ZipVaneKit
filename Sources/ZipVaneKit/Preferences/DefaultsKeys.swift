/// UserDefaults 键与空间目录名的唯一登记处。
///
/// 全部 `zipvane.*` 键集中在这里，新增持久化键先登记再使用；
/// `zipvane.language` 属于 ZipVaneL10n 包自身（`L10n.defaultsKey`），
/// 包之间不共享前缀常量，登记在此仅供全局查阅。
public enum DefaultsKeys {

    // MARK: - UserDefaults 键

    /// 演示包播种标记（DemoArchiveSeeder）。
    public static let demoSeeded = "zipvane.demoSeeded.v3"
    /// 搜索历史（SearchHistory）。
    public static let searchHistory = "zipvane.search.history"
    /// 文件浏览器状态键前缀（App 侧 FileBrowser 配置）。
    public static let fileBrowserPrefix = "zipvane.files"

    /// 用户偏好（AppPreferences）。
    public enum Preferences {
        public static let overwrite = "zipvane.overwrite"
        public static let verify = "zipvane.verifyChecksum"
        public static let autoContainer = "zipvane.autoContainer"
        public static let viewMode = "zipvane.viewMode"
    }

    // MARK: - Documents 下的内部目录名

    /// App 空间的内部目录名。App 的 `SpaceFolders` 与 `ArchiveLibrary`
    /// 共用这一份，改名只动这里。
    public enum SpaceFolders {
        /// 导入的压缩包存放目录。
        public static let archives = "Archives"
        /// 解压结果存放目录。
        public static let extracted = "Extracted"
    }
}
