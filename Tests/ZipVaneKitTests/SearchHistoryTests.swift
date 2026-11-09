import Foundation
import Testing

@testable import ZipVaneKit

/// 搜索历史：去重、新的在前、截断、持久化。
@MainActor
struct SearchHistoryTests {

    private func makeDefaults() -> (UserDefaults, String) {
        let name = "ZipVaneKitTests.history.\(UUID().uuidString)"
        return (UserDefaults(suiteName: name) ?? .standard, name)
    }

    @Test("新记录排在最前，重复的旧记录被移除")
    func recordMovesToFront() {
        let (defaults, name) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let history = SearchHistory(defaults: defaults)

        history.record("报告")
        history.record("照片")
        history.record("报告")

        #expect(history.queries == ["报告", "照片"])
    }

    @Test("空白与首尾空格的处理")
    func recordTrimsAndIgnoresBlank() {
        let (defaults, name) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let history = SearchHistory(defaults: defaults)

        history.record("  ")
        history.record("\n")
        history.record("  合同  ")

        #expect(history.queries == ["合同"])
    }

    @Test("超过上限时从尾部淘汰")
    func recordCapsAtLimit() {
        let (defaults, name) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let history = SearchHistory(defaults: defaults)

        for index in 0..<(SearchHistory.limit + 5) {
            history.record("查询\(index)")
        }

        #expect(history.queries.count == SearchHistory.limit)
        #expect(history.queries.first == "查询\(SearchHistory.limit + 4)")
        #expect(history.queries.last == "查询5")
    }

    @Test("写入后新实例能读回同一份历史")
    func persistsAcrossInstances() {
        let (defaults, name) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }

        let first = SearchHistory(defaults: defaults)
        first.record("备份")

        let second = SearchHistory(defaults: defaults)
        #expect(second.queries == ["备份"])
    }

    @Test("删除单条与清空都会落盘")
    func removePersists() {
        let (defaults, name) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let history = SearchHistory(defaults: defaults)
        history.record("a")
        history.record("b")

        history.remove("a")
        #expect(SearchHistory(defaults: defaults).queries == ["b"])

        history.removeAll()
        #expect(SearchHistory(defaults: defaults).queries.isEmpty)
    }
}
