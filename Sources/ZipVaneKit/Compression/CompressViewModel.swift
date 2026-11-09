import Foundation
import Observation
import ZipVaneCore

import ZipVaneL10n
/// 新建压缩包表单的视图模型：选源、命名、格式/压缩方式、加密校验、启动任务。
///
/// 表单规则（RAR 只能存储、不支持加密的格式自动关掉开关、密码两次一致）
/// 全在这里，视图只剩控件绑定。
@MainActor
@Observable
public final class CompressViewModel {

    public struct Source: Identifiable, Sendable {
        public let url: URL
        public let name: String
        public let isDirectory: Bool
        public let size: Int64

        public var id: String { url.path }

        public init(url: URL, name: String, isDirectory: Bool, size: Int64) {
            self.url = url
            self.name = name
            self.isDirectory = isDirectory
            self.size = size
        }
    }

    public private(set) var sources: [Source] = []
    /// 被拒收的选中项：iCloud 记录损坏、读不出字节的文件不该进列表。
    public private(set) var rejectedNames: [String] = []
    public var archiveName = ""

    public var format: ArchiveWriteFormat = .zip {
        didSet { applyFormatRules() }
    }

    /// 默认停在「一般」（deflate 6 / BZIP2 块 6）：三档里唯一适合不加思索
    /// 直接用的那档。标准档是为了「快」而牺牲压缩率，强力档只在文本类内容上
    /// 再省 0.1–1%，都不该是默认。
    public var compression: CompressionMode = .normal
    public var encrypt = false
    public var password = ""
    public var confirmation = ""
    public var useAES = true
    public var errorText: String?

    public let job = CompressionJob()
    private let library: ArchiveLibrary
    /// 产物落点：用户所在的那一层目录；`nil` 表示收进压缩包库。
    private let destinationDirectory: URL?

    public init(library: ArchiveLibrary, destinationDirectory: URL? = nil) {
        self.library = library
        self.destinationDirectory = destinationDirectory
    }

    // MARK: - 源

    public func add(urls: [URL]) {
        rejectedNames = []
        for url in urls where !sources.contains(where: { $0.url == url }) {
            // open 模式选择器交回的安全作用域 URL，读元数据也先开访问。
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey, .nameKey])
            let name = values?.name ?? url.lastPathComponent
            // 选中的文件里如果有坏的云端文件，先挡在门外——否则要等到
            // 压缩时才报 NSFileProviderError（-5009），体验很差。
            if CloudMaterializer.rejectionReason(for: url) != nil {
                rejectedNames.append(name)
                continue
            }
            sources.append(Source(
                url: url,
                name: name,
                isDirectory: values?.isDirectory ?? false,
                size: Int64(values?.fileSize ?? 0)
            ))
        }
        if archiveName.isEmpty, let first = sources.first {
            archiveName = (first.name as NSString).deletingPathExtension
        }
    }

    public func remove(_ id: String) {
        sources.removeAll { $0.id == id }
    }

    public func recordPickerFailure(_ error: Error) {
        errorText = FileErrorPresent.text(for: error)
    }

    /// 选择器结果分流：成功项进列表，失败项转成人话提示。
    /// 视图不再自己 switch `Result`。
    public func add(pickerResult: Result<[URL], Error>) {
        switch pickerResult {
        case .success(let urls): add(urls: urls)
        case .failure(let error): recordPickerFailure(error)
        }
    }

    /// 表单的调试预填（截图/自动化用）：一次配好加密与密码。
    public func applyEncryptedPreset(name: String, password: String) {
        archiveName = name
        encrypt = true
        useAES = true
        self.password = password
        confirmation = password
    }

    // MARK: - 校验

    /// 不合法的密码说明；`nil` 表示可以开始。
    public var passwordIssue: String? {
        guard encrypt else { return nil }
        if password.isEmpty { return L10n.tr("请输入密码") }
        if password.count < 4 { return L10n.tr("密码至少 4 位") }
        if password != confirmation { return L10n.tr("两次输入的密码不一致") }
        return nil
    }

    public var canStart: Bool {
        !sources.isEmpty && passwordIssue == nil && job.phase != .working
    }

    public var isWorking: Bool { job.phase == .working }

    /// 压缩方式控件是否该出现。TAR 只是把文件首尾相接，压根没有压缩步骤，
    /// 给它一个「标准/一般/强力」只会让人以为有用。
    public var showsCompressionPicker: Bool { format != .tar }

    /// 压缩方式的说明：格式不同，档位落到不同参数上。
    public var compressionHint: String {
        switch format {
        case .tar:
            return L10n.tr("需要压缩请改用 ZIP 或 7Z")
        case .sevenZip:
            return L10n.tr("BZIP2 实心打包，档位决定块大小")
        case .zip, .tarGz, .tarBz2, .tarXz:
            return compression.shortDescription
        }
    }

    public var encryptionHint: String {
        if !format.supportsEncryption {
            return L10n.tr("%@ 格式不支持密码保护，选择 ZIP 即可设置密码。", format.displayName)
        }
        if !encrypt {
            return L10n.tr("不加密，任何人拿到文件都能直接打开。")
        }
        return useAES
            ? L10n.tr("强加密，WinZip / 7-Zip / 新版归档实用工具可打开。")
            : L10n.tr("传统 ZipCrypto，几乎所有工具都能打开，但强度较弱，仅适合防误看。")
    }

    // MARK: - 任务

    public func start() {
        errorText = nil
        let encryption: ArchiveEncryption
        if encrypt {
            encryption = useAES ? .aes256(password: password) : .zipCrypto(password: password)
        } else {
            encryption = .none
        }
        let destination = library.proposedArchiveURL(
            name: archiveName,
            fileExtension: format.fileExtension,
            in: destinationDirectory
        )
        job.start(
            items: sources.map(\.url),
            destination: destination,
            options: ArchiveWriteOptions(
                format: format,
                compression: compression,
                encryption: encryption,
                replaceExisting: true
            )
        )
    }

    public func cancel() {
        job.cancel()
    }

    /// 打包结束后的收尾：刷新库并返回新条目（失败或未完成时返回 nil）。
    ///
    /// 产物落在文件树的子目录里时库并不认识它，这里同样返回 nil —— 调用方
    /// 不能拿 nil 当成「没成功」，该关面板还是要关，只是不去定位库条目。
    public func consumeFinishedArchive() -> ArchiveItem? {
        guard job.phase == .finished, let result = job.result else { return nil }
        library.reload()
        return library.item(at: result.url)
    }

    // MARK: - 内部

    private func applyFormatRules() {
        if !format.supportsEncryption { encrypt = false }
    }
}
