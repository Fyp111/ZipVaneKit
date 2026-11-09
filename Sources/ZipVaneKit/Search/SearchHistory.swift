import Foundation
import Observation

/// 本地搜索历史：去重、新的在前、最多 `limit` 条，持久化在 `UserDefaults`。
@MainActor
@Observable
public final class SearchHistory {

    public static let limit = 10

    private let storageKey: String
    private let defaults: UserDefaults
    public private(set) var queries: [String]

    public init(defaults: UserDefaults = .standard, storageKey: String = DefaultsKeys.searchHistory) {
        self.defaults = defaults
        self.storageKey = storageKey
        self.queries = defaults.stringArray(forKey: storageKey) ?? []
    }

    /// 记录一次搜索：已存在的移动到最前，超限的从尾部淘汰。
    public func record(_ rawQuery: String) {
        let query = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        queries.removeAll { $0 == query }
        queries.insert(query, at: 0)
        if queries.count > Self.limit {
            queries = Array(queries.prefix(Self.limit))
        }
        persist()
    }

    public func remove(_ query: String) {
        queries.removeAll { $0 == query }
        persist()
    }

    public func removeAll() {
        queries = []
        persist()
    }

    private func persist() {
        defaults.set(queries, forKey: storageKey)
    }
}
