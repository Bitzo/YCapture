"""Run python3 website/site.py [public site URL] to regenerate both locales."""
from guides import guides
from site_content import sections, questions
import json
import sys
import shutil
from pathlib import Path

project = Path(__file__).resolve().parent
root = project / 'public'
(root / 'assets').mkdir(exist_ok=True)
for asset in ('annotation.jpg', 'scroll.jpg', 'history.png', 'history-en.png', 'icon.png', 'preview.png'):
    source = project.parent / 'docs' / 'assets' / ('ycapture-' + asset)
    shutil.copyfile(source, root / 'assets' / source.name)
base = (sys.argv[1] if len(sys.argv) > 1 else 'https://ycapture.alieliefun.com').rstrip('/') + '/'
repo = 'https://github.com/Bitzo/YCapture'
download = repo + '/releases/latest'

verification = '<meta name="google-site-verification" content="uD0cAnXugEoNj2QGLInQL1ekbN8IqZxwPJ9dbx5U43Y" />'
website = json.dumps({
    '@context': 'https://schema.org',
    '@type': 'WebSite',
    'name': 'YCapture',
    'url': base,
})
site_schema = f'<script type="application/ld+json">{website}</script>'
paths = []

def write_page(path, html):
    target = root / path
    target.mkdir(parents=True, exist_ok=True)
    (target / 'index.html').write_text(html, encoding='utf-8')
    paths.append(path)


def alternates(slug=''):
    default = 'en/' + slug if slug else ''
    return '\n'.join(
        f'<link rel="alternate" hreflang="{lang}" href="{base}{path}">'
        for lang, path in [('zh-CN', 'zh/' + slug), ('en', 'en/' + slug), ('x-default', default)]
    )


write_page('', f'''<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
{verification}
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>YCapture – Mac Screenshots · Mac 截图工具</title>
<meta name="description" content="YCapture for macOS · 选择简体中文或英文版本。Choose a language to explore YCapture for Mac.">
<link rel="canonical" href="{base}">
{alternates()}
<link rel="icon" type="image/png" sizes="256x256" href="assets/ycapture-icon.png">
<meta property="og:site_name" content="YCapture">
{site_schema}
<link rel="stylesheet" href="site.css">
<meta property="og:title" content="YCapture – Mac Screenshots · Mac 截图工具">
<meta property="og:url" content="{base}">
<meta property="og:image" content="{base}assets/ycapture-preview.png">
<meta name="twitter:card" content="summary_large_image">
<script>
const url = new URL(location.href)
const key = 'ycapture.language'
const explicit = url.searchParams.get('lang')
let saved
try {{ saved = localStorage.getItem(key) }} catch {{}}
if (['zh','en'].includes(explicit)) {{
  saved = explicit
  try {{ localStorage.setItem(key, saved) }} catch {{}}
  url.searchParams.delete('lang')
}}
const languages = navigator.languages?.length ? navigator.languages : [navigator.language]
const preferred = languages.map(tag => tag.toLowerCase().split('-')[0])
  .find(lang => lang === 'zh' || lang === 'en')
const locale = ['zh','en'].includes(saved) ? saved : preferred || 'en'
location.replace(locale + '/' + (location.protocol === 'file:' ? 'index.html' : '') + url.search + url.hash)
</script>
</head>
<body><main><section class="end">
<img width="80" height="80" src="assets/ycapture-icon.png" alt="">
<h1>YCapture</h1>
<a class="cta" href="zh/" lang="zh-CN">简体中文</a>
<a class="cta" href="en/">English</a>
</section></main></body>
</html>
''')

