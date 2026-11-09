import CoreGraphics
import Testing
import ZipVaneKit

/// 划选期间累积格子位置。这里锁的是「划过去的行中间缺一段」这个 bug：
/// lazy 容器把滚出屏幕的行从上报字典里移走了，若只拿当帧的字典去算命中，
/// 那几行就永远命中不到。
@Suite("SelectionPaintFrames")
struct SelectionPaintFramesTests {

    private let rowHeight: CGFloat = 60

    private func row(_ i: Int) -> (String, CGRect) {
        ("r\(i)", CGRect(x: 0, y: CGFloat(i - 1) * rowHeight, width: 358, height: 52))
    }

    private func frames(_ range: ClosedRange<Int>) -> [String: CGRect] {
        Dictionary(uniqueKeysWithValues: range.map(row))
    }

    @Test("滚出屏幕的行仍留在表里：区间命中不会在中间断开")
    func scrolledOutRowsStayHittable() {
        var table = SelectionPaintFrames()
        table.absorb(frames(1...6))         // 开局只看得到 1~6
        table.begin()
        table.absorb(frames(7...12))        // 自动往下滚，7~12 进屏
        // 1~6 已经滚出去了，上报字典里不再有；但命中 1 → 12 必须整段连续。
        let hit = SelectionPainting.crossed(
            from: CGPoint(x: 180, y: 26),
            to: CGPoint(x: 180, y: 11 * rowHeight + 26),
            cells: table.cells
        )
        #expect(hit == Set((1...12).map { "r\($0)" }))
    }

    @Test("新的一划从最近一次在屏的表重建：上一批数据留下的陌生 id 不会继续命中")
    func beginDropsStaleIDs() {
        var table = SelectionPaintFrames()
        table.absorb(frames(1...6))
        table.begin()
        table.absorb(frames(7...12))
        #expect(table.count == 12)

        // 这时候屏幕上只有 7~12（1~6 已滚出）。新的一划只该认这 6 个。
        table.begin()
        #expect(table.count == 6)
        #expect(Set(table.cells.map(\.id)) == Set((7...12).map { "r\($0)" }))
    }

    @Test("同一格重新上报时用新位置：布局变了命中要跟着变")
    func absorbOverwritesMovedCell() {
        var table = SelectionPaintFrames()
        table.absorb(["r1": CGRect(x: 0, y: 0, width: 358, height: 52)])
        table.begin()
        table.absorb(["r1": CGRect(x: 0, y: 200, width: 358, height: 52)])
        #expect(table.cells.first?.frame.minY == 200)
    }
}
