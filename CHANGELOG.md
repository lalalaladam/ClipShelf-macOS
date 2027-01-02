# Changelog

## 1.0.14 · Build 54

- 快速列表仅显示星标和名称，关键词仍可搜索并在管理窗口查看。
- Show only the star and name in quick snippet rows. Keywords remain searchable and visible in the manager.

## 1.0.13 · Build 53

- 每条 Snippet 支持多个关键词及别名。管理窗口可为任意搜索词拖动排序，JSON 备份包含排序记录。
- Add multiple keywords and aliases per snippet. Drag results to save an order for each search query. JSON backups include saved orders.

## 1.0.12 · Build 52

- 从 All Snippets 底部齿轮打开独立管理窗口，支持分类管理、排序、批量移动与删除，以及 JSON 备份和恢复。
- Manage categories, sort snippets, move or delete multiple rows and restore JSON backups from the new management window.

## 1.0.11 · Build 51

- 新增 All Snippets，支持手动添加、编辑、分类和删除常用文本。搜索优先显示匹配项，并隐藏同文的普通历史结果。
- Add, edit, categorize and delete saved text in All Snippets. Matching snippets precede history results and hide duplicate plain text.

## 1.0.10 · Build 50

- 历史列表用蓝色图片图标标记图片和纯图片组合，保留来源应用图标和原有行高。
- A blue photo icon marks images and image-only groups in the history list. Source app icons and row height stay the same.

## 1.0.9 · Build 49

- 「展开全部」按钮不再显示历史记录总数。
- The 展开全部 button no longer shows the total number of clips.

## 1.0.8 · Build 48

- 预览区右下角的来源和时间固定在最下行，图片数量和 PNG 大小显示在上方。
- The source and time now sit on the bottom line, with image count and PNG size above.

## 1.0.7 · Build 47

- 在面板中按 ⌥⌘⌫ 直接删除选中的一条或多条记录。按键连发不会触发删除。原文件、组合引用的内容和按原周期清理的图片缓存会保留。
- Press ⌥⌘⌫ to delete one or more selected entries. Key repeats are ignored. Original files, shared group members and cached images under normal retention are preserved.

## 1.0.6 · Build 46

- 文字和图文预览的箭头与滑块位于正文右侧的独立区域。点击箭头可上下翻屏，滑块在滚动时显示，停止后淡出。内容全部可见时，两者都隐藏。
- Arrows and the scroll indicator sit beside the preview, clear of text and images. Click an arrow to move one page. The indicator fades after scrolling stops. Both controls disappear when everything fits.

## 1.0.5 · Build 45

- 文字和图文预览中，悬浮箭头指向还有内容的方向。点击箭头即可上下翻屏。内容显示完整时，箭头自动隐藏。
- Floating arrows in text and mixed previews show where more content is available. Click an arrow to scroll one page. Both arrows disappear when everything fits.

## 1.0.4 · Build 44

- 文字和图文预览会在还有内容的方向显示渐隐提示。滑到中间时上下两端都渐隐，内容已全部显示时边缘清晰。右侧滚动指示条仍会在停止滚动后自动隐藏。
- Text and mixed previews fade at the edges where more content is available. Both edges fade in the middle, and neither fades when everything fits. The scroll indicator still disappears after scrolling stops.

## 1.0.3 · Build 43

- 文字和图文预览只在滚动时显示右侧指示条，停止后自动淡出。短文本不显示指示条，预览宽度保持不变。
- Text and mixed previews show a scroll indicator as you scroll. It fades out when you stop and stays hidden when the content fits. The preview width stays fixed.

## 1.0.2 · Build 42

- 面板默认显示最近 15 条。在第 15 条继续按 ↓ 或按住 ↓，列表会自动展开并选中第 16 条。按 ↑ 返回时列表保持展开。也可以点击「展开全部」或「收起」。选中内容不变时，预览会保留在原处。
- The panel opens with 15 recent clips. Press ↓ on clip 15 or hold ↓ to expand the list and move to clip 16. Moving back up keeps the list open. You can also click 展开全部 or 收起. The preview stays in place when the selection is unchanged.

## 1.0.1 · Build 41

- 每次打开面板，先显示最近 15 条记录。点击底部的「展开全部」即可连续滚动浏览历史，再点「收起」回到最近 15 条。直接输入关键词就能搜索全部历史。
- 保留来源应用图标和右侧来源信息，移除鼠标悬停时的软件名称提示。

- The panel opens with your 15 most recent clips. Click 展开全部 to scroll through the full history, then 收起 to return to the latest 15. Search always covers the full history.
- Source icons and preview details remain visible without hover tooltips.

## 1.0.0 · Build 40

- Removed the history context menu to prevent a crash when drawing its highlighted row.
- Clean up abandoned Quick Look preview directories at startup.
- Keep existing ClipShelf history and the ⌥⌘C shortcut.
- Search clipboard history from a full-width search field above a compact list with source icons.
- Preview text, images and documents. Relink missing files or copy verified paths with ⌥⌘P.
- Select multiple items and paste them together.
- Build locally with ad hoc signing or supply a signing identity. Includes a new app icon.

## 1.0.0 · 构建 40

- 移除历史列表右键菜单，避免绘制菜单高亮行时崩溃。
- 启动时清理异常退出遗留的快速查看临时目录。
- 沿用 ClipShelf 原有历史和 ⌥⌘C 快捷键。
- 通栏搜索框与紧凑历史列表，显示来源应用图标。
- 预览文字、图片与文档，重新关联失效文件，按 ⌥⌘P 复制路径。
- 支持多选粘贴。
- 新增应用图标，支持默认临时签名及自选签名证书。
