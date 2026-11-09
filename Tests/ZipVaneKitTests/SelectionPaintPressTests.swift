import CoreGraphics
import Testing
import ZipVaneKit

/// 「一次按下」的边界。这里锁的是历史上最难查的一类 bug：
///
/// 松手事件丢了以后，新的一划如果沿用上一划的 `SelectionPaintStroke`，就会带着**上一划
/// 的初始快照和模式**去算——表现为「模式时对时错」和「刚划上的格子突然没了」。判据只能
/// 是按下点，不能是时间。
@Suite("SelectionPaintPress")
struct SelectionPaintPressTests {

    private let cells: [SelectionPainting.Cell] = (1...12).map { i in
        SelectionPainting.Cell(
            id: "r\(i)",
            frame: CGRect(x: 0, y: CGFloat(i - 1) * 60, width: 358, height: 52)
        )
    }

    private func point(row: Int) -> CGPoint {
        CGPoint(x: 180, y: CGFloat(row - 1) * 60 + 26)
    }

    @Test("松手事件丢失后换点再按：新一划不继承上一划的快照，已选中的格子不会莫名消失")
    func lostReleaseDoesNotInheritBaseline() {
        var press = SelectionPaintPress()
        var selection: Set<String> = []

        // 第一划：r1 → r3，正常划上。**故意不松手**（模拟 onEnded 丢失）。
        for row in [1, 2, 3] {
            if let step = press.touch(press: point(row: 1), at: point(row: row), cells: cells, selection: selection) {
                selection = step.selection
            }
        }
        #expect(selection == ["r1", "r2", "r3"])

        // 第二划：换到 r6 按下。基线必须是「现在的」选中集合（含 r1~r3），模式由 r6 决定。
        for row in [6, 7, 8] {
            if let step = press.touch(press: point(row: 6), at: point(row: row), cells: cells, selection: selection) {
                selection = step.selection
            }
        }
        #expect(selection == Set((1...3).map { "r\($0)" }).union((6...8).map { "r\($0)" }))
    }

    @Test("松手事件丢失后换点再按：模式重新由新起点决定，不沿用上一划")
    func lostReleaseDoesNotInheritMode() {
        var press = SelectionPaintPress()
        var selection: Set<String> = Set((1...8).map { "r\($0)" })

        // 第一划按在 r1（已选中）→ 这一划取消 1~4。故意不松手。
        for row in [1, 2, 4] {
            if let step = press.touch(press: point(row: 1), at: point(row: row), cells: cells, selection: selection) {
                selection = step.selection
            }
        }
        #expect(selection == Set((5...8).map { "r\($0)" }))

        // 换到 r3（此时已未选中）按下 → 这一划应该是**选中**，把 3~5 选回来。
        // 若沿用上一划（锚点 r1、模式取消、基线 1~8），这里会变成 6~8，差别一眼可见。
        for row in [3, 4, 5] {
            if let step = press.touch(press: point(row: 3), at: point(row: row), cells: cells, selection: selection) {
                selection = step.selection
            }
        }
        #expect(selection == Set((3...8).map { "r\($0)" }))
    }

    @Test("同一按的连续事件是同一划：橡皮筋生效，不重建快照")
    func samePressKeepsOneStroke() {
        var press = SelectionPaintPress()
        var selection: Set<String> = []

        // r2 按下，往下划到 r9，再退回 r5：6~9 必须恢复成未选中。
        for row in [2, 4, 6, 9, 5] {
            if let step = press.touch(press: point(row: 2), at: point(row: row), cells: cells, selection: selection) {
                selection = step.selection
            }
        }
        #expect(selection == Set((2...5).map { "r\($0)" }))
    }

    @Test("按住不动停一会儿（没有新事件）再继续划：还是同一划，锚点不丢")
    func pauseMidStrokeKeepsAnchor() {
        var press = SelectionPaintPress()
        var selection: Set<String> = []

        // 划到 r6 后长时间按住不动（期间没有任何事件），再退回到 r3。
        for row in [2, 4, 6, 3] {
            if let step = press.touch(press: point(row: 2), at: point(row: row), cells: cells, selection: selection) {
                selection = step.selection
            }
        }
        #expect(selection == Set((2...3).map { "r\($0)" }))
    }

    @Test("正常松手后再按同一个点：仍是一划新的，锚点落在按下的那一格")
    func releaseThenSamePointIsFresh() {
        var press = SelectionPaintPress()
        var selection: Set<String> = []

        for row in [1, 2, 3] {
            if let step = press.touch(press: point(row: 1), at: point(row: row), cells: cells, selection: selection) {
                selection = step.selection
            }
        }
        if let step = press.release(at: point(row: 3), cells: cells) {
            selection = step.selection
        }
        #expect(selection == ["r1", "r2", "r3"])
        #expect(press.startsNewPress(at: point(row: 1)))

        // 同一格再按：r1 已选中 → 这一划取消 r1、r2。
        for row in [1, 2] {
            if let step = press.touch(press: point(row: 1), at: point(row: row), cells: cells, selection: selection) {
                selection = step.selection
            }
        }
        #expect(selection == ["r3"])
    }

    @Test("reset 之后按下点也清掉：下一按一定算新的")
    func resetClearsPressPoint() {
        var press = SelectionPaintPress()
        _ = press.touch(press: point(row: 2), at: point(row: 4), cells: cells, selection: [])
        #expect(press.startsNewPress(at: point(row: 2)) == false)

        press.reset()
        #expect(press.isActive == false)
        #expect(press.startsNewPress(at: point(row: 2)))
    }
}
