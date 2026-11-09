import CoreGraphics
import Foundation

/// 划选期间的格子位置表。
///
/// 存在的理由是 lazy 容器只上报**真正渲染出来**的行：贴边自动滚过去以后，划过的行已经
/// 被回收，`onPreferenceChange` 的字典里就没有它们了。若每次都只拿当前这一份去算命中，
/// 区间中间就会缺一段——表现正是「手指划过去了，但那几行没被选中（或没被取消）」。
///
/// 记住旧位置之所以可靠：格子上报的是**内容坐标**（命名空间内），滚动时格子的
/// 内容坐标不变，变的只是可视窗口。所以滚出屏幕的行用记下的位置仍然算得准。
public struct SelectionPaintFrames {

    private var known: [String: CGRect] = [:]
    /// 最近一次**完整**上报的在屏格子。lazy 容器每次上报的都是「这一帧渲染出来的
    /// 全部」，所以它是「屏幕上真实存在的格子」的权威快照。
    private var latest: [String: CGRect] = [:]

    public init() {}

    /// 收下这一帧新上报的格子；已经在表里的用新位置覆盖（布局变了要跟着变）。
    ///
    /// 只 merge 不重建：滚出屏幕的行会从 `frames` 里消失，但它在内容坐标里的位置
    /// 并没有变，留着才能让划过它的那一段不断档。
    public mutating func absorb(_ frames: [String: CGRect]) {
        latest = frames
        known.merge(frames) { _, new in new }
    }

    /// 新的一划：从「最近一次在屏的表」重建。
    ///
    /// 不沿用累积表，是为了丢掉上一划的残留——比如中途换了页面、数据变了，旧 id
    /// 还在表里的话，命中会把早已不存在的条目写进选中集合。
    public mutating func begin() {
        known = latest
    }

    public var cells: [SelectionPainting.Cell] {
        known.map { SelectionPainting.Cell(id: $0.key, frame: $0.value) }
    }

    public var count: Int { known.count }
}
