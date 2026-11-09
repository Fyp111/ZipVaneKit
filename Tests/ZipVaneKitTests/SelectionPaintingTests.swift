import CoreGraphics
import Testing
@testable import ZipVaneKit

/// 划选规则的几何判定：列表按「滑过的行」，网格按「滑过的纵向区间」。
/// 视图层只是把手势位置和 frame 送进来，所以这些用例覆盖了整段交互逻辑。
struct SelectionPaintingTests {

    // 三行列表：行高 60、间距 8。
    private let rows = [
        SelectionPainting.Cell(id: "a", frame: CGRect(x: 0, y: 0, width: 300, height: 60)),
        SelectionPainting.Cell(id: "b", frame: CGRect(x: 0, y: 68, width: 300, height: 60)),
        SelectionPainting.Cell(id: "c", frame: CGRect(x: 0, y: 136, width: 300, height: 60)),
    ]

    @Test("竖着划过三行：三行都命中")
    func verticalSwipeHitsEveryRow() {
        let hit = SelectionPainting.crossed(
            from: CGPoint(x: 150, y: 20),
            to: CGPoint(x: 152, y: 190),
            cells: rows
        )
        #expect(hit == ["a", "b", "c"])
    }

    @Test("只滑到第二行：第三行不受影响")
    func stopsAtSecondRow() {
        let hit = SelectionPainting.crossed(
            from: CGPoint(x: 150, y: 20),
            to: CGPoint(x: 150, y: 100),
            cells: rows
        )
        #expect(hit == ["a", "b"])
    }

    @Test("原地不动：只算起点那一行")
    func zeroLengthGestureHitsAnchorOnly() {
        let hit = SelectionPainting.crossed(
            from: CGPoint(x: 150, y: 100),
            to: CGPoint(x: 150, y: 100),
            cells: rows
        )
        #expect(hit == ["b"])
    }

    @Test("起止点落在行间空隙：两端最近的格子都算上，不让手势断档")
    func gapsStillHitNearestRows() {
        let hit = SelectionPainting.crossed(
            from: CGPoint(x: 150, y: 62),
            to: CGPoint(x: 150, y: 66),
            cells: rows
        )
        #expect(hit == ["a", "b"])
    }

    @Test("每次从起始快照重算：划回起点后，圈外的行恢复原状")
    func shrinkingRangeRestoresRows() {
        let baseline: Set<String> = ["x"]
        let wide = SelectionPainting.apply(["a", "b", "c"], selecting: true, to: baseline)
        #expect(wide == ["x", "a", "b", "c"])

        let narrow = SelectionPainting.apply(["a"], selecting: true, to: baseline)
        #expect(narrow == ["x", "a"])
    }

    @Test("取消选中的划动只在快照上做减法")
    func deselectingRemovesFromBaseline() {
        let baseline: Set<String> = ["a", "b", "x"]
        let next = SelectionPainting.apply(["a", "b"], selecting: false, to: baseline)
        #expect(next == ["x"])
    }

    @Test("网格：斜着划过的那一片一起命中")
    func gridSwipeHitsCrossedBand() {
        let cells = [
            SelectionPainting.Cell(id: "g1", frame: CGRect(x: 0, y: 0, width: 100, height: 120)),
            SelectionPainting.Cell(id: "g2", frame: CGRect(x: 110, y: 0, width: 100, height: 120)),
            SelectionPainting.Cell(id: "g3", frame: CGRect(x: 220, y: 0, width: 100, height: 120)),
            SelectionPainting.Cell(id: "g4", frame: CGRect(x: 0, y: 130, width: 100, height: 120)),
        ]
        let hit = SelectionPainting.crossed(
            from: CGPoint(x: 50, y: 60),
            to: CGPoint(x: 260, y: 140),
            cells: cells
        )
        #expect(hit == ["g1", "g2", "g3", "g4"])
    }
}
