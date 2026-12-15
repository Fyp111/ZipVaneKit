// swift-tools-version: 6.0
import PackageDescription

/// ZipVane's application layer: the domain services (archive library, import,
/// clipboard, search history, jobs) and one view model per screen.
///
/// It deliberately imports no SwiftUI and no UIKit, so every rule here —
/// naming, deduplication, batch actions, search debouncing — is unit-testable
/// without a render loop. The app target stays a thin SwiftUI shell.
let package = Package(
    name: "ZipVaneKit",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(name: "ZipVaneKit", targets: ["ZipVaneKit"])
    ],
    dependencies: [
        .package(url: "https://github.com/fuyunpeng/ZipVaneCore.git", from: "0.1.0"),
        .package(url: "https://github.com/fuyunpeng/ZipVaneFiles.git", from: "0.1.0"),
        .package(url: "https://github.com/fuyunpeng/ZipVanePreview.git", from: "0.1.0"),
        .package(url: "https://github.com/fuyunpeng/ZipVaneL10n.git", from: "0.1.0"),
        .package(url: "https://github.com/fuyunpeng/ZipVaneLog.git", from: "0.1.0")
    ],
    targets: [
        .target(
            name: "ZipVaneKit",
            dependencies: [
                .product(name: "ZipVaneCore", package: "ZipVaneCore"),
                // 词汇类型（ArchiveFormat / ExtractOptions 等）直接来自 Foundation
                // 产品。此前靠 ZipVaneCore 的 @_exported 蹭链接，静态构建看不出问题，
                // 测试 bundle 的动态变体会因缺符号而链接失败——显式声明。
                .product(name: "ZipVaneFoundation", package: "ZipVaneCore"),
                .product(name: "ZipVaneFiles", package: "ZipVaneFiles"),
                .product(name: "ZipVanePreview", package: "ZipVanePreview"),
                .product(name: "ZipVaneL10n", package: "ZipVaneL10n"),
                .product(name: "ZipVaneLog", package: "ZipVaneLog")
            ],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "ZipVaneKitTests",
            dependencies: ["ZipVaneKit"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
