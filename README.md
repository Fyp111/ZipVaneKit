# ZipVaneKit

ZipVane 的应用层与领域服务包，包含归档库、导入、剪贴板、搜索历史、任务编排和屏幕视图模型。

该包不依赖 SwiftUI 或 UIKit，适合在没有渲染循环的环境中测试业务规则。

## 平台

- iOS 17+
- macOS 14+

## 安装

```swift
dependencies: [
    .package(url: "https://github.com/fuyunpeng/ZipVaneKit.git", from: "0.1.0")
]
```

## 产品

| Product | 说明 |
| --- | --- |
| `ZipVaneKit` | 应用层服务与视图模型 |

## 依赖

- `ZipVaneCore`
- `ZipVaneFiles`
- `ZipVanePreview`
- `ZipVaneL10n`
- `ZipVaneLog`

## 测试

```bash
swift test
```
