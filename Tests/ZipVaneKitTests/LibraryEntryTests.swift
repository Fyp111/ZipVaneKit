import Foundation
import Testing
import ZipVaneCore
import ZipVaneFiles

@testable import ZipVaneKit

/// 首页统一行：压缩包包装、排序规则、格式标注。
@MainActor
struct LibraryEntryTests {

    private func entry(
        _ name: String,
        directory: Bool = false,
        size: Int64 = 10,
        modified: Date
    ) -> LibraryEntry {
        let url = URL(fileURLWithPath: "/tmp/\(name)")
        let kind = directory ? FileKind.folder : FileKind.inferred(for: url)
        return LibraryEntry(
            item: FileItem(
                url: url,
                isDirectory: directory,
                size: size,
                modified: modified,
                kind: kind
            )
        )
    }

    @Test("压缩包条目与浏览器对压缩包报告的 kind 一致")
    func archiveEntryUsesArchiveKind() {
        let item = ArchiveItem(
            url: URL(fileURLWithPath: "/tmp/备份.zip"),
            name: "备份.zip",
            size: 2048,
            modified: Date(),
            format: .zip
        )

        let entry = LibraryEntry(archive: item)

        #expect(entry.archiveFormat == .zip)
        #expect(entry.item.kind.id == LibraryEntry.archiveKind.id)
        #expect(entry.isArchive)
        // 列表显示真实文件名（带扩展名）；去扩展名的展示名只用于解压目录等。
        #expect(entry.item.name == "备份.zip")
        #expect(entry.item.displayName == "备份.zip")
    }

    @Test("嗅探不出格式的库文件按扩展名推断类型，不冒充压缩包")
    func unknownFormatKeepsExtensionKind() {
        let item = ArchiveItem(
            url: URL(fileURLWithPath: "/tmp/kkds.jpg"),
            name: "kkds.jpg",
            size: 188_000,
            modified: Date(),
            format: nil
        )

        let entry = LibraryEntry(archive: item)

        #expect(entry.archiveFormat == nil)
        // 改名的 jpg 依然是图片：图标、点击预览、长按菜单都按普通文件走。
        #expect(entry.item.kind.id == "image")
        #expect(!entry.isArchive)
    }

    @Test("扩展名也认不出的库文件才按未知文件呈现")
    func unresolvableExtensionUsesUnknownKind() {
        let item = ArchiveItem(
            url: URL(fileURLWithPath: "/tmp/神秘数据"),
            name: "神秘数据",
            size: 188_000,
            modified: Date(),
            format: nil
        )

        let entry = LibraryEntry(archive: item)

        #expect(entry.item.kind.id == "unknown")
        #expect(!entry.isArchive)
    }

    @Test("默认排序里文件夹置顶；日期排序里文件夹靠自己的时间争名次")
    func foldersPinnedOnlyInDefaultOrder() {
        let now = Date()
        let entries = [
            entry("旧文件.txt", modified: now.addingTimeInterval(-10_000)),
            entry("文件夹", directory: true, modified: now.addingTimeInterval(-20_000)),
            entry("新文件.txt", modified: now)
        ]

        let byDefault = LibraryEntry.sorted(entries, key: .defaultOrder, ascending: false)
        #expect(byDefault.first?.item.displayName == "文件夹")

        // 日期排序全混排：文件夹最旧，倒序时落到最后。
        let byDate = LibraryEntry.sorted(entries, key: .date, ascending: false)
        #expect(byDate.map(\.item.displayName) == ["新文件.txt", "旧文件.txt", "文件夹"])
    }

    @Test("按名称排序时方向会翻转")
    func nameSortAscending() {
        let now = Date()
        let entries = [
            entry("b.txt", modified: now),
            entry("a.txt", modified: now)
        ]

        let ascending = LibraryEntry.sorted(entries, key: .name, ascending: true)
        let descending = LibraryEntry.sorted(entries, key: .name, ascending: false)

        #expect(ascending.map(\.item.displayName) == ["a.txt", "b.txt"])
        #expect(descending.map(\.item.displayName) == ["b.txt", "a.txt"])
    }

    @Test("大小排序里文件夹一律按 0 计，名次交给名称而不是内容体积")
    func foldersSortAsZeroBySize() {
        let now = Date()
        let entries = [
            entry("佐文件夹", directory: true, size: 64, modified: now),
            entry("安文件夹", directory: true, size: 64, modified: now),
            entry("大文件.bin", size: 100, modified: now)
        ]

        let sorted = LibraryEntry.sorted(entries, key: .size, ascending: true)

        // 文件夹算 0，升序时自然排在最前；两个文件夹同样大小，靠名称决定先后。
        #expect(sorted.map(\.item.displayName) == ["安文件夹", "佐文件夹", "大文件.bin"])

        // 降序时文件在前，文件夹（0）落到最后，彼此随方向镜像成名称倒序。
        let descending = LibraryEntry.sorted(entries, key: .size, ascending: false)
        #expect(descending.first?.item.displayName == "大文件.bin")
        #expect(Array(descending.map(\.item.displayName).suffix(2)) == ["佐文件夹", "安文件夹"])
    }

    @Test("默认排序里文件夹组内也随方向翻转（参考图默认↓/↑ 文件夹顺序相反）")
    func defaultOrderFlipsFoldersWithDirection() {
        let now = Date()
        let entries = [
            entry("20261029-131421(3)", directory: true, modified: now.addingTimeInterval(-100)),
            entry("20261029-131421(3)(1)", directory: true, modified: now),
            entry("普通文件.txt", modified: now.addingTimeInterval(50))
        ]

        #expect(LibraryEntry.sorted(entries, key: .defaultOrder, ascending: false)
            .map(\.item.displayName)
            == ["20261029-131421(3)(1)", "20261029-131421(3)", "普通文件.txt"])
        #expect(LibraryEntry.sorted(entries, key: .defaultOrder, ascending: true)
            .map(\.item.displayName)
            == ["20261029-131421(3)", "20261029-131421(3)(1)", "普通文件.txt"])
    }

    @Test("默认排序 = 文件夹 → 压缩包 → 其余按时间；日期排序不看类型")
    func defaultOrderGroupsArchives() {
        let now = Date()
        let entries = [
            entry("普通文件.txt", modified: now),
            entry("旧压缩包.zip", modified: now.addingTimeInterval(-10_000)),
            entry("文件夹", directory: true, modified: now.addingTimeInterval(-20_000))
        ]

        // 压缩包即使是三者里最旧的，也排在普通文件前面——它是一整组。
        #expect(LibraryEntry.sorted(entries, key: .defaultOrder, ascending: false)
            .map(\.item.displayName) == ["文件夹", "旧压缩包.zip", "普通文件.txt"])

        // 日期排序不吃这一套：纯按时间。
        let byDate = LibraryEntry.sorted(entries, key: .date, ascending: false)
        #expect(byDate.first?.item.displayName == "普通文件.txt")
        #expect(byDate.last?.item.displayName == "文件夹")
    }

    @Test("已知格式会补到同形条目上")
    func entriesApplyKnownFormats() {
        let now = Date()
        let url = URL(fileURLWithPath: "/tmp/设计稿.7z")
        let item = FileItem(
            url: url,
            isDirectory: false,
            size: 10,
            modified: now,
            kind: FileKind.inferred(for: url)
        )

        let entries = LibraryEntry.entries(for: [item], formats: [url.path: .sevenZip])

        #expect(entries.first?.archiveFormat == .sevenZip)
        #expect(entries.first?.isArchive == true)
    }
}
