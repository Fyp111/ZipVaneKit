import Foundation
import Testing
import ZipVaneCore

@testable import ZipVaneKit

/// 用户偏好：默认值、落盘、以及「偏好 → 引擎参数」的唯一桥。
@MainActor
struct AppPreferencesTests {

    private func makeDefaults() -> (UserDefaults, String) {
        let name = "ZipVaneKitTests.prefs.\(UUID().uuidString)"
        return (UserDefaults(suiteName: name) ?? .standard, name)
    }

    @Test("首次启动的默认值")
    func defaults() {
        let (defaults, name) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }

        let preferences = AppPreferences(defaults: defaults)

        #expect(preferences.overwrite == .rename)
        #expect(preferences.verifyChecksum)
        #expect(preferences.autoContainer)
        #expect(preferences.viewMode == .list)
    }

    @Test("改动后新实例读到同样的值")
    func persists() {
        let (defaults, name) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }

        let first = AppPreferences(defaults: defaults)
        first.overwrite = .overwrite
        first.verifyChecksum = false
        first.autoContainer = false
        first.viewMode = .grid

        let second = AppPreferences(defaults: defaults)
        #expect(second.overwrite == .overwrite)
        #expect(second.verifyChecksum == false)
        #expect(second.autoContainer == false)
        #expect(second.viewMode == .grid)
    }

    @Test("引擎参数由解压偏好合成，且从不打平目录结构")
    func extractOptionsReflectPreferences() {
        let (defaults, name) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }

        let preferences = AppPreferences(defaults: defaults)
        preferences.overwrite = .skip
        preferences.verifyChecksum = false
        preferences.autoContainer = true

        let options = preferences.extractOptions
        #expect(options.overwrite == .skip)
        #expect(options.flatten == false)
        #expect(options.verifyChecksum == false)
        #expect(options.wrapInFolder)
    }

    @Test("存了脏值就退回默认，而不是崩溃")
    func corruptStoredValueFallsBack() {
        let (defaults, name) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set("not-a-policy", forKey: DefaultsKeys.Preferences.overwrite)
        defaults.set("not-a-mode", forKey: DefaultsKeys.Preferences.viewMode)

        let preferences = AppPreferences(defaults: defaults)

        #expect(preferences.overwrite == .rename)
        #expect(preferences.viewMode == .list)
    }
}
