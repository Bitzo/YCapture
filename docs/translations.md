# Contribute a YCapture Language Pack · 贡献 YCapture 语言包

[English](#english) · [简体中文](#中文)

## English

1. Find the [language dictionaries](../Sources/YCapture/Languages). To add a language, copy [`en.json`](../Sources/YCapture/Languages/en.json) to a UTF-8 JSON file named after its BCP 47 language tag, such as `fr.json` or `pt-BR.json`. To improve an existing translation, edit its dictionary directly.
2. Set `name` to the language’s own name as it should appear in Settings, such as `Français`. Translate the values in `strings` and preserve the keys. Keep placeholders such as `{0}` and `{1}` intact. You can reorder them to suit the translation.
3. Translate `screenCaptureUsageDescription` if you want macOS to show a localized screen recording purpose. The English text is used when this field is omitted. Missing or empty entries in `strings` also use English. If you’re starting with a copy of `en.json`, remove any entries you leave for a later translation.
4. Run `./Scripts/build-app.sh` from the repository root. Open `dist/YCapture.app` and select the language under **Settings → General → App → Language**. Check the menus, settings, capture hints, and any text with placeholders. The build collects dictionaries and populates the language picker automatically.
5. Open a pull request with the dictionary and mention the screens you checked. A partial translation can be submitted.

## 中文

1. 打开[语言字典目录](../Sources/YCapture/Languages)。新增语言时，复制 [`en.json`](../Sources/YCapture/Languages/en.json)，把文件保存为 UTF-8 JSON，并用 BCP 47 语言标签命名，例如 `fr.json` 或 `pt-BR.json`。改进现有翻译时，直接编辑对应字典。
2. 将 `name` 写成该语言自己的名称，例如 `Français`，设置页会直接显示它。翻译 `strings` 里的值，保留键名。保留 `{0}`、`{1}` 等占位符，可按译文语序调整位置。
3. 可翻译 `screenCaptureUsageDescription`，供 macOS 显示屏幕录制用途。省略该字段时使用英文。`strings` 中缺少的条目或空字符串也使用英文。如果从 `en.json` 复制字典，计划留待后续翻译的条目可直接删掉。
4. 在仓库根目录运行 `./Scripts/build-app.sh`。打开 `dist/YCapture.app`，在「设置 → 通用 → 应用 → 语言」选择新语言。检查菜单、设置、截图提示以及带占位符的文案。构建会自动收录字典，语言列表会随之更新。
5. 提交包含语言字典的 Pull Request，并说明检查过哪些界面。可以先提交部分翻译。

## Example · 示例

```json
{
  "name": "Français",
  "screenCaptureUsageDescription": "YCapture doit lire la zone sélectionnée pour prendre des captures d’écran.",
  "strings": {
    "app.quit": "Quitter {0}",
    "capture.title": "Capturer",
    "settings.language": "Langue"
  }
}
```

## Run localization tests · 运行语言测试

Run these tests when changing dictionary loading or language matching. 修改字典读取或语言匹配逻辑时，可运行以下测试。

```bash
mkdir -p .build
swiftc Sources/YCapture/Localization.swift Tests/LocalizationTests.swift -o .build/test-localization
.build/test-localization
```
