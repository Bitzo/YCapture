<div align="center">
  <img src="docs/assets/ycapture-preview.png" width="100%" alt="YCapture 选区、序号箭头和标注工具栏">
  <p>在 Mac 上框选画面，直接标注、复制或钉在桌面上。</p>
  <p>支持 Apple 芯片与 Intel Mac · macOS 14 或更高版本 · 默认截图快捷键 <kbd>⌥⇧⌘2</kbd></p>
  <p>
    <a href="https://github.com/Bitzo/YCapture/releases/latest"><img src="https://img.shields.io/github/v/release/Bitzo/YCapture?style=flat-square&amp;color=007AFF" alt="最新版本"></a>
    <a href="https://github.com/Bitzo/YCapture/releases"><img src="https://img.shields.io/github/downloads/Bitzo/YCapture/total?style=flat-square&amp;color=34C759" alt="累计下载量"></a>
    <a href="#快速开始"><img src="https://img.shields.io/badge/macOS-14%2B-555555?style=flat-square&amp;logo=apple" alt="macOS 14+"></a>
    <a href="LICENSE"><img src="https://img.shields.io/badge/license-GPL--3.0-5856D6?style=flat-square" alt="GPL-3.0-only"></a>
    <a href="https://github.com/Bitzo/YCapture/actions/workflows/package-macos.yml"><img src="https://img.shields.io/github/actions/workflow/status/Bitzo/YCapture/package-macos.yml?style=flat-square&amp;label=build" alt="macOS 打包状态"></a>
  </p>
  <p>
    <a href="README.md">English</a> ·
    <a href="https://ycapture.alieliefun.com/zh/">官网</a> ·
    <a href="https://github.com/Bitzo/YCapture/releases/latest"><strong>下载</strong></a> ·
    <a href="#快速开始">快速开始</a> ·
    <a href="CHANGELOG.zh-CN.md">更新日志</a> ·
    <a href="https://github.com/Bitzo/YCapture/issues">问题反馈</a>
  </p>
</div>

## 功能预览

| 选区内标注 | 滚动长截图 |
| :--- | :--- |
| ![用序号和箭头指向预订按钮，用荧光笔突出起飞时间](docs/assets/ycapture-annotation.jpg) | ![左侧为网页选区，右侧为放大的拼接长图预览](docs/assets/ycapture-scroll.jpg) |
| 框选后直接画箭头、加序号，用荧光笔标出重点。 | 框选后按 `S`，边滚动边预览拼接结果。 |

## 快速开始

