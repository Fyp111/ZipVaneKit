import CoreGraphics
import Foundation

/// 一次「按下」的生命周期：按下 → 划 → 松手。
///
/// 存在的唯一理由是**松手事件可能收不到**：SwiftUI 的 sequenced 手势在滚动锁切换、
/// 视图重算时偶尔不送 `onEnded`，UIKit 侧取消触摸也一样。丢了之后如果直接复用上一划的
/// `SelectionPaintStroke`，新的一划就会带着**上一划的起始快照和模式**继续算，于是出现
/// 两个症状：
///
/// - 模式时对时错——按在已选中的格子上，有时取消、有时又变成加选；
/// - 刚划上的格子突然没了——新一划的 `baseline` 是第一次按下时的旧集合，一写回去就把
///   上一划的成果整个覆盖掉。
///
/// 判据是**按下点**：同一次按下在手势里 `startLocation` 恒定，换了一个按下点就一定是
/// 新的一划，无条件重建。松手时按下点一起清掉，所以「同一格再按一次」也是干净的新一划。
/// 不靠时间、不记上一划的落点或方向——模式永远由**起划那一格**决定。
public struct SelectionPaintPress {

    /// 正在进行的一划；`nil` 表示当前没有按下。
    public private(set) var stroke: SelectionPaintStroke?
    /// 这一按的按下点。只用来认出「换了一个地方按下去」，松手即清。
    public private(set) var pressPoint: CGPoint?

    public init() {}

    /// 有没有一划正在进行。
    public var isActive: Bool { stroke != nil }

    /// 这个按下点是否属于**新的一按**（视图据此重建格子表）。
    public func startsNewPress(at press: CGPoint) -> Bool {
        guard let known = pressPoint else { return true }
        return !Self.samePlace(known, press)
    }

    /// 手指在 `press` 处按下、现在位于 `point`。
    ///
    /// - Parameters:
    ///   - press: 这次按下的起点（手势的 `startLocation`，整个手势内恒定）。
    ///   - selection: 当前选中集合。只在**新的一划**开始时取快照。
    public mutating func touch(
        press: CGPoint,
        at point: CGPoint,
        cells: [SelectionPainting.Cell],
        selection: Set<String>
    ) -> SelectionPaintStroke.Step? {
        if startsNewPress(at: press) {
            pressPoint = press
            stroke = SelectionPaintStroke(
                startPoint: press,
                startID: SelectionPainting.nearestID(to: press, in: cells),
                selection: selection
            )
        }
        return stroke?.move(to: point, cells: cells)
    }

    /// 松手。返回最后一拍的结果（用的是最新的格子位置，正好补上尾巴）；没在划时返回 nil。
    public mutating func release(
        at point: CGPoint,
        cells: [SelectionPainting.Cell]
    ) -> SelectionPaintStroke.Step? {
        guard var current = stroke else { return nil }
        let step = current.move(to: point, cells: cells)
        stroke = nil
        pressPoint = nil
        return step
    }

    /// 全部忘掉（退出多选、换数据时用）。
    public mutating func reset() {
        stroke = nil
        pressPoint = nil
    }

    /// 两个按下点算不算同一按。
    ///
    /// 阈值取 6pt：既吸收坐标量化误差和按下的手抖（否则每帧都会被判成新的一划，锚点乱
    /// 跳），又远小于行距，换一格按下去一定认得出来。
    private static func samePlace(_ a: CGPoint, _ b: CGPoint) -> Bool {
        abs(a.x - b.x) <= 6 && abs(a.y - b.y) <= 6
    }
}
