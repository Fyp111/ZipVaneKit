import CoreGraphics
import Foundation

/// 一次划动的完整状态机：按下 → 滑 → 松手。
///
/// 模式规则（2026-11 定案）：**只看起划那一格的选中状态，中途不变**——
/// 起点已选中，划过的一律取消；起点未选中，划过的一律选中。也就是「接着取消
/// 就按在要取消的那片上划，接着选就按在没选中的那格上划」，同系统相册多选。
/// 因为模式完全由起点决定，不需要记住上一划的方向和落点（原先的
/// `SelectionPaintSession` 记忆机制因此整体退役）。
///
/// 视图只负责喂点、拿回选中集合，所有判定（何时算真的开始划、这一划的方向）
/// 都在这里，于是「一轮接一轮地划」可以用普通单测跑出来——这类问题只在连续
/// 多划时才出现，靠手点很难覆盖。
public struct SelectionPaintStroke {

    /// 一个手指位置带来的结果。
    public struct Step: Equatable {
        /// 这一帧该写回的选中集合。
        public let selection: Set<String>
        /// 刚刚定下方向：视图据此给一次触觉反馈。
        public let didDecide: Bool

        public init(selection: Set<String>, didDecide: Bool) {
            self.selection = selection
            self.didDecide = didDecide
        }
    }

    /// 划动的竖直方向。
    public enum Direction: Int, Equatable, Sendable {
        case up = -1
        case still = 0
        case down = 1

        /// 判方向的竖直位移阈值。手指按下时会有 1~2pt 的抖动，阈值太小就会把
        /// 一次向下的划动判成「向上」。
        public static let slack: CGFloat = 8

        /// 手指从这个点移到那个点的方向。横向拖动、或位移不到阈值都算 `.still`。
        public init(from start: CGPoint, to end: CGPoint) {
            let delta = end.y - start.y
            if delta > Direction.slack {
                self = .down
            } else if delta < -Direction.slack {
                self = .up
            } else {
                self = .still
            }
        }
    }

    /// 起划点（内容坐标）。
    public let startPoint: CGPoint
    /// 按下那一刻的选中集合：整段划动都在它上面叠加（或删减）。
    public let baseline: Set<String>
    public let startID: String?
    /// 起划那一格的选中状态：整段划动的模式由它决定。
    public let startSelected: Bool

    /// 这一划是「选中」还是「取消选中」：起划时就由起点那格定死，中途不变。
    public let selecting: Bool
    /// 方向是否已经锁下来。
    public private(set) var decided = false
    /// 锁下来的方向。
    public private(set) var direction: Direction = .still
    /// 手指最后到达的位置。
    public private(set) var lastPoint: CGPoint

    public init(startPoint: CGPoint, startID: String?, selection: Set<String>) {
        self.startPoint = startPoint
        self.startID = startID
        self.baseline = selection
        self.lastPoint = startPoint
        let selected = startID.map { selection.contains($0) } ?? false
        self.startSelected = selected
        // 以第一触到的格子为准：已选中 → 这一划取消；未选中 → 这一划选中。
        //
        // 这是系统相册 / 文件 App 的语义（「起划那格是哪一种，这一划就在收另一种」）。
        // 若哪天要改成「画笔」语义——起点已选中就继续加选、起点未选中就继续取消——
        // 只改下面这一行为 `= selected`，其余（区间、橡皮筋、按下点判定）都不用动。
        self.selecting = !selected
    }

    /// 喂一个手指位置。
    ///
    /// 真正「开始划」的判据是**跨到了另一格**，不是走了多少点：按住不动时手指
    /// 有 1~2pt 抖动，若把它当成方向就会提前触发触觉反馈、误判成已开划。
    public mutating func move(
        to point: CGPoint,
        cells: [SelectionPainting.Cell]
    ) -> Step? {
        lastPoint = point
        let hit = SelectionPainting.crossed(from: startPoint, to: point, cells: cells)
        var didDecide = false
        if !decided {
            let focus = SelectionPainting.nearestID(to: point, in: cells)
            let reachedAnother = focus != startID
                || !hit.subtracting(startID.map { [$0] } ?? []).isEmpty
            guard reachedAnother else { return nil }
            decided = true
            didDecide = true
            direction = Direction(from: startPoint, to: point)
        }
        return Step(
            selection: SelectionPainting.apply(hit, selecting: selecting, to: baseline),
            didDecide: didDecide
        )
    }
}
