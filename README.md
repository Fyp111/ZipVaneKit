# ZipVaneKit

[![CI](https://github.com/Fyp111/ZipVaneKit/actions/workflows/ci.yml/badge.svg)](https://github.com/Fyp111/ZipVaneKit/actions/workflows/ci.yml)

ZipVane 的应用层与领域服务包，包含归档库、导入、剪贴板、搜索历史、任务编排和屏幕视图模型。

该包不依赖 SwiftUI 或 UIKit，适合在没有渲染循环的环境中测试业务规则。

## 定位（先看这里）

- **一句话**：ZipVane 的**应用层/编排层**——把下面各底层包拼成"一个能用的解压 App"，是业务规则的汇聚点。
- **它解决什么**：管理归档库与导入、文件剪贴板与批量操作、搜索历史、解压/压缩任务编排，并提供首页/文件列表/压缩包库/设置等屏幕的 ViewModel。
- **在体系中的位置**：最顶层，依赖 `ZipVaneCore` / `ZipVaneFiles` / `ZipVanePreview` / `ZipVaneL10n` / `ZipVaneLog`；由 App 工程（内网 `iOSDev/ZipVane`）消费。
- **什么时候用**：要复用整套业务流程、或在没有 UI 的环境下测试业务逻辑时。
- **什么时候不用**：只想做单个底层能力（解压、预览、文件浏览、多语言）时，直接引对应的下层包，不必带上一整层。
- **推荐起点**：想搞懂整套项目，从下面的「整套体系地图」读起。

## 整套体系地图（ZipVane 是什么）

Github 上的 `Fyp111/*` 这一组 SPM 包合起来就是 **ZipVane**——一个解压/文件管理类 iOS·macOS App 的模块化拆分。主 App 工程在内网 `iOSDev/ZipVane`，这里是可复用的能力包。**一句话记住：底层给零件，Kit 负责组装，App 负责界面。**

### 依赖关系（箭头 = "依赖"，从上层指向下层）

```mermaid
graph TD
    App["App（内网 iOSDev/ZipVane）"]
    Kit["ZipVaneKit · 编排层"]
    Files["ZipVaneFiles · 文件层"]
    Preview["ZipVanePreview · 预览层"]
    Core["ZipVaneCore · 解压引擎"]
    Theme["ZipVaneTheme · 主题"]
    L10n["ZipVaneL10n · 多语言"]
    Log["ZipVaneLog · 日志"]
    Alert["AlertKit · 弹窗"]
    Edit["ImageEditKit · 图片编辑"]

    App --> Kit
    App --> Alert
    App --> Edit
    Kit --> Files
    Kit --> Preview
    Kit --> Core
    Kit --> L10n
    Kit --> Log
    Files --> Core
    Files --> L10n
    Preview --> Core
    Preview --> Theme
    Preview --> L10n
    Core --> L10n
    Edit --> L10n
    Edit --> Alert
```

### 各包一览

| 包 | 一句话用途 | 被谁依赖 | 依赖谁 |
| --- | --- | --- | --- |
| `ZipVaneKit` | 应用层编排 + 屏幕 ViewModel | App | Core / Files / Preview / L10n / Log |
| `ZipVaneFiles` | 文件浏览、排序、置顶、增删改移 | Kit | L10n / Core(Foundation) |
| `ZipVanePreview` | 图片/文本/PDF/音视频/Office 预览 | Kit | L10n / Core / Theme |
| `ZipVaneCore` | ZIP/TAR/GZ/BZ2/XZ/7Z/RAR 解压与压缩 | Files / Preview / Kit | L10n |
| `ZipVaneTheme` | 色板、主题预设、切换状态 | Preview / App | —（零依赖） |
| `ZipVaneL10n` | 8 语言运行时、即时切换 | 几乎所有包 | —（零依赖） |
| `ZipVaneLog` | 分级日志、落盘与轮转 | Kit | —（零依赖） |
| `AlertKit` | 弹窗/Toast/Loading/倒计时 | ImageEditKit / App | —（零第三方依赖） |
| `ImageEditKit` | 图片裁剪/调整/滤镜编辑器 | App | L10n / AlertKit |

> 时间一长想不起某个包干嘛用，点开它的 README 看开头「定位（先看这里）」即可。

## 平台

- iOS 17+
- macOS 14+

## 安装

```swift
dependencies: [
    .package(url: "https://github.com/Fyp111/ZipVaneKit.git", from: "0.1.0")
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
