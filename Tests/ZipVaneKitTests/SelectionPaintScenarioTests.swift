import CoreGraphics
import Testing
import ZipVaneKit

/// 整条判定链路的场景测试：`SelectionPaintPress`（按下边界）+ `SelectionPaintFrames`
///（格子累积）+ `SelectionPainting`（命中与区间）+ `SelectionPaintStroke`（模式）。
///
/// 层次测试各自都对、合起来却会错，是这套交互历史上的主要坑：格子表只留当帧、松手事件
/// 丢失、贴边滚动后旧行被回收…… 单看任何一层都不像有问题。这里按用户在真机上的实际时序
/// 把事件流整条跑一遍。
@Suite("SelectionPaintScenario")
struct SelectionPaintScenarioTests {

    private let pitch: CGFloat = 60
    private let visibleRows = 8

    private func point(_ row: Int) -> CGPoint {
        CGPoint(x: 180, y: CGFloat(row - 1) * pitch + 26)
    }

    /// 只有可视范围内的行会上报（lazy 容器的真实行为）。
    private func visibleFrames(around row: Int, total: Int = 20) -> [String: CGRect] {
        let lower = max(1, row - visibleRows + 1)
        let upper = min(total, row)
        var table: [String: CGRect] = [:]
        for i in lower...upper {
            table["r\(i)"] = CGRect(x: 0, y: CGFloat(i - 1) * pitch, width: 358, height: 52)
        }
        return table
    }

    @Test("往下划 + 贴边滚动：滚出屏幕的行仍被选中，区间中间不断档")
    func scrollingStrokeCoversScrolledOutRows() {
        var table = SelectionPaintFrames()
        var press = SelectionPaintPress()
        var selection: Set<String> = []

        table.absorb(visibleFrames(around: 5))
        table.begin()
        let pressPoint = point(5)

        // 手指从第 5 行一路走到第 15 行，每走一行内容就往上滚一行：
        // 第 5~8 行早就被回收，上报字典里只剩后面这几行。
        for row in 5...15 {
            table.absorb(visibleFrames(around: row))
            if let step = press.touch(press: pressPoint, at: point(row), cells: table.cells, selection: selection) {
                selection = step.selection
            }
        }
        #expect(selection == Set((5...15).map { "r\($0)" }))
    }

    @Test("连续多划的完整会话：加选、接着加选、按已选处取消、从未选出再加选")
    func fullSession() {
        var table = SelectionPaintFrames()
        var press = SelectionPaintPress()
        var selection: Set<String> = []

        /// 一划：按下 → 若干移动 → 松手。`dropRelease` 模拟松手事件丢失。
        func stroke(from pressRow: Int, through rows: [Int], dropRelease: Bool = false) {
            table.absorb(visibleFrames(around: pressRow))
            table.begin()
            for row in rows {
                table.absorb(visibleFrames(around: row))
                if let step = press.touch(
                    press: point(pressRow), at: point(row), cells: table.cells, selection: selection
                ) {
                    selection = step.selection
                }
            }
            if !dropRelease, let step = press.release(at: point(rows.last ?? pressRow), cells: table.cells) {
                selection = step.selection
            }
        }

        stroke(from: 5, through: [5, 6, 8])
        #expect(selection == Set((5...8).map { "r\($0)" }))

        // 松手后接着往下选：按在未选中的第 9 行。
        stroke(from: 9, through: [9, 11, 12])
        #expect(selection == Set((5...12).map { "r\($0)" }))

        // 按在已选中的第 6 行往上划：这一段被取消。
        stroke(from: 6, through: [6, 7])
        #expect(selection == ["r5", "r8", "r9", "r10", "r11", "r12"])

        // 上一次松手事件丢了，紧接着按在未选中的第 1 行：必须是新的一划、把 1~4 选上，
        // 不能沿用上一划的锚点与「取消」模式。
        stroke(from: 1, through: [1, 3, 4], dropRelease: true)
        #expect(selection == Set((1...5).map { "r\($0)" }).union((8...12).map { "r\($0)" }))

        // 再来一划（这回正常松手）：按在已选中的第 3 行往上划，取消 1~3。
        stroke(from: 3, through: [3, 2, 1])
        #expect(selection == Set([4, 5].map { "r\($0)" }).union((8...12).map { "r\($0)" }))
    }

    @Test("划过头再退回：区间收缩，退掉的行恢复原状（不被累积表粘住）")
    func draggingBackRestoresRows() {
        var table = SelectionPaintFrames()
        var press = SelectionPaintPress()
        var selection: Set<String> = []

        table.absorb(visibleFrames(around: 3))
        table.begin()
        for row in [3, 5, 7, 9, 6, 4] {
            table.absorb(visibleFrames(around: row))
            if let step = press.touch(press: point(3), at: point(row), cells: table.cells, selection: selection) {
                selection = step.selection
            }
        }
        #expect(selection == Set((3...4).map { "r\($0)" }))
    }
}
