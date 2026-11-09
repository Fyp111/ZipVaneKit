import Foundation
import ZipVaneCore
import ZipVaneFiles

import ZipVaneL10n
/// 首页的多选切片：选中集合、批量动作与模式切换。
///
/// 单独一个文件（Swift 的「Category」）：模式相关的规则只在这里演进，
/// 浏览与取数留在 `HomeViewModel`。
extension HomeViewModel {

    // MARK: - 选中集合

    /// 当前列表里被选中的条目。多选模式不会与搜索同时进行，所以池子就是
    /// `listEntries`。
    public var selectedEntries: [LibraryEntry] {
        listEntries.filter { selectedIDs.contains($0.id) }
    }

    public var selectedItems: [FileItem] {
        selectedEntries.map(\.item)
    }

    public var allSelected: Bool {
        !listEntries.isEmpty && selectedIDs.count == listEntries.count
    }

    public func toggleSelection(_ id: String) {
        if selectedIDs.contains(id) {
            selectedIDs.remove(id)
        } else {
            selectedIDs.insert(id)
        }
    }

    public func toggleSelectAll() {
        if allSelected {
            selectedIDs.removeAll()
        } else {
            selectedIDs = Set(listEntries.map(\.id))
        }
    }

    // MARK: - 模式

    public func enterSelectionMode() {
        selectionMode = true
        selectedIDs.removeAll()
    }

    public func exitSelectionMode() {
        selectionMode = false
        selectedIDs.removeAll()
    }

    /// 批量改动之后的公共收尾：退出多选（快照已经过期，交给 revision 重载）。
    public func finishBatch() {
        selectedIDs.removeAll()
        selectionMode = false
    }

    // MARK: - 批量动作

    public func copySelection() {
        clipboard.copy(selectedItems)
        finishBatch()
    }

    public func cutSelection() {
        clipboard.cut(selectedItems)
        finishBatch()
    }

    public func requestDeleteSelection() {
        guard !selectedIDs.isEmpty else { return }
        pendingBatchDelete = true
    }

    public func deleteSelection() async {
        let targets = selectedEntries.map(\.item)
        guard !targets.isEmpty else { return }
        let failures = await actions.delete(targets)
        finishBatch()
        if failures > 0 {
            errorMessage = L10n.tr("%lld 项删除失败", failures)
        }
    }

    public func compressSelection() {
        let urls = selectedEntries.map(\.item.url)
        guard !urls.isEmpty else { return }
        compressRequest = CompressRequest(urls: urls)
    }

    public func extractSelection() {
        let archives = selectedEntries.filter(\.isArchive).map(\.item.archiveItem)
        guard !archives.isEmpty else {
            errorMessage = L10n.tr("选中的项目中没有压缩包")
            return
        }
        batchJob = extraction.makeBatchJob(for: archives) { [weak self] in
            self?.actions.didMutate()
        }
    }
}
