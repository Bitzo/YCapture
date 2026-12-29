# Changelog

[简体中文](CHANGELOG.zh-CN.md)

## [Unreleased]

## [1.0] - 2026-12-29

### Added

- Open the official website from Settings → About.

### Improved

- Hover over a small pinned screenshot to see its controls outside the image. The toolbar moves to fit the available screen space.
- Cursor shapes now indicate when you can click a control, move an annotation, or resize it in a particular direction.

### Fixed

- After switching drawing tools, you can draw inside outlined rectangles and ellipses without selecting the surrounding shape.

## [0.9] - 2026-12-25

### Added

- Press Return to copy the screenshot and close the editor when no annotation is selected or being edited, even with a drawing tool active.

### Fixed

- Dates and times in Screenshot History now follow the app’s language.
- When editing text, clicking a blank area ends editing. Click again to start a new text annotation.

### Build

- Local app and DMG builds now increment the build number by default. Pass `--no-bump-build` to keep the current number.

## [0.8] - 2026-12-21

### Fixed

- Capturing certain dialogs no longer produces a small image of the parent window surrounded by blank space in previews and exports.

## [0.7] - 2026-12-18

### Added

- Switch instantly between Simplified Chinese and English in Settings. YCapture follows your system language by default and falls back to English. Builds automatically include new language dictionaries.
- Window captures now support optional shadows. Adjust opacity, blur radius, and vertical offset with sliders or numeric input and preview changes live.

### Improved

- Settings now has separate Capture and Shortcuts tabs. Window shadows and save options are grouped together, and history access is separate from local caching.

## [0.6] - 2026-12-14

### Added

- A floating thumbnail appears after capture. Click to preview, drag it into another app, or right-click to copy, save, or share. Choose where it appears and how long it stays visible.
- Open local screenshot history from the menu bar, a custom global shortcut, or the display notch to copy, preview, drag, and manage previous captures.
- Hover over or click the notch to expand the history panel. Capture the panel itself by selecting the area or clicking it.
- History keeps up to 30 screenshots for seven days by default. Adjust the limit and retention period in hours or days, or turn off caching and floating thumbnails independently.

## [0.5] - 2026-12-10

- Swipe up or down with two fingers to increase or decrease annotation settings. Gaussian blur now ranges from 4 to 30.
- Removed tick marks from the translucent horizontal and vertical capture guides.
- General settings now let you hide the menu bar icon, skip the save location prompt, and check or request Screen Recording access.
- Press `S` while annotating to start scrolling capture or `D` to open AirDrop.
- Fixed an issue that caused the YCapture Settings window to disappear when starting a capture.
- Reorganized tool descriptions and separated the filename preview, template, and date and time fields in Settings.
- Updated group colors in light and dark modes. Enabled switches appear blue and granted permissions appear green.
- Fixed a permission request that could appear unresponsive. If access is denied, the request button now opens System Settings.

## [0.4] - 2026-12-08

### Added

- Hover to highlight a window, then click to capture and annotate it in place.
- Translucent horizontal and vertical guides with tick marks help align capture edges.
- Rectangles and ellipses now offer default, solid, and bordered styles with separate controls for fill color, border color, and thickness.
- Added Intel Mac support. Releases now include separate `.dmg` installers for Apple silicon (`arm64`) and Intel (`x86_64`).

### Fixed

- You can start drawing a rectangle or ellipse inside an existing shape of the same type.
- The annotation overlay hides while the save dialog is open and returns if you cancel.

## [0.3] - 2026-12-07

### Build 12

- Pinned screenshots gained a deeper shadow and a translucent 1 px light border.
- The color palette opens next to the selected color button and moves above it when space is limited.
- Clicking a blank area ends editing or deselects the annotation while keeping the current tool active. Removed the placement hint from the callout toolbar.
- Text and callout editors now use the same layout width as the rendered image, preventing early line breaks at different zoom levels or with mixed Chinese and English text.
- Local test packages kept the current build number by default, while GitHub releases incremented it.

### Added

- Capture vertically or horizontally scrolling content with a live preview beside the selection. Confirm to copy the stitched PNG to the clipboard.
- Adjust rectangle corner radii. The Straight Line tool is now called Line. Drag the middle control point to curve lines and arrows.
- The Counter style numbers callout markers in order within each screenshot and renumbers them after deletion.

### Improved

- Drag callout text and markers independently. A hand cursor appears over markers.
- The main toolbar now has a single divider between scrolling capture and Undo. The Tools tab lists scrolling capture and AirDrop. Both About views show the version and build number.
- Local DMG filenames include the build number. GitHub Actions distinguishes builds by workflow run number and attempt.

### Fixed

- Clicking outside a callout text field commits the text without placing another marker.
- Scrolling captures exclude the selection frame, toolbar, and preview window from the stitched image.

## [0.2] - 2026-12-07

### Added

- See the selection dimensions and aspect ratio in the upper-left corner as you select or resize an area.
- Share the current screenshot via AirDrop using the toolbar button between Save and Pin.
- General settings now include automatic update downloads, enabled by default with hourly checks.
- Check for updates manually from the menu bar.
- The update window shows full release notes and download progress and lets you open the downloaded `.dmg` with one click.

### Improved

- Local and GitHub Actions builds can use the same signing certificate.
- Settings and update windows open centered on the current display.
- Removed duplicate builds on pushes to `main`. Packaging runs on release tags or manual workflow triggers.

### Fixed

- Separate palettes and a custom color picker prevent text backgrounds and marker colors from resetting to white when switching colors in callouts and other tools.

## [0.1] - 2026-12-07

### Added

- Capture a region with `⌥⇧⌘2` or select the full screen with `F`. Move the selection or adjust its edges.
- Annotate with 11 tools including rectangles, ellipses, straight lines, arrows, pens, highlighters, text, numbered markers, callouts, mosaic, and focus.
- Copy to the clipboard, save as PNG, or pin screenshots above other windows. Pinned screenshots support zoom, opacity adjustments, and further annotation.
- Customize shortcuts, save folders, and filename templates in Settings, with General, Tools, and About tabs.
- Open Support and Feedback or GitHub Releases from the menu bar and About view.
