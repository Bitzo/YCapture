def guides(t):
    return {
        'scrolling-screenshot': (
            t('Mac 滚动长截图', 'Scrolling screenshots on Mac'),
            t('用 YCapture 截取长网页或宽表格。框选滚动区域，边滚动边检查拼接预览，最后一次复制整张图。',
              'Capture a long webpage or a wide spreadsheet in YCapture. Select the scrolling area, check the live preview and copy one stitched screenshot.'),
            [
                t('按 ⌥⇧⌘2，拖动框选正文。把固定导航栏、侧栏和悬浮按钮留在框外，避免它们重复出现在长图里。',
                  'Press ⌥⇧⌘2 and select the content. Keep fixed navigation, sidebars and floating buttons outside the selection to avoid repeating them.'),
                t('按 S 开始。截网页时向下滚动，截宽表格时横向滚动。每次保留一部分上一屏内容，让相邻画面有重叠。',
                  'Press S. Scroll down a page or across a spreadsheet. Leave some of the previous view visible so consecutive frames overlap.'),
                t('查看拼接预览，检查段落分界或表格列是否连续。等最后一段内容完整出现后，确认复制，粘贴到文档里。',
                  'Check paragraph breaks or column boundaries in the preview. Once the last section is visible, confirm to copy and paste the result into your document.')],
            t('图片还在加载？先把网页滚到底，等图片位置稳定后再回到起点截图。','If images are still loading, scroll to the bottom once and let the layout settle before returning to the start.')),
        'annotate-screenshot': (
            t('Mac 截图标注', 'Annotate screenshots on Mac'),
            t('在截图选区里用箭头、自动编号和高亮说明操作步骤。以一张航班页面为例，标出订票入口和出发时间。',
              'Show a teammate where to click with arrows, automatic numbering and highlights. Mark a booking button and departure time right in the capture area.'),
            [
                t('按 ⌥⇧⌘2 框选航班信息，保留按钮和时间。按 A 画箭头指向订票按钮，按 N 给操作步骤编号。',
                  'Press ⌥⇧⌘2 and select the flight details. Press A to point an arrow at the booking button and N to number the steps.'),
                t('按 H 划出出发时间。想多写一句提醒时按 C 添加带引线的备注，用 Shift + 回车换行。',
                  'Press H to highlight the departure time. Use C for a callout with a leader line and Shift + Return for a line break.'),
                t('拖动标注调整位置，按住 Option 可在已有标注上叠画。点「完成」复制，或在未选中、未编辑标注时按回车。',
                  'Drag annotations to reposition them. Hold Option to draw over an existing mark. Click Done to copy, or press Return when no annotation is selected or being edited.')],
            t('需要突出一个区域时，在标注阶段按 F 使用聚焦。框选前按 F 则会截取整屏。','Press F while annotating to spotlight a region. Before selection, F captures the whole display.')),
        'pin-screenshot': (
            t('Mac 桌面钉图', 'Pin screenshots on Mac'),
            t('把设计稿截图置顶，叠在浏览器上对照间距。移动和缩放钉图，调整不透明度，直接在参考图上补充标注。',
              'Keep a design reference above your browser. Move and resize the pinned screenshot, adjust opacity to compare spacing and annotate the reference again.'),
            [
                t('按 ⌥⇧⌘2 框选设计稿，保留标题和按钮等对齐参照。点击工具栏的图钉，将截图置顶。',
                  'Press ⌥⇧⌘2 and select a design, including an alignment point such as a heading or button. Click the pin in the toolbar to keep it on top.'),
                t('切到浏览器，拖动钉图，让左上角与页面对齐。拖动边缘或用触控板双指缩放，让两张图等宽。',
                  'Switch to your browser. Align the top-left corners. Drag an edge or pinch on the trackpad to match the widths.'),
                t('在钉图上纵向滚动，将不透明度调到约 50%。观察文字基线和按钮边缘，右键再次标注偏差或关闭钉图。',
                  'Scroll vertically over the pin to reach about 50% opacity. Compare text baselines and button edges. Right-click to annotate differences or close the pin.')],
            t('不透明度可在 20% 到 100% 之间调节，每档 5%。对照配色时调回 100%，避免背景影响颜色。','Opacity ranges from 20% to 100% in 5% steps. Return to 100% when comparing colors so the background does not tint the reference.'))
    }
