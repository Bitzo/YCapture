<div align="center">
  <img src="docs/assets/ycapture-preview.png" width="100%" alt="YCapture selection, numbered arrow and annotation toolbar">
  <p>Capture a region on your Mac, annotate it in place, then copy it or pin it to your desktop.</p>
  <p>Apple silicon and Intel Macs · macOS 14 or later · Default capture shortcut <kbd>⌥⇧⌘2</kbd></p>
  <p>
    <a href="https://github.com/Bitzo/YCapture/releases/latest"><img src="https://img.shields.io/github/v/release/Bitzo/YCapture?style=flat-square&amp;color=007AFF" alt="Latest release"></a>
    <a href="https://github.com/Bitzo/YCapture/releases"><img src="https://img.shields.io/github/downloads/Bitzo/YCapture/total?style=flat-square&amp;color=34C759" alt="Total release downloads"></a>
    <a href="#quick-start"><img src="https://img.shields.io/badge/macOS-14%2B-555555?style=flat-square&amp;logo=apple" alt="macOS 14+"></a>
    <a href="LICENSE"><img src="https://img.shields.io/badge/license-GPL--3.0-5856D6?style=flat-square" alt="GPL-3.0-only"></a>
    <a href="https://github.com/Bitzo/YCapture/actions/workflows/package-macos.yml"><img src="https://img.shields.io/github/actions/workflow/status/Bitzo/YCapture/package-macos.yml?style=flat-square&amp;label=build" alt="macOS packaging status"></a>
  </p>
  <p>
    <a href="README.zh-CN.md">简体中文</a> ·
    <a href="https://ycapture.alieliefun.com/en/">Website</a> ·
    <a href="https://github.com/Bitzo/YCapture/releases/latest"><strong>Download</strong></a> ·
    <a href="#quick-start">Quick Start</a> ·
    <a href="CHANGELOG.md">Changelog</a> ·
    <a href="https://github.com/Bitzo/YCapture/issues">Feedback</a>
  </p>
</div>

## Feature Preview

| Annotate in place | Scrolling capture |
| :--- | :--- |
| ![A numbered arrow points to the booking button and the departure time is highlighted](docs/assets/ycapture-annotation.jpg) | ![Selected webpage section beside an enlarged preview of the stitched page](docs/assets/ycapture-scroll.jpg) |
| Add arrows, numbered markers and highlights directly in the selection. | Press `S` after selecting an area to preview the stitched image as you scroll. |

## Quick Start