1. 在 [GitHub Releases](https://github.com/Bitzo/YCapture/releases) 的 Assets 下按你的 Mac 架构下载对应的 `.dmg` 安装包（Apple 芯片选 `arm64`，Intel 芯片选 `x86_64`）。
2. 打开 DMG，将 `YCapture.app` 拖入「应用程序」，再从「应用程序」打开。启动后可在屏幕顶部的菜单栏找到 YCapture 图标。
3. 首次使用时，在 YCapture「设置 → 通用 → 权限」查看并[开启屏幕录制权限](#屏幕录制权限)。
4. 按 `⌥⇧⌘2` 或选择菜单栏 →「截图」。拖动鼠标框选区域，或将指针移到窗口上，待窗口高亮后单击。标注完成后，点击「完成」将截图复制到剪贴板。

如果 macOS 阻止打开，从项目发布页下载安装包并确认来源后，可在「系统设置 → 隐私与安全性」中点击「仍要打开」。[Apple 打开 App 的说明](https://support.apple.com/zh-cn/102445)

## 主要功能

### 截图方式

| 方式 | 操作 |
| --- | --- |
| 区域截图 | 拖动框选，借助辅助线对齐边缘。选区会实时显示尺寸和宽高比，可继续调整 |
| 窗口截图 | 将指针移到目标窗口，高亮后单击即可截取整个窗口并原位标注 |
| 整屏截图 | 在选区阶段按 `F` 截取指针所在的屏幕 |
| 滚动截图 | 框选后按 `S`，纵向或横向滚动并实时预览拼接结果，确认后复制长图 |

在「设置 → 截图 → 窗口截图」可以添加透明阴影，并预览浓度、模糊半径和偏移的变化。

### 浮动缩略图

截图完成后，缩略图默认在屏幕右下角停留 **8 秒**。将指针移到缩略图上可暂停倒计时。

- **单击**预览原图，**拖动**可将图片放到访达、聊天窗口或文档中。
- **右键**可选择预览、复制、保存、分享或关闭。关闭缩略图不会删除历史记录。

在「设置 → 历史记录 → 浮动缩略图」中可更换显示角落、调整停留时间或关闭缩略图。即使关闭历史缓存，仍可使用浮动缩略图。

### 截图历史

![屏幕顶部展开的截图历史，以及窗口和刘海两种入口的设置](docs/assets/ycapture-history.png)

从菜单栏选择「历史记录」，最近的截图排在最前面。**单击历史卡片中的图片即可复制**，也可以直接拖出图片。右键单击或打开「…」菜单，可预览原图、复制、保存、分享或删除单张截图。

在「设置 → 历史记录 → 历史入口」中选择打开方式。

- **窗口** — 从菜单栏打开独立窗口，也可在「设置 → 快捷键」中录制「历史记录快捷键」。默认未绑定，设置后即使隐藏菜单栏图标也能使用。
- **刘海** — 在带刘海的 Mac 上，将指针悬停在刘海区域或单击展开历史面板。展开方式可选，面板本身也能被截图。无刘海的屏幕仍可通过菜单栏或快捷键打开窗口。

#### 缓存与自动清理

默认在本机缓存最近 **30 张**截图，自动清理已缓存 **7 天**的截图。超过数量上限时，最早的截图会先被删除。需要长期保留的图片，请单独保存为 PNG。

- 在「设置 → 历史记录 → 本地缓存」可直接输入缓存数量。打开「自动清理 → 设置…」可按小时或天调整保留时长，保存前会显示将清理的张数。
- 关闭「自动清理」后仍受数量上限限制。关闭「缓存截图」会停止新增并收起下方设置，已有缓存仍按原规则清理。
- 在历史窗口中点击「清空…」可删除全部缓存。清空历史或自动清理都不会删除另行保存的文件。

### 工具一览

| 工具 | 快捷键 |
| --- | --- |
| 矩形、圆形 | `R`、`O` |
| 线条、箭头 | `L`、`A` |
| 画笔、荧光笔 | `P`、`H` |
| 文本、计数点、备注 | `T`、`N`、`C` |
| 马赛克、聚焦 | `M`、`F` |
| 滚动截图 | `S` |
| 隔空投送 | `D` |

### 标注

支持圆角形状、曲线箭头、文字、带引线的备注、自动编号、马赛克和聚焦遮罩。马赛克提供像素块与高斯模糊两种模式。已有标注可移动、缩放和修改样式，每种工具都会记住上次使用的设置。

### 输出与桌面钉图

截图可复制到剪贴板、保存为 PNG、通过隔空投送分享，或钉在桌面上置顶查看。钉图支持移动、缩放和再次标注。

## 常用快捷键

| 快捷键 | 操作 |
| --- | --- |
| `⌥⇧⌘2` | 开始截图，可在「设置 → 快捷键」中更改 |
| 自定义 | 打开历史记录窗口，在「设置 → 快捷键」中录制 |
| `F` | 选区阶段截取鼠标所在的屏幕，标注阶段切换到聚焦工具 |
| `S` | 框选后开始滚动截图 |
| `D` | 标注时打开隔空投送 |
| `Return` / `Enter` | 未选中或编辑标注时，复制截图并关闭编辑器 |
| `V` | 退出当前绘制工具，也可再次点击当前工具 |
| `⌘Z` / `⇧⌘Z` | 撤销 / 重做 |
| `Esc` | 取消选区或关闭编辑器 |

## 设置与更新

从菜单栏打开「设置…」（`⌘,`）。隐藏菜单栏图标后，可从访达的「应用程序」再次打开 YCapture 进入设置。

| 设置 | 可调整或查看的内容 |
| --- | --- |
| 通用 | 界面语言、登录时启动、菜单栏图标、屏幕录制权限和自动更新 |
| 截图 | 设置保存目录、是否每次询问保存位置、文件名模板、重名编号和窗口截图阴影 |
| 历史记录 | 配置[浮动缩略图](#浮动缩略图)、[历史入口](#截图历史)和[缓存规则](#缓存与自动清理) |
| 快捷键 | 录制截图和历史记录的全局快捷键，查看标注、滚动截图和隔空投送的按键 |
| 关于 | 查看版本和构建号 |

界面内置简体中文和英文。默认按 macOS 的首选语言顺序匹配，均不受支持时使用英文。可在「设置 → 通用 → 应用 → 语言」即时切换，选择会保留到下次启动。

### 屏幕录制权限

区域、窗口和滚动截图都需要屏幕录制权限。如果「设置 → 通用 → 权限」显示「未授权」，点击「请求授权」。系统没有授予权限时，YCapture 会打开系统设置，也可直接点「打开系统设置…」。在「隐私与安全性」的录屏权限列表中开启 YCapture，再按系统提示重新打开应用。[Apple 录屏权限说明](https://support.apple.com/zh-cn/guide/mac-help/mchl592e5686/mac)

### 自动更新

「自动下载更新」默认开启。运行期间，YCapture 每小时通过 GitHub 检查新版本，下载后会提示安装。也可以在菜单栏选择「检查更新…」。点击「立即安装」会打开 DMG，将新版拖入「应用程序」替换即可。

截图、标注和历史缓存均在 Mac 本地处理。检查更新与下载安装包会连接 GitHub，隔空投送由 macOS 处理。

## 贡献语言包

新增或改进翻译时，可在 [Languages](Sources/YCapture/Languages) 提交语言字典。构建会自动收录字典，语言菜单会自动列出新增语言。文件格式、占位符和本地验证步骤见[语言包贡献指南](docs/translations.md#中文)。

## 问题反馈

快捷键无响应时，可先从菜单栏点击「截图」。如果菜单可以截图，可到设置里换一个快捷键。如果提示缺少屏幕录制权限，请按[权限设置步骤](#屏幕录制权限)检查授权。

反馈问题时请附上 macOS 版本、YCapture 版本和构建号，以及复现步骤。可从菜单栏的「支持与反馈」打开项目仓库。[GitHub Issues](https://github.com/Bitzo/YCapture/issues)

## 从源码构建

需要 macOS 14 或更高版本，以及提供 Swift 5.9 或更新版本的 Xcode Command Line Tools。在仓库根目录执行以下命令。

```bash
./Scripts/build-app.sh                    # 构建号加一，生成 dist/YCapture.app
./Scripts/package-dmg.sh                  # 构建号加一，构建并打包
./Scripts/package-dmg.sh --no-bump-build  # 沿用当前构建号打包，build-app.sh 也支持此参数
```

本地 DMG 文件名形如 `YCapture-<版本>-build<构建号>-<架构>.dmg`。清理旧安装包时，保留 `dist/.ycapture-build-number` 可继续编号。可通过 `YCAPTURE_ARCH=arm64` 或 `YCAPTURE_ARCH=x86_64` 指定目标架构（默认使用当前机器架构），通过 `SIGN_IDENTITY` 与 `SIGN_KEYCHAIN` 指定已导入钥匙串的签名身份。

<details>
<summary>开发与发布约定</summary>

- 改动截图工具入口或名称时，同步检查标注工具栏、设置中的「快捷键」页和本 README。标注预览和导出应共用渲染逻辑。
- 改动历史缓存时，可运行 [HistoryStoreTests.swift](Tests/HistoryStoreTests.swift) 检查数量上限、过期清理和删除范围。

  ```bash
  mkdir -p .build
  swiftc Sources/YCapture/HistoryStore.swift Tests/HistoryStoreTests.swift -o .build/test-history
  .build/test-history
  ```

- 改动滚动截图时，运行 [`./Scripts/test-scroll.sh`](Scripts/test-scroll.sh)，验证纵向、横向及回滚重叠拼接。打包后检查 DMG 能否挂载、应用签名以及 `Info.plist` 中的版本与构建号。
- 日常改动同步写入[中文更新日志](CHANGELOG.zh-CN.md)的「未发布」和[英文更新日志](CHANGELOG.md)的「Unreleased」段落。发布时填写版本和日期，并更新 [构建脚本](Scripts/build-app.sh) 中的 `CFBundleShortVersionString` 和 [AppPreferences.swift](Sources/YCapture/AppPreferences.swift) 中的备用版本号。
- 推送与正式版本一致的 `v<版本>` 标签后，[GitHub Actions](.github/workflows/package-macos.yml) 会根据工作流运行编号和重试次数生成构建号，分别打包 `arm64` 和 `x86_64` 安装包并创建 Release 草稿。核对安装包和更新日志后，在 GitHub 发布草稿。
- 仅替换同一版本的 GitHub Release 安装包时，用 `./Scripts/package-dmg.sh` 生成更高构建号的签名包，并在 Release 说明中记录构建号和对应源码提交。已安装该版本的用户可手动下载覆盖。
- README 图标取自 [应用图标生成脚本](Scripts/draw-app-icon.swift) 输出的 256 像素 PNG。应用图标更新时可同步替换。

</details>

## 开源许可

YCapture 的源代码采用 [GNU 通用公共许可证第 3 版](LICENSE)（仅限第 3 版，`GPL-3.0-only`）。

权利人保留 YCapture 名称、Logo、应用图标及其他品牌素材的商标权。本许可不授权使用这些标识暗示修改版由官方发布或获得项目方认可。
