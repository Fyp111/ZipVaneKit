import Foundation

/// 「输入即搜」的防抖骨架，三处搜索窗（搜索页 / 文件夹页 / 包内）共用。
///
/// 为什么值得单独一个文件：这套写法容易抄错，而且错法很隐蔽——每处都是
/// 「sleep → 查 → 写回」，只要漏掉一个 `Task.isCancelled` 判断，被取消的
/// 旧任务就会把新任务的结果覆盖成过期数据；转圈状态也会卡在 true。
///
/// 取消来自视图的 `.task(id: model.query)`：每敲一个字就取消上一条。
/// 这里把三段的顺序固定下来，模型只负责「怎么查」与「往哪儿写」。
@MainActor
public enum DebouncedSearch {

    /// 防抖节拍。三处共用同一个值，改手感只改这里。
    public nonisolated static let interval: Duration = .milliseconds(220)

    /// 防抖一次搜索。
    ///
    /// - Parameters:
    ///   - interval: 等多久再查；默认 220ms。
    ///   - work: 真正的查询。它会被放到取消之后执行，所以中途被取消就不会跑。
    ///   - apply: 写回结果。**只在任务仍然有效时调用**，被取消的那条直接丢弃。
    /// - Returns: 是否真的查完并写回（调用方可用它收尾自己的状态）。
    @discardableResult
    public static func run<Value>(
        interval: Duration = DebouncedSearch.interval,
        work: @MainActor () async -> Value,
        apply: @MainActor (Value) -> Void
    ) async -> Bool {
        // `Task.sleep` 被取消会抛错：直接返回，不必再查一次 isCancelled。
        do {
            try await Task.sleep(for: interval)
        } catch {
            return false
        }
        guard !Task.isCancelled else { return false }
        let value = await work()
        // 查询期间也可能被取消（loading 长的目录、索引大的包）：结果已经
        // 不属于当前输入了，写回去就是「打字打成别的词，列表还停在旧结果」。
        guard !Task.isCancelled else { return false }
        apply(value)
        return true
    }
}
