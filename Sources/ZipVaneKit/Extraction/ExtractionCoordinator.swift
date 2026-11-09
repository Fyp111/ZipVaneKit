import Foundation
import ZipVaneCore

/// 把「用户想解压什么」翻译成「一个可以开始的任务」。
///
/// 目标目录的取名、条目的过滤、引擎参数的取值都在这里汇合，首页、压缩包页、
/// 浏览器三处因此不再是三份相似的准备代码。
@MainActor
public final class ExtractionCoordinator {

    private let library: ArchiveLibrary
    private let preferences: AppPreferences

    public init(library: ArchiveLibrary, preferences: AppPreferences) {
        self.library = library
        self.preferences = preferences
    }

    /// 打开压缩包（后台线程）并准备任务。`onlyFolder` 非 nil 时只解压该目录下
    /// 的条目。
    public func makeJob(for item: ArchiveItem, onlyFolder path: [String]? = nil) async throws -> ExtractionJob {
        let url = item.url
        let archive = try await Task.detached(priority: .userInitiated) {
            try Archive(url: url)
        }.value
        return makeJob(archive: archive, item: item, onlyFolder: path)
    }

    /// 已经拿到 `Archive` 时（浏览器里）直接构造任务。
    public func makeJob(archive: Archive, item: ArchiveItem, onlyFolder path: [String]? = nil) -> ExtractionJob {
        let entries: [ArchiveEntry]
        if let path, !path.isEmpty {
            let prefix = path.joined(separator: "/") + "/"
            entries = archive.entries.filter { $0.path.hasPrefix(prefix) }
        } else {
            entries = archive.entries
        }
        var options = preferences.extractOptions
        // 混合结构的包（文件夹 + 散文件）要套一层以包名命名的目录；
        // 包名只有这一层知道（引擎只认条目）。见 `ExtractionLayout`。
        // 只解压包内某个子目录时，兜底目录跟着子目录名走——「自动生成目录」
        // 打开后不该给「素材」套一个整包名字的外层。
        options.containerName = path?.last ?? item.displayName
        return ExtractionJob(
            archive: archive,
            entries: entries,
            destination: library.makeExtractionDestination(for: item),
            options: options
        )
    }

    /// 批量解压：目标目录在此一次性分配，任务本身不碰库。
    ///
    /// 每个包解到**它自己所在的这一层**（见 `ArchiveLibrary+Extraction`），
    /// 所以这里逐条算落点；任务串行执行，同名文件按偏好自动改名。
    public func makeBatchJob(
        for archives: [ArchiveItem],
        onFinish: (@MainActor () -> Void)? = nil
    ) -> BatchExtractionJob {
        let job = BatchExtractionJob()
        job.start(
            archives: archives,
            destinations: archives.map { library.makeExtractionDestination(for: $0) },
            options: preferences.extractOptions,
            onFinish: onFinish
        )
        return job
    }
}
