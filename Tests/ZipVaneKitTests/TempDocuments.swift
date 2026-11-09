import Foundation
import Testing
@testable import ZipVaneKit

/// 共享的临时目录夹具：每个测试一个干净的 Documents。
struct TempDocuments {
    let url: URL

    init() {
        url = FileManager.default.temporaryDirectory
            .appendingPathComponent("ZipVaneKitTests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    func makeFile(_ name: String, bytes: Int = 8) -> URL {
        let target = url.appendingPathComponent(name)
        try? FileManager.default.createDirectory(
            at: target.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        FileManager.default.createFile(atPath: target.path, contents: Data(repeating: 0x41, count: bytes))
        return target
    }

    func cleanUp() {
        try? FileManager.default.removeItem(at: url)
    }
}
