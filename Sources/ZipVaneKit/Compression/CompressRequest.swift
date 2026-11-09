import Foundation

/// 「开始压缩这些条目」的请求载荷。
///
/// 首页与文件夹页都会发起压缩，弹窗靠同一个可选值驱动；载荷放在共享层，
/// 两个页面就不会各造一个长得一样的结构（以前它嵌在 `HomeViewModel` 里，
/// 文件夹页就只能反过来依赖首页的模型）。
public struct CompressRequest: Identifiable, Sendable {
    public let urls: [URL]
    public var id: String { urls.first?.path ?? UUID().uuidString }

    public init(urls: [URL]) {
        self.urls = urls
    }
}
