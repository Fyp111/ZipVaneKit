import CryptoKit
import Foundation
import Observation

/// 内置演示包的播种器。
///
/// 独立成类型（而不是塞进 `ArchiveLibrary`），因为它的输入是「App bundle 里
/// 的某个文件」——这是 App 才有的概念。测试可以传任意 URL，库本身也不必
/// 依赖 `Bundle.main`。
///
/// 自愈逻辑：只看播种标记不够。重装 App 不会清空 Documents，早先版本种下的
/// 演示包会一直留着；所以每次启动都对已安装副本与 bundled 副本做 SHA256
/// 比对，不一致就替换。演示包约 1 MB（含 5 秒音视频），这个代价可以忽略。
public struct DemoArchiveSeeder {

    public let bundledURL: URL?
    public let defaults: UserDefaults
    public let key: String

    public init(
        bundledURL: URL?,
        defaults: UserDefaults = .standard,
        key: String = DefaultsKeys.demoSeeded
    ) {
        self.bundledURL = bundledURL
        self.defaults = defaults
        self.key = key
    }

    public func seed(into archivesRoot: URL) {
        guard let bundledURL else { return }
        let target = archivesRoot.appendingPathComponent(bundledURL.lastPathComponent)

        var needsSeed = !defaults.bool(forKey: key)
        if !needsSeed {
            needsSeed = Self.hash(of: bundledURL) != Self.hash(of: target)
        }
        guard needsSeed else { return }

        // 先写标记：复制失败也不该每次启动重试。
        defaults.set(true, forKey: key)
        let fileManager = FileManager.default
        try? fileManager.removeItem(at: target)
        try? fileManager.copyItem(at: bundledURL, to: target)
    }

    private static func hash(of url: URL) -> String {
        guard let data = try? Data(contentsOf: url) else { return "missing" }
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
