"""Bilingual sections shared by the static YCapture pages."""

def sections(t, prefix, repo, reset):
    def pairs(content):
        for line in content.strip().splitlines():
            zh, en = line.split('|')
            yield t(zh, en)

    def blocks(content):
        result = []
        for entry in pairs(content):
            heading, body = entry.split('~')
            result.append(f'<div><h3>{heading}</h3><p>{body}</p></div>')
        return '\n'.join(result)

    scenes = {
        'region': '<i class="landscape"><b class="crop"></b></i>',
        'window': '<i class="pane back"></i><i class="pane front"></i>',
        'display': '<i class="monitor secondary"></i><i class="monitor primary"></i>',
        'scroll': '<i class="paper"><b></b></i><i class="strip"><b></b></i>',
    }
    captions = pairs("""
区域截图~拖动框选，借助辅助线对齐边缘，实时查看尺寸和宽高比。|Region~Drag to select an area. Align the edges with guides and check dimensions as you go.
窗口截图~悬停高亮窗口，单击截取。可自定义窗口阴影。|Window~Hover to highlight a window, then click to capture it with an optional shadow.
整屏截图~将指针移到目标屏幕，框选前按 F，只截这一屏。|Full screen~Move the pointer to the display you want and press F before selecting an area.
滚动截图~框选后按 S，纵向或横向滚动，实时预览拼接结果。|Scrolling~Select an area and press S. Scroll down or sideways to preview the stitched image.
""")
    modes = ''
    for (kind, scene), caption in zip(scenes.items(), captions):
        heading, body = caption.split('~')
        label = t(f'重播{heading}演示', f'Replay {heading.lower()} capture demo')
        modes += f'''<div class="mode">
<div class="mini {kind}" aria-hidden="true">{scene}</div>
<h3>{heading}</h3><p>{body}</p>
<button hidden type="button" aria-label="{label}" title="{label}">↻</button>
</div>'''
    intro = f'''
<section id="capture">
<h2>{t('一个快捷键，四种截法','One shortcut, four ways to capture')}</h2>
<p>{t('按','Press')} <kbd>⌥ ⇧ ⌘ 2</kbd> {t('开始，或从菜单栏选择「截图」。','to start, or choose Capture in the menu bar.')}</p>
<div class="modes">{modes}</div>
</section>'''

    output = blocks("""
拖动缩略图~单击缩略图预览原图，或直接拖进访达、聊天窗口和文档。|Drag and drop~Click the thumbnail for a full-size preview or drag it into Finder, a chat, or a document.
隔空投送~标注时按 D 打开隔空投送，把截图发到附近的 Mac、iPhone 或 iPad。|Share via AirDrop~Press D while annotating to send a screenshot to a nearby Mac, iPhone, or iPad.
保存为 PNG~自定义保存目录和文件名模板，用日期、时间和序号整理截图。|Save as PNG~Choose a folder and customize filenames with dates, times, and numbers to keep screenshots organized.
""")
    opacity = t('钉图不透明度','Pin opacity')
    pin = f'''
<section id="pin">
<div class="demo">
<div><h2>{t('把参考图叠在工作区上','Keep a reference in sight')}</h2>
<p>{t('核对设计稿时，把截图钉在桌面，拖到网页上方并缩放对齐。在钉图上纵向滚动，每次调节 5% 不透明度。右键还能再次标注或关闭。','Pin a screenshot above your browser, then move and resize it to compare layouts. Scroll vertically over the pin to change opacity in 5% steps. Right-click to annotate again or close it.')}</p>
<label for="opacity">{t('钉图不透明度','Pin opacity')} <output for="opacity">80%</output></label>
<input aria-label="{opacity}" type="range" min="20" max="100" step="5" value="80" id="opacity">
</div>
<div class="canvas"><div class="pinned" tabindex="0" role="group" aria-label="{t('拖动钉图或按方向键移动','Drag the pin or use the arrow keys')}"><img width="1100" height="850" src="{prefix}assets/ycapture-annotation.jpg" loading="lazy" alt="{t('钉图透明度演示','Pin opacity example')}"></div>{reset}</div>
</div>
<div class="delivery">{output}</div>
</section>'''

    return intro, pin


