import Foundation
import Testing

@testable import ZipVaneKit

/// 防抖骨架：三处搜索窗共用，取消语义错一次就是「打字打成别的词，列表还停在
/// 旧结果」，所以单独立几条用例把它钉住。
@MainActor
struct DebouncedSearchTests {

    @Test("正常一遍：先等、再查、最后写回")
    func runsWorkThenApplies() async {
        var applied: String?
        let ran = await DebouncedSearch.run(interval: .milliseconds(1)) {
            "结果"
        } apply: { value in
            applied = value
        }

        #expect(ran)
        #expect(applied == "结果")
    }

    @Test("防抖期间被取消：查询和写回都不发生")
    func cancelDuringDebounceSkipsWork() async {
        var worked = false
        var applied = false

        let task = Task { @MainActor in
            await DebouncedSearch.run(interval: .milliseconds(200)) {
                worked = true
            } apply: { _ in
                applied = true
            }
        }
        try? await Task.sleep(for: .milliseconds(30))
        task.cancel()
        _ = await task.value

        #expect(!worked)
        #expect(!applied)
    }

    @Test("查询途中被取消：结果丢弃，不写回")
    func cancelDuringWorkDropsResult() async {
        var applied = false

        let task = Task { @MainActor in
            await DebouncedSearch.run(interval: .milliseconds(1)) { () -> Int in
                // 模拟一次慢查询：这期间用户又敲了一个字。
                try? await Task.sleep(for: .milliseconds(200))
                return 1
            } apply: { _ in
                applied = true
            }
        }
        try? await Task.sleep(for: .milliseconds(40))
        task.cancel()
        _ = await task.value

        #expect(!applied)
    }
}
