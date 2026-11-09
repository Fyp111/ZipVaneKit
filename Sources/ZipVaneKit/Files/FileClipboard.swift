import Foundation
import Observation
import ZipVaneFiles

import ZipVaneL10n
/// 应用级复制/剪切剪贴板：任何页面放进来，任何文件夹都能粘贴。
///
/// 落盘策略集中在这一处：同名冲突一律改用「名称 2.ext」，从不覆盖目标里
/// 已有的内容；粘贴失败的项留在剪贴板里，可以重试。
@MainActor
@Observable
public final class FileClipboard {

    public enum Mode: Sendable {
        case copy
        case cut

        public var label: String { L10n.tr(self == .copy ? "复制" : "剪切") }
    }

    public struct Outcome: Sendable, Equatable {
        public let pasted: Int
        public let failed: Int

        public init(pasted: Int, failed: Int) {
            self.pasted = pasted
            self.failed = failed
        }
    }

    public private(set) var items: [FileItem] = []
    public private(set) var mode: Mode = .copy

    public var isEmpty: Bool { items.isEmpty }
    /// 摘要文案，供「粘贴到此处」条展示：`复制 3 项`。
    public var summary: String { L10n.tr("%@ %lld 项", mode.label, items.count) }

    public init() {}

    public func copy(_ newItems: [FileItem]) {
        guard !newItems.isEmpty else { return }
        items = newItems
        mode = .copy
    }

    public func cut(_ newItems: [FileItem]) {
        guard !newItems.isEmpty else { return }
        items = newItems
        mode = .cut
    }

    public func clear() {
        items = []
    }

    /// 粘贴落盘在后台执行：复制大文件夹（GB 级）时主线程只做首尾赋值。
    @discardableResult
    public func paste(into folder: URL) async -> Outcome {
        let snapshot = items
        let currentMode = mode
        let result = await Task.detached(priority: .userInitiated) {
            Self.performPaste(items: snapshot, mode: currentMode, into: folder)
        }.value
        items = result.remaining
        return Outcome(pasted: result.pasted, failed: result.failed)
    }

    /// 同名冲突一律「名称 2.ext」，从不覆盖；失败的项留在剪贴板里可重试。
    nonisolated private static func performPaste(
        items: [FileItem],
        mode: Mode,
        into folder: URL
    ) -> (pasted: Int, failed: Int, remaining: [FileItem]) {
        let fileManager = FileManager.default
        var pasted = 0
        var failed = 0
        var remaining: [FileItem] = []
        let destination = folder.standardizedFileURL

        for item in items {
            let sourceParent = item.url.deletingLastPathComponent().standardizedFileURL
            if mode == .cut, sourceParent == destination {
                continue // 已经在目标文件夹：剪切视为完成
            }
            do {
                let name = FileOperations.uniqueName(proposed: item.name, in: folder)
                let target = folder.appendingPathComponent(name)
                if mode == .cut {
                    try fileManager.moveItem(at: item.url, to: target)
                } else {
                    try fileManager.copyItem(at: item.url, to: target)
                }
                pasted += 1
            } catch {
                failed += 1
                remaining.append(item)
            }
        }
        return (pasted, failed, remaining)
    }
}
