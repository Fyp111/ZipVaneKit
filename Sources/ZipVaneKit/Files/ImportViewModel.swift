import Foundation
import Observation
import ZipVaneFiles

import ZipVaneL10n
/// 「导入 / 新建」动作的视图模型。
///
/// 它只认 URL 与字节：相册、相机、扫描、剪贴板这些来源的差异留在 App 的
/// Picker 桥接里，落盘规则（唯一命名、失败计数、统一刷新）只有这一份。
@MainActor
@Observable
public final class ImportViewModel {

    /// 导入目标：首页是根目录，文件夹页是当前文件夹。
    public let folder: URL

    public private(set) var isWorking = false
    public var errorMessage: String?
    /// 一次性提示（如「已粘贴 3 项」）。
    public var notice: String?

    private let actions: FileActions
    private let clipboard: FileClipboard

    public init(folder: URL, actions: FileActions, clipboard: FileClipboard) {
        self.folder = folder
        self.actions = actions
        self.clipboard = clipboard
    }

    // MARK: - 剪贴板

    public var canPaste: Bool { !clipboard.isEmpty }
    /// 「粘贴（复制 3 项）」里的那半句。
    public var pasteSummary: String { clipboard.summary }

    public func paste() async {
        let outcome = await actions.paste(into: folder)
        if outcome.failed > 0 {
            errorMessage = L10n.tr("%lld 项粘贴失败", outcome.failed)
        } else if outcome.pasted > 0 {
            notice = L10n.tr("已粘贴 %lld 项", outcome.pasted)
        }
    }

    // MARK: - 新建

    @discardableResult
    public func createFolder(named name: String) -> Bool {
        run { _ = try SpaceImport.createFolder(into: folder, name: name) }
    }

    @discardableResult
    public func createTextFile(named name: String) -> Bool {
        run { _ = try SpaceImport.createTextFile(into: folder, name: name) }
    }

    // MARK: - 导入

    /// 系统文件选择器交回的原始 URL（open 模式、带安全作用域）。
    ///
    /// 逐个先把 iCloud 占位文件下载到本地再复制：**下载不了的坏文件直接
    /// 剔除**（点名提示），不让一个坏文件毁掉整批导入。返回失败数量。
    @discardableResult
    public func importFiles(_ urls: [URL]) async -> Int {
        isWorking = true
        var failed = 0
        var unreadable: [String] = []
        for url in urls {
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }
            do {
                try await CloudMaterializer.materialize([url]) { _ in }
            } catch {
                // 云端记录损坏 / 下载失败：剔除这个文件，其余照常导入。
                failed += 1
                unreadable.append(url.lastPathComponent)
                continue
            }
            do {
                // 大文件（GB 级视频等）的 copyItem 放后台：主线程被复制
                // 冻住时连 isWorking 遮罩都画不出来。
                let source = url
                let targetFolder = folder
                _ = try await Task.detached(priority: .userInitiated) {
                    try SpaceImport.importFile(at: source, into: targetFolder)
                }.value
            } catch {
                failed += 1
            }
        }
        finish()
        if !unreadable.isEmpty {
            errorMessage = L10n.tr("已忽略无法读取的文件：%@", unreadable.joined(separator: "、"))
        } else if failed > 0 {
            errorMessage = L10n.tr("%lld 个文件导入失败", failed)
        }
        return failed
    }

    /// 写入一段二进制（相册图片、拍摄、扫描页…）；返回是否成功。
    @discardableResult
    public func write(_ data: Data, name: String) -> Bool {
        run { _ = try SpaceImport.write(data, name: name, into: folder) }
    }

    /// 批量写入多张图片：一次任务、一个遮罩、一份失败统计。
    public func writePages(_ pages: [(data: Data, name: String)]) {
        // 一张都没取到（多选里全部解码失败）时也要收掉遮罩。
        guard !pages.isEmpty else {
            isWorking = false
            return
        }
        isWorking = true
        var failed = 0
        for page in pages {
            do {
                _ = try SpaceImport.write(page.data, name: page.name, into: folder)
            } catch {
                failed += 1
            }
        }
        finish()
        if failed > 0 { errorMessage = L10n.tr("%lld 项保存失败", failed) }
    }

    /// 相机拍下的一张照片（已编码为 JPEG）。
    ///
    /// 命名规则属于落盘规则，放在这里而不是视图里——之前相机与扫描两条
    /// 路径各自在视图中拼文件名，前缀/序号规则各写一遍。
    public func addCapturedPhoto(_ jpeg: Data) {
        write(jpeg, name: SpaceImport.datedName(prefix: L10n.tr("拍摄"), ext: "jpg"))
    }

    /// 扫描仪交回的多页图片（已编码为 JPEG）：同一批共用一个时间戳，
    /// 多页时在文件名后追加页序号。
    public func addScannedPages(_ jpegs: [Data]) {
        guard !jpegs.isEmpty else { return }
        let stamp = SpaceImport.timestamp()
        let pages = jpegs.enumerated().map { index, data in
            (data: data, name: "扫描 \(stamp)\(jpegs.count == 1 ? "" : "-\(index + 1)").jpg")
        }
        writePages(pages)
    }

    /// 相册多选：字节已由 Picker 桥接取回，这里只补缺失的扩展名并落盘。
    public func addPhotoPayloads(_ payloads: [(data: Data, name: String)]) {
        writePages(payloads)
    }

    // MARK: - 记账

    public func begin() {
        isWorking = true
    }

    public func end() {
        finish()
    }

    private func run(_ body: () throws -> Void) -> Bool {
        isWorking = true
        var succeeded = true
        do {
            try body()
        } catch {
            errorMessage = FileErrorPresent.text(for: error)
            succeeded = false
        }
        finish()
        return succeeded
    }

    /// 一次落盘之后的公共收尾：库、列表快照、占用统计一起刷新。
    private func finish() {
        isWorking = false
        actions.didMutate()
    }
}