def questions(t, repo):
    items = []
    def add(zh, en):
        q, a = t(zh, en).split('~')
        items.append(f'<details><summary>{q}</summary><p>{a}</p></details>')

    add('截图会上传吗？离线能用吗？~截图、标注、钉图和历史缓存都在 Mac 本地处理，离线也能使用。检查更新和下载安装包会连接 GitHub，隔空投送由 macOS 处理。',
        'Can I work offline? Where do screenshots go?~Capture, annotation, pinning and history work locally on your Mac. Update checks and downloads connect to GitHub. macOS handles AirDrop.')
    add('如何从刘海打开最近的截图？~在「设置 → 历史记录 → 历史入口」选择刘海，设置悬停或单击展开。展开的面板本身也能截图。无刘海时用菜单栏或在「快捷键」录制历史记录快捷键，默认未绑定。历史按时间倒序排列，单击图片复制，拖出使用，点「…」可预览、分享或删除单张。',
        'How do I open History from the notch?~Choose Notch in Settings → History → History Access, then pick hover or click. You can capture the open panel itself. On other displays use the menu bar or record a History shortcut in Shortcuts. It starts unassigned. Newest images come first. Click to copy, drag to reuse or open … to preview, share or delete one.')
    add('历史记录能保存多久？~默认最多 30 张，满 7 天自动清理，超量先删最早的。在「历史记录 → 本地缓存」输入数量，或按小时、天调整清理周期，保存前可预览清理张数。关掉自动清理仍有数量限制。「清空…」删除所有缓存，不影响另存的 PNG。',
        'How long are screenshots kept?~History holds up to 30 captures by default and removes entries after seven days, oldest first when full. In History → Local Cache, set a count and an age in hours or days. Preview the removal count before saving. The count limit still applies with automatic cleanup off. Clearing the cache leaves saved PNGs alone.')
    add('能只保留浮动缩略图吗？~可以。在「历史记录」关闭「缓存截图」，新截图不再写入历史，已有缓存仍按原规则清理。浮动缩略图可以独立开关，也能更换角落和停留时间。',
        'Can I keep thumbnails without saving history?~Yes. Turn off screenshot caching under History. Existing entries still follow their cleanup rules. Independently change the thumbnail corner and duration or turn thumbnails off.')
    add('快捷键没反应，或提示没有权限？~先从菜单栏选择「截图」。如果能截图，在「设置 → 快捷键」重新录制组合键。如果未授权，在「通用 → 权限」点「请求授权」，到系统设置的「隐私与安全性」开启 YCapture 录屏权限，按提示重启应用。<a href="https://support.apple.com/zh-cn/guide/mac-help/mchl592e5686/mac">Apple 权限指南 ↗</a>',
        'What if capture fails or the shortcut does nothing?~Try Capture from the menu bar. If it works, record another shortcut in Settings → Shortcuts. If access is missing, request it in General → Permissions. Enable screen recording for YCapture in Privacy & Security and reopen as prompted. <a href="https://support.apple.com/guide/mac-help/mchl592e5686/mac">Apple permissions guide ↗</a>')
    add('隐藏菜单栏图标后，怎么找回设置？~从访达的「应用程序」再次打开 YCapture。在「通用」恢复图标、设置登录时启动或切换语言。默认按系统首选语言匹配简体中文和英语，未匹配时显示英语。手动选择即时生效并保留。',
        'How do I get back to Settings if the icon is hidden?~Reopen YCapture from Applications in Finder. General lets you restore the icon, launch at login and change languages. The app matches Simplified Chinese or English to your system preferences and falls back to English. Manual changes apply immediately and persist.')
    add('如何更新？~默认开启自动下载。应用运行时每小时检查一次 GitHub，也可从菜单栏选择「检查更新…」。下载后点「立即安装」，将 DMG 中的新版拖入「应用程序」替换旧版。',
        'How do updates work?~Automatic downloads are on by default. The app checks GitHub hourly while running. You can also choose Check for Updates from the menu bar. After download, click Install Now and drag the new app from the DMG into Applications to replace the old copy.')
    add(f'打不开安装包，或想反馈问题？~确认安装包来自项目发布页，并参考 <a href="https://support.apple.com/zh-cn/102445">Apple 打开应用指南</a>。反馈时请附上 macOS 版本、「设置 → 关于」中的版本和构建号、复现步骤，提交到 <a href="{repo}/issues">GitHub Issues ↗</a>。',
        f'What if the app won’t open? How do I report a bug?~Verify the download came from the project release page and consult <a href="https://support.apple.com/en-us/102445">Apple’s guide</a>. Include your macOS version, version and build from Settings → About, and reproduction steps in <a href="{repo}/issues">GitHub Issues ↗</a>.')
    add('可以免费使用吗？~可以。YCapture 免费开源，无需订阅。', 'Is YCapture free?~Yes. YCapture is free and open source, with no subscription required.')
    return f'<section id="faq"><h2>{t("常见问题","Frequently asked questions")}</h2>' + '\n'.join(items) + '</section>'