1. Download the `.dmg` for your Mac under Assets on [GitHub Releases](https://github.com/Bitzo/YCapture/releases). Choose `arm64` for Apple silicon or `x86_64` for Intel.
2. Open the disk image and drag `YCapture.app` into Applications. Open it from Applications to find the YCapture icon in the menu bar.
3. On your first launch, go to **Settings → General → Permissions** and [allow screen recording](#screen-recording-access).
4. Press `⌥⇧⌘2` or choose **Capture** in the menu bar. Drag to select an area or click a highlighted window. When you finish annotating, click **Done** to copy the screenshot.

If macOS blocks the app, verify that the installer came from the project’s release page. Then use **Open Anyway** in **System Settings → Privacy & Security**. [Apple’s guide to opening apps](https://support.apple.com/en-us/102445)

## Features

### Capture Modes

| Mode | How to use it |
| --- | --- |
| Region | Drag to select an area. Use the guides to align the edges, and resize the selection while checking its dimensions and aspect ratio |
| Window | Hover over a window to highlight it, then click to capture and annotate it in place |
| Full screen | Press `F` while selecting to capture the display under the pointer |
| Scrolling | Select an area and press `S`. Scroll vertically or horizontally to see a live preview, then confirm to copy the stitched image |

Under **Settings → Capture → Window Capture**, you can include a transparent shadow and preview changes to its opacity, blur, and offset.

### Floating Thumbnail

The thumbnail appears in the bottom-right corner for **8 seconds** by default. Hover to pause the timer.

- **Click** to preview the full image or **drag** it into Finder, a conversation, or a document.
- **Right-click** to preview, copy, save, share, or close it. Closing the thumbnail keeps the screenshot in history.

In **Settings → History → Floating Thumbnail**, you can change its position and duration or turn it off. You can still use the thumbnail when history caching is off.

### Screenshot History

![Screenshot history at the top of the screen and settings for window or notch access](docs/assets/ycapture-history-en.png)

Choose **History** in the menu bar. Recent screenshots appear first. **Click an image to copy it** or drag it out of the window. Right-click or open the **…** menu to preview, copy, save, share, or delete an individual screenshot.

Choose how History opens in **Settings → History → History Access**.

- **Window** opens a dedicated window from the menu bar. You can also record a global History shortcut under **Settings → Shortcuts** and use it with the menu bar icon hidden.
- **Notch** opens a panel when you hover over or click the notch on a supported Mac. The panel itself can be captured. On displays without a notch, use the menu bar or the History shortcut to open the window.

#### Cache and Auto Cleanup

YCapture caches the latest **30 screenshots** on your Mac and removes screenshots after **7 days** by default. Once the limit is reached, the oldest screenshots are removed first. Save a separate PNG to keep a screenshot long term.

- In **Settings → History → Local Cache**, enter a cache limit directly or open **Auto Cleanup → Settings…** to set a retention period in hours or days. The dialog shows how many screenshots will be removed when you save.
- Turning off **Auto Cleanup** keeps the count limit in effect. Turning off **Cache Screenshots** stops adding new screenshots. Existing entries are still available and follow the current retention rules.
- Use **Clear…** in the History window to empty the cache. Separately saved files are kept.

### Tool Shortcuts

| Tool | Shortcut |
| --- | --- |
| Rectangle, ellipse | `R`, `O` |
| Line, arrow | `L`, `A` |
| Pen, highlighter | `P`, `H` |
| Text, numbered dots, callout | `T`, `N`, `C` |
| Mosaic, focus | `M`, `F` |
| Scrolling capture | `S` |
| AirDrop | `D` |

### Annotation

Draw rounded shapes and curved arrows, add text, callouts, and numbered markers, or draw attention to key details with highlights and focus masks. Hide areas with pixelation or Gaussian blur. Existing annotations can be moved, resized, and restyled. YCapture remembers the settings for each tool.

### Save, Share, and Pin

Copy screenshots to the clipboard, save them as PNG, send them via AirDrop, or pin them above other windows. Pinned screenshots can be moved, resized, and annotated again.

## Keyboard Shortcuts

| Shortcut | Action |
| --- | --- |
| `⌥⇧⌘2` | Start a capture. Change it under **Settings → Shortcuts** |
| Custom | Open History. Record it under **Settings → Shortcuts** |
| `F` | Capture the current display while selecting, or choose Focus while annotating |
| `S` | Start scrolling capture after selecting a region |
| `D` | Open AirDrop while annotating |
| `Return` / `Enter` | Copy the screenshot and close the editor when no annotation is selected or being edited |
| `V` | Exit the active drawing tool. You can also click the tool again |
| `⌘Z` / `⇧⌘Z` | Undo / redo |
| `Esc` | Cancel the selection or close the editor |

## Settings and Updates

Open **Settings…** from the menu bar or press `⌘,`. If the menu bar icon is hidden, open YCapture again from Applications to access Settings.

| Page | What you can change or view |
| --- | --- |
| General | Interface language, launch at login, menu bar icon, screen recording access, and automatic updates |
| Capture | Save location and prompts, file name template, duplicate numbering, and window shadows |
| History | [Floating thumbnail](#floating-thumbnail), [history access](#screenshot-history), and [cache rules](#cache-and-auto-cleanup) |
| Shortcuts | Record global capture and History shortcuts and look up annotation, scrolling capture, and AirDrop keys |
| About | App version and build number |

YCapture ships with English and Simplified Chinese. It follows your macOS preferred language order and uses English if none of those languages is available. Change the interface immediately under **Settings → General → App → Language**. Your selection is saved across launches.

### Screen Recording Access

Region, window, and scrolling capture require screen recording access. In **Settings → General → Permissions**, click **Request Access** or **Open System Settings…**. In macOS Privacy & Security settings, enable screen recording for YCapture and reopen the app when prompted. [Apple’s screen recording guide](https://support.apple.com/en-us/guide/mac-help/mchl592e5686/mac)

### Automatic Updates

YCapture checks GitHub for updates once an hour by default. If an update is downloaded, YCapture offers to install it. To check manually, choose **Check for Updates…** in the menu bar. Choose **Install Now** to open the DMG, then drag the updated app into Applications.

Captures, annotations, and screenshot history are processed on your Mac. Update checks and downloads connect to GitHub. macOS handles AirDrop.

## Contribute a Language Pack

Add or improve a translation by submitting a dictionary in [Languages](Sources/YCapture/Languages). The build discovers dictionaries automatically, and new languages appear in the language picker. See the [translation guide](docs/translations.md#english) for the file format, placeholders, and local verification.

## Feedback

If the global shortcut stops responding, try **Capture** from the menu bar. If the menu works, try changing the shortcut in Settings. If YCapture reports missing screen recording access, follow the [permission steps](#screen-recording-access).

Include your macOS version, YCapture version and build number, and steps to reproduce the issue. [GitHub Issues](https://github.com/Bitzo/YCapture/issues)

## Build from Source

You need macOS 14 or later and the Xcode Command Line Tools with Swift 5.9 or later. Run these commands from the repository root.

```bash
./Scripts/build-app.sh                    # Increment the build number and build dist/YCapture.app
./Scripts/package-dmg.sh                  # Increment once, build and package
./Scripts/package-dmg.sh --no-bump-build  # Keep the current number. Also supported by build-app.sh
```

Local packages are named `YCapture-<version>-build<build>-<arch>.dmg`. Keep `dist/.ycapture-build-number` to preserve the build counter when clearing old packages. Set `YCAPTURE_ARCH` to `arm64` or `x86_64` to override the default architecture of your Mac. Use `SIGN_IDENTITY` and `SIGN_KEYCHAIN` for an identity already imported into a keychain.

<details>
<summary>Development and releases</summary>

- When editing capture tools, review the annotation toolbar, **Settings → Shortcuts**, and both READMEs. Keep annotation previews and exports on the same rendering path.
- For history changes, run [HistoryStoreTests.swift](Tests/HistoryStoreTests.swift) to check cache limits, expiration, and deletion.

  ```bash
  mkdir -p .build
  swiftc Sources/YCapture/HistoryStore.swift Tests/HistoryStoreTests.swift -o .build/test-history
  .build/test-history
  ```

- For scrolling changes, run [`./Scripts/test-scroll.sh`](Scripts/test-scroll.sh). After packaging, check that the DMG mounts, that the app signature is valid, and that the version and build in `Info.plist` are correct.
- Record user-facing changes under **Unreleased** in the [English changelog](CHANGELOG.md) and **未发布** in the [Chinese changelog](CHANGELOG.zh-CN.md). When releasing, add the version and date and update the version in [build-app.sh](Scripts/build-app.sh) and [AppPreferences.swift](Sources/YCapture/AppPreferences.swift).
- Push the matching `v<version>` tag to let [GitHub Actions](.github/workflows/package-macos.yml) generate build numbers, package both architectures, and create a draft release. Review the installers and release notes before publishing the draft.
- When replacing only the installers for the same release version, use `./Scripts/package-dmg.sh` and record the higher build number and source commit in the release notes. Existing users can install the replacement manually.
- The README icon comes from the [app icon script](Scripts/draw-app-icon.swift). Refresh the 256-pixel PNG when the app icon changes.

</details>

## License

YCapture’s source code is licensed under the [GNU General Public License, version 3 only](LICENSE) (`GPL-3.0-only`).

The rights holders reserve all trademark rights in the YCapture name, logo, app icon, and other brand assets. The license does not grant permission to use these marks to imply that a modified version is an official release or has the project’s endorsement.
