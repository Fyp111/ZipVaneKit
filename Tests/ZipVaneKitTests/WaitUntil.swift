import Foundation

/// 轮询等待异步任务把被观察状态推进到 `condition`。超时（默认 5 秒）后
/// 最后再判一次，仍不满足则返回 false —— 测试里用它替代裸 sleep，既快又稳。
@MainActor
func waitUntil(timeout: TimeInterval = 5, _ condition: @MainActor () -> Bool) async -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
        if condition() { return true }
        try? await Task.sleep(nanoseconds: 20_000_000)
    }
    return condition()
}