for en in (False, True):
    def t(zh, english):
        return english if en else zh

    lang = t('zh-CN', 'en')
    locale = t('zh/', 'en/')
    other = t('en/', 'zh/')
    url = base + locale
    prefix = '../'
    topics = guides(t)
    title = t('YCapture – 免费开源的 Mac 截图、标注与滚动长截图工具',
              'YCapture – Free, open-source Mac screenshot and annotation tool')
    desc = t('用 YCapture 在 Mac 上截取区域、窗口或全屏，直接在选区添加箭头、编号和高亮。支持滚动长截图、桌面钉图和截图历史，适用于 macOS 14 及以上版本。',
             'Capture a region, window or full screen on macOS 14+. Show a teammate where to click, stitch scrolling screenshots, pin references and reuse recent captures with YCapture.')
    features = t('功能', 'Features')
    guide = t('快速上手', 'Quick start')
    button = t('免费下载 Mac 版', 'Download for Mac')
    cta = f'<a class="cta" href="{download}"><svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 3v12m-5-5 5 5 5-5M4 15v5h16v-5"/></svg>{button}</a>'
    data = {'@context':'https://schema.org','@type':'SoftwareApplication','name':'YCapture',
            'url':url,'description':desc,'operatingSystem':'macOS 14+','applicationCategory':'UtilitiesApplication',
            'downloadUrl':download,'image':base+'assets/ycapture-preview.png',
            'offers':{'@type':'Offer','price':'0','priceCurrency':'USD'}}
    cards = [
        ('annotation.jpg', t('在截图上标出重点','Show a teammate where to click'),
         t('用箭头和序号说明步骤，用荧光笔突出时间，用马赛克或模糊遮挡个人信息。每种工具都会记住上次的样式。','Number the steps, point to buttons with arrows, and highlight key details. Pixelate or blur personal information. Each tool remembers its style.'),
         t('航班页面上的编号箭头和时间高亮','A numbered arrow and highlighted departure time')),
        ('scroll.jpg',t('把长页面截成一张图','Capture the whole page'),
         t('保存整篇攻略时，把固定的导航栏留在选区外。按 S 滚动，观察拼接预览，看到最后一条行程就确认复制。','Leave fixed navigation outside the selection. Press S, scroll through the itinerary and confirm when the last stop appears in the stitched preview.'),
         t('网页选区和右侧长截图预览','A webpage selection beside its scrolling preview')),
        (t('history.png','history-en.png'),t('随时取回之前的截图','Reuse recent screenshots'),
         t('从菜单栏或屏幕刘海打开最近的截图。单击复制，或直接拖进聊天窗口和文档。','Open recent captures from the menu bar or the notch on supported Macs. Click to copy or drag a screenshot into a chat or document.'),
         t('历史记录与显示方式设置','Screenshot history and display settings'))]
    items = ''.join(f'<article><div><h3>{h}</h3><p>{p}</p></div><img loading="lazy" width="{1500 if i==2 else 1100}" height="{840 if i==2 else 850}" src="{prefix}assets/ycapture-{src}" alt="{alt}"></article>\n' for i,(src,h,p,alt) in enumerate(cards))
    reset_label = t('复位','Reset')
    reset = f'<button hidden class="reset" type="button" aria-label="{reset_label}" title="{reset_label}"><svg width="19" height="19" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M3 4v6h6M3.5 10a8.5 8.5 0 1 1 1 7"/></svg></button>'
    intro, tools = sections(t, prefix, repo, reset)
    html = f'''<!doctype html>
<html lang="{lang}">
<head>
<meta charset="utf-8">
{verification}
<script defer src="../language.js"></script>
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{title}</title>
<meta name="description" content="{desc}">
<link rel="canonical" href="{url}">
{alternates()}
<link rel="icon" type="image/png" sizes="256x256" href="{prefix}assets/ycapture-icon.png">
<meta property="og:site_name" content="YCapture">
{site_schema}
<link rel="stylesheet" href="{prefix}site.css">
<meta property="og:type" content="website">
<meta property="og:title" content="{title}">
<meta property="og:description" content="{desc}">
<meta property="og:url" content="{url}">
<meta property="og:image" content="{base}assets/ycapture-preview.png">
<meta name="twitter:card" content="summary_large_image">
<script type="application/ld+json">{json.dumps(data,ensure_ascii=False)}</script>
</head>
<body>
<header>
<a class="brand" href="./"><img src="{prefix}assets/ycapture-icon.png" width="40" height="40" alt="">YCapture</a>
<nav><a href="#capture">{features}</a><a href="#start">{guide}</a><a href="#faq">{t('常见问题','FAQ')}</a><a href="{repo}">GitHub ↗</a>
<a class="lang" lang="{t('en','zh-CN')}" href="../{other}">{t('English','简体中文')}</a></nav>
</header>
<main>
<section class="hero">
<h1>{t('截下画面，','Capture it. ')}<span>{t('标出重点','Mark it up.')}</span></h1>
<p>{t('免费开源的 Mac 截图工具。原位标注、滚动长截图、桌面钉图，离线也能用。','A free, open-source screenshot app for Mac. Annotate, capture scrolling pages, and pin screenshots, even offline.')}</p>
{cta}
<small>macOS 14+　·　Apple silicon &amp; Intel</small>
<div class="scene">
<img class="photo" src="{prefix}assets/alps.webp" width="2172" height="724" fetchpriority="high" alt="{t('YCapture 选区框住山间的热气球，下方是标注工具栏','YCapture selection around a balloon over the Alps with the annotation toolbar below')}">
<div class="frame" tabindex="0" role="group" aria-label="{t('截图选区演示','Capture selection demo')}"><b>576 × 576</b>
{''.join(f'<i data-edge="{edge}"></i>' for edge in ('nw','n','ne','e','se','s','sw','w'))}</div>
<div class="bar" aria-hidden="true"></div>
</div>
<div class="scene-controls"><small class="hint">{t('试着拖动选区，或拖动边角调整大小。','Try moving the selection or dragging a corner to resize it.')}</small>{reset}</div>
</section>
{intro}
<section id="features">
<h2>{t('标注、拼接与回看','Annotate, stitch, and reuse screenshots')}</h2>
<div class="cards">{items}</div>
<div class="guides">
{''.join(f'<a href="{slug}/">{topic[0]} →</a>' for slug,topic in topics.items())}
</div>
</section>
{tools}
<section id="start">
<h2>{guide}</h2>
<ol>
<li>{t(f'在 <a href="{download}">GitHub Releases</a> 的 Assets 中下载 DMG。Apple 芯片选 arm64，Intel 选 x86_64。',f'Choose a DMG under Assets on <a href="{download}">GitHub Releases</a>. Use arm64 for Apple silicon or x86_64 for Intel.')}</li>
<li>{t('打开 DMG，将 YCapture 拖入「应用程序」并启动。在「设置 → 通用 → 权限」中授权屏幕录制。','Open the DMG, drag YCapture to Applications and launch it. Allow screen recording in Settings → General → Permissions.')}</li>
<li>{t('按 <kbd>⌥ ⇧ ⌘ 2</kbd> 框选区域或点选窗口。点击「完成」复制截图，未选中或编辑标注时也可按回车。','Press <kbd>⌥ ⇧ ⌘ 2</kbd> and select a region or window. Click Done to copy, or press Return when no annotation is selected or being edited.')}</li>
</ol>
{cta}
</section>
{questions(t,repo)}
<section class="end"><img width="74" height="74" src="{prefix}assets/ycapture-icon.png" alt="">
<h2>{t('试试你的第一张截图','Take your first screenshot')}</h2>
{cta}</section>
</main>
<dialog aria-label="{t('功能截图','Feature preview')}"><button type="button" aria-label="{t('关闭','Close')}">×</button><img alt=""></dialog>
<script defer src="{prefix}site.js"></script>
<footer>YCapture · GPL-3.0 <a href="{repo}/blob/main/{t('CHANGELOG.zh-CN.md','CHANGELOG.md')}">{t('更新日志','Changelog')}</a><a href="{repo}/releases">{t('历史版本','Releases')}</a><a href="{repo}/issues">{t('问题反馈','Feedback')} ↗</a></footer>
</body>
</html>
'''
    write_page(locale, html)
    for slug, (name, summary, steps, tip) in topics.items():
        path = slug + '/'
        page = url + path
        heading = name + ' – YCapture'
        links = ''.join(f'<a href="../{key}/">{topic[0]} →</a>'
                        for key, topic in topics.items() if key != slug)
        if slug == 'pin-screenshot':
            visual = '<div class="canvas"><div class="pinned"><img src="../../assets/ycapture-annotation.jpg" alt="' + name + '"></div></div>'
        else:
            card = cards[0 if slug == 'annotate-screenshot' else 1]
            visual = f'<img width="1100" height="850" src="../../assets/ycapture-{card[0]}" alt="{card[3]}">'
        write_page(locale + path, f'''<!doctype html>
<html lang="{lang}">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{heading}</title>
<meta name="description" content="{summary}">
<link rel="canonical" href="{page}">
{alternates(path)}
<link rel="icon" type="image/png" sizes="256x256" href="../../assets/ycapture-icon.png">
<meta property="og:site_name" content="YCapture">
<link rel="stylesheet" href="../../site.css">
<script defer src="../../language.js"></script>
<meta property="og:type" content="article">
<meta property="og:title" content="{heading}">
<meta property="og:description" content="{summary}">
<meta property="og:url" content="{page}">
<meta property="og:image" content="{base}assets/ycapture-preview.png">
<meta name="twitter:card" content="summary_large_image">
</head>
<body>
<header>
<a class="brand" href="../"><img src="../../assets/ycapture-icon.png" width="40" height="40" alt="">YCapture</a>
<nav><a href="../#features">{features}</a><a href="../#start">{guide}</a><a href="{repo}">GitHub ↗</a>
<a class="lang" lang="{t('en','zh-CN')}" href="../../{other}{path}">{t('English','简体中文')}</a></nav>
</header>
<main class="tutorial">
<section><h1>{name}</h1><p>{summary}</p>
<div class="walkthrough">{visual}
<div><ol>{''.join(f'<li>{step}</li>' for step in steps)}</ol><p>{tip}</p></div></div>
{cta}
<small>macOS 14+ · Apple silicon &amp; Intel</small>
<h2>{t('更多使用指南','More guides')}</h2>
<div class="guides">{links}</div>
</section></main>
<footer>YCapture · GPL-3.0 <a href="../">← {t('返回首页','Home')}</a></footer>
</body></html>
''')

entries = '\n'.join(f'  <url><loc>{base}{path}</loc></url>' for path in paths)
(root / 'sitemap.xml').write_text(f'''<?xml version="1.0" encoding="UTF-8"?>
<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">
{entries}
</urlset>
''')

(root / 'robots.txt').write_text(f'User-agent: *\nAllow: /\nSitemap: {base}sitemap.xml\n')
