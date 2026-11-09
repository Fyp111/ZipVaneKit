import Testing
import ZipVaneKit

/// 设置页目录是数据驱动的：视图 `ForEach` 它，编译器不会替我们检查
/// 「加了 case 却忘了放进目录」。这类静默缺失用测试兜住。
struct SettingsCatalogTests {

    private var itemSections: [[SettingsItem]] {
        SettingsCatalog.sections.compactMap { section in
            if case .items(let items) = section.content { return items }
            return nil
        }
    }

    @Test("每一项设置都出现在目录里，且只出现一次")
    func everyItemAppearsExactlyOnce() {
        let items = itemSections.flatMap { $0 }
        #expect(Set(items) == Set(SettingsItem.allCases))
        #expect(items.count == SettingsItem.allCases.count, "重复放置会让 ForEach 的 id 冲突")
    }

    @Test("分区 id 唯一，标题与行标题都有值")
    func identifiersAndTitlesAreUsable() {
        let ids = SettingsCatalog.sections.map(\.id)
        #expect(Set(ids).count == ids.count)
        #expect(SettingsCatalog.sections.allSatisfy { !$0.titleKey.isEmpty })
        #expect(SettingsItem.allCases.allSatisfy { !$0.titleKey.isEmpty })
    }

    @Test("格式支持交给专用分区，且只出现一次")
    func formatMatrixAppearsOnce() {
        let count = SettingsCatalog.sections.filter { section in
            if case .formatMatrix = section.content { return true }
            return false
        }.count
        #expect(count == 1)
    }
}
