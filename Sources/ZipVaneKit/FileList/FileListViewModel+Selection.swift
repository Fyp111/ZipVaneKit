import Foundation
import ZipVaneFiles

import ZipVaneL10n
/// 文件夹页的多选切片：选中集合、模式切换与批量动作。
///
/// 语义与 `HomeViewModel+Selection` 完全对齐——同一条底栏、同一句确认文案、
/// 同一个「动作完成后退出多选」的收尾——两页共用 `BatchActionBar`，
/// 只有选中池不同（这里只看当前这一层的可见条目）。
extension FileListViewModel {

    // MARK: - 选中集合

    public var selectedItems: [FileItem] {
        visibleItems.filter { selectedIDs.contains($0.id) }
    }

    public var allSelected: Bool {
        !visibleItems.isEmpty && selectedIDs.count == visibleItems.count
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
            selectedIDs = Set(visibleItems.map(\.id))
        }
    }

    // MARK: - 模式

    /// 进多选时收起搜索：搜索结果可能来自别的目录，选中池会和「当前这一层」
    /// 对不上，批量动作的落点也就不再明确。
    public func enterSelectionMode() {
        query = ""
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
        let targets = selectedItems
        guard !targets.isEmpty else { return }
        let failures = await actions.delete(targets)
        finishBatch()
        if failures > 0 {
            errorMessage = L10n.tr("%lld 项删除失败", failures)
        }
    }

    public func compressSelection() {
        let urls = selectedItems.map(\.url)
        guard !urls.isEmpty else { return }
        compressRequest = CompressRequest(urls: urls)
    }

    public func extractSelection() {
        let archives = selectedItems.filter(\.declaresArchive).map(\.archiveItem)
        guard !archives.isEmpty else {
            errorMessage = L10n.tr("选中的项目中没有压缩包")
            return
        }
        batchJob = extraction.makeBatchJob(for: archives) { [weak self] in
            self?.actions.didMutate()
        }
    }
}
