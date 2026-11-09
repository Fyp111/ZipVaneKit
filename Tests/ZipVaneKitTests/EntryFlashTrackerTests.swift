import Testing

@testable import ZipVaneKit

/// 「刚出现」判据：启动时的分批判误是本期修的真实 bug（每次重开 App，
/// 之前解压出来的文件都闪一遍），所以规则要钉住。
struct EntryFlashTrackerTests {

    @Test("未武装时既不吃基线，也不报新增")
    func consumeBeforeArmIsIgnored() {
        var tracker = EntryFlashTracker()

        #expect(tracker.consume(ids: ["a", "b"]).isEmpty)
        #expect(!tracker.isArmed)
        // 未被顺手当成基线：武装后才算数。
        tracker.arm(ids: ["a", "b", "c"])
        #expect(tracker.consume(ids: ["a", "b", "c", "d"]) == ["d"])
    }

    @Test("启动时列表分两批到货，后到的一批不算新增")
    func partialSnapshotsDoNotFlash() {
        var tracker = EntryFlashTracker()

        // 压缩包首扫先到（此时还没有文件系统快照）。
        #expect(tracker.consume(ids: ["示例.zip"]).isEmpty)
        // 文件快照后到，补齐了之前解压出来的内容。
        #expect(tracker.consume(ids: ["示例.zip", "产品介绍.txt", "精美图片"]).isEmpty)

        // 首帧完整快照之后才建立基线。
        tracker.arm(ids: ["示例.zip", "产品介绍.txt", "精美图片"])
        #expect(tracker.isArmed)

        // 之后解压落表的新条目才是「刚出现」。
        let added = tracker.consume(ids: ["示例.zip", "产品介绍.txt", "精美图片", "新文件夹"])
        #expect(added == ["新文件夹"])
    }

    @Test("重排不算新增")
    func reorderIsNotNew() {
        var tracker = EntryFlashTracker()
        tracker.arm(ids: ["a", "b", "c"])

        #expect(tracker.consume(ids: ["c", "b", "a"]).isEmpty)
        #expect(tracker.consume(ids: ["b", "a", "c"]).isEmpty)
        #expect(tracker.consume(ids: ["a", "b", "c"]).isEmpty)
    }

    @Test("删掉再加回来算新增，重复出现只报一次")
    func reappearingEntryFlashesOnce() {
        var tracker = EntryFlashTracker()
        tracker.arm(ids: ["a"])

        #expect(tracker.consume(ids: []).isEmpty)
        #expect(tracker.consume(ids: ["a"]) == ["a"])
        #expect(tracker.consume(ids: ["a"]).isEmpty)
    }
}
