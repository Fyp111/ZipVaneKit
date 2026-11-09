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
        .package(path: "../ZipVaneCore"),
        .package(path: "../ZipVaneFiles"),
        // 预览模型层：翻页页面的元数据与类型嗅探（业务层编排需要它）。
        .package(path: "../ZipVanePreview"),
        // 多语言运行时：视图模型的用户可见文案走 L10n 表。
        .package(path: "../ZipVaneL10n"),
        // 零依赖日志库：解压/打包任务的关键路径埋点。
        .package(path: "../ZipVaneLog")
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
