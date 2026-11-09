import CoreGraphics
import Testing
import ZipVaneKit

/// 一划之内的判定：模式由起划那格定死，范围按下点→当前点每帧重算。
/// 用户报的问题（连续多划时接不上、划到头漏几格）只在连续多划和快速松手时出现，
/// 这里把整条序列跑出来。
@Suite("SelectionPaintStroke")
struct SelectionPaintStrokeTests {

    /// 12 行、每行 60pt 的列表（行高 52 + 间距 8）。
    private let cells: [SelectionPainting.Cell] = (1...12).map { i in
        SelectionPainting.Cell(
            id: "r\(i)",
            frame: CGRect(x: 0, y: CGFloat(i - 1) * 60, width: 358, height: 52)
        )
    }

    /// 一行中间的点。
    private func point(row: Int, offset: CGFloat = 26) -> CGPoint {
        CGPoint(x: 180, y: CGFloat(row - 1) * 60 + offset)
    }

    /// 跑一整划：按下 → 划 → 松手，返回松手后的选中集合。
    /// `lift` 可以比最后一次移动更远，用来模拟「手指快速弹开，中间没有事件」。
    private func stroke(
        from start: CGPoint,
        through path: [CGPoint],
        lift: CGPoint? = nil,
        selection: Set<String>
    ) -> Set<String> {
        var current = selection
        var press = SelectionPaintPress()
        for step in path {
            if let result = press.touch(press: start, at: step, cells: cells, selection: current) {
                current = result.selection
            }
        }
        if let result = press.release(at: lift ?? path.last ?? start, cells: cells) {
            current = result.selection
        }
        return current
    }

    @Test("空选区按住未选中的行往下划：一路选中，松手后从下一格接着选不会断")
    func growingSelectionAcrossStrokes() {
        var selection: Set<String> = []

        selection = stroke(
            from: point(row: 1), through: [point(row: 3), point(row: 5)],
            selection: selection
        )
        #expect(selection == Set((1...5).map { "r\($0)" }))

        // 第二划按在已选区的下一格（第 6 行，未选中）→ 继续选中。
        selection = stroke(
            from: point(row: 6), through: [point(row: 8)],
            selection: selection
        )
        #expect(selection == Set((1...8).map { "r\($0)" }))

        // 第三划同样从未选中处起划。
        selection = stroke(
            from: point(row: 9), through: [point(row: 10)],
            selection: selection
        )
        #expect(selection == Set((1...10).map { "r\($0)" }))
    }

    @Test("起点已选中：这一划取消划过的格子")
    func selectedAnchorDeselects() {
        let selection = stroke(
            from: point(row: 6),
            through: [point(row: 5), point(row: 3)],
            selection: Set((1...6).map { "r\($0)" })
        )
        #expect(selection == ["r1", "r2"])
    }

    @Test("起点未选中：这一划把划过的已选格子选回来")
    func unselectedAnchorSelects() {
        let selection = stroke(
            from: point(row: 1),
            through: [point(row: 2), point(row: 4)],
            selection: ["r3", "r4", "r5"]
        )
        #expect(selection == Set((1...5).map { "r\($0)" }))
    }

    @Test("同一片来回划：每划的模式由新起点重新决定，不是沿用上一划")
    func modeFollowsNewAnchorEachStroke() {
        // 已选 r3~r5，按在未选中的 r2 上往上划到 r1：这两格被选上。
        let first = stroke(
            from: point(row: 2),
            through: [point(row: 1)],
            selection: ["r3", "r4", "r5"]
        )
        #expect(first == Set((1...5).map { "r\($0)" }))

        // 再按在已选中的 r3 上往下划到 r5：这一段被取消。
        let second = stroke(
            from: point(row: 3),
            through: [point(row: 5)],
            selection: first
        )
        #expect(second == ["r1", "r2"])
    }

    @Test("按住时的抖动不判方向、不改选中；真的跨行后才开始")
    func jitterDoesNotDecide() {
        var live = SelectionPaintStroke(
            startPoint: point(row: 3),
            startID: "r3",
            selection: ["r1", "r2", "r3"]
        )
        // 上下 2pt、3pt 抖动，都没跨到别的行。
        #expect(live.move(to: CGPoint(x: 180, y: 148), cells: cells) == nil)
        #expect(live.move(to: CGPoint(x: 180, y: 145), cells: cells) == nil)
        #expect(live.decided == false)
        #expect(live.selecting == false)   // 起点已选中 → 这一划取消

        // 跨到第 4 行才开始，方向必须是 down。
        let step = live.move(to: point(row: 4), cells: cells)
        #expect(step?.didDecide == true)
        #expect(live.direction == .down)
        #expect(step?.selection == ["r1", "r2"])
    }

    @Test("快速松手：落点这一拍补算，尾巴上的格子不会被漏掉")
    func releaseCatchesTail() {
        // 最后一次 .changed 停在第 5 行，手指快速弹到第 8 行才松手（中间没有事件）：
        // 尾巴这几格只能靠松手时的落点补算。
        let selection = stroke(
            from: point(row: 1),
            through: [point(row: 5)],
            lift: point(row: 8),
            selection: []
        )
        #expect(selection == Set((1...8).map { "r\($0)" }))
    }

    @Test("划过头再退回来：多出来的格子跟着缩回去（橡皮筋）")
    func draggingBackShrinks() {
        let selection = stroke(
            from: point(row: 2),
            through: [point(row: 6), point(row: 9), point(row: 5)],
            selection: []
        )
        #expect(selection == Set((2...5).map { "r\($0)" }))
    }

    @Test("只按不滑：不产生任何命中，不会误改相邻行")
    func pressWithoutMoveChangesNothing() {
        var press = SelectionPaintPress()
        _ = press.touch(
            press: point(row: 4),
            at: CGPoint(x: 180, y: point(row: 4).y + 2),
            cells: cells,
            selection: ["r1", "r2"]
        )
        #expect(press.stroke?.decided == false)
        #expect(press.isActive)
        _ = press.release(at: point(row: 4), cells: cells)
        #expect(press.isActive == false)
    }
}
