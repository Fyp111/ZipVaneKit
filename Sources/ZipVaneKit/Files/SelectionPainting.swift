import CoreGraphics
import Foundation

/// 多选模式下「按住一行、滑过一片」的命中规则。
///
/// 视图层只负责把手势位置和每个单元格的 frame 送进来，选哪些全由这里决定：
/// 规则可以单测，列表模式和网格模式也共用同一套判定，不会各自漂移。
///
/// 一次划动 = 在**开始时**的选中快照上叠加（或减去）划过的集合。这样可以
/// 反复来回划而不会留下「擦不掉」的脏状态，也不需要记住中途的中间态。
public enum SelectionPainting {

    /// 一个可被划选命中的单元格：id 与它在手势坐标系里的位置。
    public struct Cell: Equatable {
        public let id: String
        public let frame: CGRect

        public init(id: String, frame: CGRect) {
            self.id = id
            self.frame = frame
        }
    }

    /// 从 `start` 划到 `end` 经过的单元格。
    ///
    /// 判据是**竖直方向重叠**：手指滑过的纵向区间与单元格的纵向区间有交集
    /// 就算命中。横着扫一行、竖着扫一列都成立；格子之间的空隙不会让手势
    /// 「断档」，因为两端点还会各自补一次最近单元格。
    public static func crossed(
        from start: CGPoint,
        to end: CGPoint,
        cells: [Cell]
    ) -> Set<String> {
        let lower = min(start.y, end.y)
        let upper = max(start.y, end.y)
        var hit: Set<String> = []
        for cell in cells where cell.frame.maxY >= lower && cell.frame.minY <= upper {
            hit.insert(cell.id)
        }
        // 两端补给：起止点落在格子之间的空隙时，按最近的格子算。
        if let first = nearestID(to: start, in: cells) { hit.insert(first) }
        if let last = nearestID(to: end, in: cells) { hit.insert(last) }
        return hit
    }

    /// 把划过的集合作用到起始快照上。
    ///
    /// 每次都从 `baseline` 重新算，而不是在上一次结果上继续加减：往回划时
    /// 圈外的格子会自动恢复原状。
    public static func apply(
        _ ids: Set<String>,
        selecting: Bool,
        to baseline: Set<String>
    ) -> Set<String> {
        selecting ? baseline.union(ids) : baseline.subtracting(ids)
    }

    /// 离该点最近的单元格：点在某个格子里面时就是它自己。
    public static func nearestID(to point: CGPoint, in cells: [Cell]) -> String? {
        cells.min { squaredGap($0.frame, point) < squaredGap($1.frame, point) }?.id
    }

    /// 点到矩形的最短距离平方（点在矩形内为 0）。
    private static func squaredGap(_ rect: CGRect, _ point: CGPoint) -> CGFloat {
        let dx = max(rect.minX - point.x, 0, point.x - rect.maxX)
        let dy = max(rect.minY - point.y, 0, point.y - rect.maxY)
        return dx * dx + dy * dy
    }
}
