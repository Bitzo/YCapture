<div align="center">
  <img src="docs/assets/ycapture-icon.png" width="112" height="112" alt="YCapture 应用图标">
  <h1>YCapture</h1>
  <p>macOS 菜单栏截图工具，支持区域截图、窗口截图、滚动长截图、标注和桌面钉图。</p>
  <p>支持 Apple 芯片与 Intel Mac · macOS 14 或更高版本 · 默认截图快捷键 <kbd>⌥⇧⌘2</kbd></p>
  <p>
    <a href="https://github.com/Bitzo/YCapture/releases"><strong>下载</strong></a> ·
    <a href="#快速开始">快速开始</a> ·
    <a href="CHANGELOG.md">更新日志</a> ·
    <a href="https://github.com/Bitzo/YCapture/issues">问题反馈</a>
  </p>
</div>

![YCapture 区域截图界面，显示选区尺寸、宽高比及标注工具栏](docs/assets/ycapture-preview.png)

## 快速开始

1. 在 [GitHub Releases](https://github.com/Bitzo/YCapture/releases) 的 Assets 下按你的 Mac 架构下载对应的 `.dmg` 安装包（Apple 芯片选 `arm64`，Intel 芯片选 `x86_64`）。
2. 打开 DMG，将 `YCapture.app` 拖入「应用程序」，再从「应用程序」打开。启动后可在屏幕顶部的菜单栏找到 YCapture 图标。
3. 首次使用时，在 YCapture「设置 → 通用 → 截图」查看并[开启屏幕录制权限](#屏幕录制权限)。
4. 按 `⌥⇧⌘2` 或选择菜单栏 →「截图」。拖动框选区域，或悬停高亮后单击窗口。标注完成后，点击「完成」将截图复制到剪贴板。

如果 macOS 阻止打开，从项目发布页下载安装包并确认来源后，可在「系统设置 → 隐私与安全性」中点击「仍要打开」。[Apple 打开 App 的说明](https://support.apple.com/zh-cn/102445)

## 主要功能

### 区域截图

拖动框选，借助辅助线对齐，并实时查看选区尺寸和宽高比。支持整屏截图和选区调整。

### 窗口截图

悬停识别窗口，单击截取整个窗口并原位标注。

### 滚动截图

框选区域后按 `S` 开始滚动截图。支持纵向和横向拼接，实时预览长图，完成后复制到剪贴板。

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

支持圆角形状、曲线箭头、文字、带引线的备注、自动编号、马赛克和聚焦遮罩。马赛克提供像素块与高斯模糊两种模式。已有标注可移动、缩放和修改样式，各工具会单独记忆设置。

### 输出与桌面钉图

截图可复制到剪贴板、保存为 PNG、通过隔空投送分享，或钉在桌面上置顶查看。钉图支持移动、缩放和再次标注。

## 常用快捷键

| 快捷键 | 操作 |
| --- | --- |
| `⌥⇧⌘2` | 开始区域截图 |
| `F` | 选区阶段截取鼠标所在的屏幕，标注阶段切换到聚焦工具 |
| `S` | 框选后开始滚动截图 |
| `D` | 标注时打开隔空投送 |
| `V` | 退出当前绘制工具，也可再次点击当前工具 |
| `⌘Z` / `⇧⌘Z` | 撤销 / 重做 |
| `Esc` | 取消选区或关闭编辑器 |

## 设置与更新

从菜单栏打开「设置…」（`⌘,`）。「工具」页列出工具说明和快捷键，「关于」页显示版本及构建号。

- **通用 → 截图**。可重新录制全局截图快捷键、恢复默认，并查看屏幕录制权限状态。
- **通用 → 保存**。可设置默认目录，在每次询问和直接保存之间切换，并自定义文件名模板和重名编号。
- **通用 → 应用**。可设置登录时启动、显示菜单栏图标和自动下载更新。隐藏菜单栏图标后，可从 Finder 的「应用程序」再次打开 YCapture 进入设置，仍可用全局快捷键截图。

### 屏幕录制权限

区域、窗口和滚动截图都需要屏幕录制权限。如果「设置 → 通用 → 截图」显示「未授权」，点击「请求授权」。系统没有授予权限时，YCapture 会打开系统设置，也可直接点「打开系统设置…」。在「隐私与安全性」的录屏权限列表中开启 YCapture，再按系统提示重新打开应用。[Apple 录屏权限说明](https://support.apple.com/zh-cn/guide/mac-help/mchl592e5686/mac)

### 自动更新

「自动下载更新」默认开启。运行期间，YCapture 每小时通过 GitHub 检查新版本，下载后会提示安装。也可以在菜单栏选择「检查更新…」。点击「立即安装」会打开 DMG，将新版拖入「应用程序」替换即可。

截图和标注在 Mac 本地处理。检查更新与下载安装包会连接 GitHub，隔空投送由 macOS 处理。

## 问题反馈

快捷键无响应时，可先从菜单栏点击「截图」。如果菜单可以截图，可到设置里换一个快捷键。如果提示缺少屏幕录制权限，请按[权限设置步骤](#屏幕录制权限)检查授权。

反馈问题时请附上 macOS 版本、YCapture 版本和构建号，以及复现步骤。可从菜单栏的「支持与反馈」打开项目仓库。[GitHub Issues](https://github.com/Bitzo/YCapture/issues)

## 从源码构建

需要 macOS 14 或更高版本，以及提供 Swift 5.9 或更新版本的 Xcode Command Line Tools。在仓库根目录执行以下命令。

```bash
./Scripts/build-app.sh                # 构建 dist/YCapture.app
./Scripts/package-dmg.sh              # 沿用当前构建号，重新构建并打包
./Scripts/package-dmg.sh --bump-build # 递增本地构建号并打包
```

本地 DMG 文件名形如 `YCapture-<版本>-build<构建号>-<架构>.dmg`。清理旧安装包时，保留 `dist/.ycapture-build-number` 可继续编号。可通过 `YCAPTURE_ARCH=arm64` 或 `YCAPTURE_ARCH=x86_64` 指定目标架构（默认使用当前机器架构），通过 `SIGN_IDENTITY` 与 `SIGN_KEYCHAIN` 指定已导入钥匙串的签名身份。

<details>
<summary>开发与发布约定</summary>

- 改动截图工具入口或名称时，同步检查标注工具栏、设置中的「工具」页和本 README。标注预览和导出应共用渲染逻辑。
- 改动滚动截图时，运行 [`./Scripts/test-scroll.sh`](Scripts/test-scroll.sh)，验证纵向、横向及回滚重叠拼接。打包后检查 DMG 能否挂载、应用签名以及 `Info.plist` 中的版本与构建号。
- 日常改动写入 [更新日志](CHANGELOG.md) 的「未发布」段落。发布时填写版本和日期，并更新 [构建脚本](Scripts/build-app.sh) 中的 `CFBundleShortVersionString` 和 [AppPreferences.swift](Sources/YCapture/AppPreferences.swift) 中的备用版本号。
- 推送与正式版本一致的 `v<版本>` 标签后，[GitHub Actions](.github/workflows/package-macos.yml) 会根据工作流运行编号和重试次数生成构建号，分别打包 `arm64` 和 `x86_64` 安装包并创建 Release 草稿。核对安装包和更新日志后，在 GitHub 发布草稿。
- 仅替换同一版本的 GitHub Release 安装包时，用 `./Scripts/package-dmg.sh --bump-build` 生成更高构建号的签名包，并在 Release 说明中记录构建号和对应源码提交。已安装该版本的用户可手动下载覆盖。
- README 图标取自 [应用图标生成脚本](Scripts/draw-app-icon.swift) 输出的 256 像素 PNG。应用图标更新时可同步替换。

</details>
