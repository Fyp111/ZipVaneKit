import Foundation
import ZipVaneCore
import ZipVaneFiles

extension FileItem {

    /// 浏览器里的文件 → 压缩包库条目（压缩包浏览页需要后者）。
    public var archiveItem: ArchiveItem {
        ArchiveItem(
            url: url,
            name: name,
            size: size,
            modified: modified,
            format: ArchiveFormatDetector.detect(url: url)
        )
    }
}
