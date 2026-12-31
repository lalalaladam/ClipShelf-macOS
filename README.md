<p align="center"><img src="Resources/icon.png" width="112" alt="ClipShelf"></p>
<h1 align="center">ClipShelf</h1>
<p align="center">在 Mac 上搜索剪贴板历史，预览内容，一次粘贴多条记录。</p>
<p align="center"><a href="README.en.md">English</a> · <a href="PRIVACY.md">隐私说明</a> · <a href="CHANGELOG.md">更新记录</a> · <a href="LICENSE">MIT 许可</a></p>

**Apple Silicon (ARM64)** · [下载 v1.0.2 · Build 42](https://github.com/lalalaladam/ClipShelf-macOS/releases/tag/v1.0.2)

发布包使用临时签名，未经 Apple 公证，macOS 可能会阻止打开。也可以按下方步骤从源码构建。

面板默认显示最近 15 条。在第 15 条继续按 ↓ 或按住 ↓，列表会自动展开并选中第 16 条。按 ↑ 返回时列表保持展开。也可以点击「展开全部」或「收起」。选中内容不变时，预览会保留在原处。搜索始终覆盖全部历史。

## 安装与授权

**从旧版升级**：先在「活动监视器」中退出 ClipShelf，或在终端运行 `killall ClipShelf`，再替换应用。已有历史记录会保留。

下载 **Build-42.zip**，解压后将 **ClipShelf.app** 拖到「应用程序」并打开。启动后即开始记录剪贴板。

**macOS 27.3 及更新版本**：打开 **系统设置 → 隐私与安全**，按需检查以下两项。

- **系统与 App 保护覆盖**：要用回车或双击自动粘贴，请添加或选中 **ClipShelf**。若系统让你选择 App，选中接收粘贴的目标应用。如果只有某个应用无法粘贴，点 ClipShelf 旁的 ⓘ 检查该应用是否在允许列表中。
- **完全磁盘访问权限**：如果无法预览或复制受保护位置的文件，先在「文件与文件夹」中检查 ClipShelf 的权限。若系统提供「选择文件夹」，只授权需要的位置。普通文本历史和自动粘贴无需开放整个磁盘。

列表中没有 ClipShelf 时，点 **＋**，从「应用程序」选择 **ClipShelf.app**。无需为常规使用选择「绕过系统保护」。[Apple 权限说明](https://support.apple.com/zh-cn/guide/mac-help/mchl211c911f/27/mac/27)

**旧版授权路径**

- macOS 27 的传统入口：系统设置 → 隐私与安全 → 无障碍
- macOS 26、15、14、13：系统设置 → 隐私与安全性 → 辅助功能
- macOS 12：系统偏好设置 → 安全性与隐私 → 隐私 → 辅助功能

**验证自动粘贴**：复制一段文字，在目标应用中点一下输入框，按 **⌥⌘C** 选中记录并回车，确认文字出现在输入框中。

**不授权也能用。** 在历史面板中选中记录按 **⌘C**，切回目标应用按 **⌘V** 手动粘贴。

![ClipShelf 左侧历史列表与右侧行程预览](docs/screenshots/history.png)

## 第一次使用

试着复制一段文字、一张图片和 Finder 中的文件。按 **⌥⌘C** 打开面板，直接输入关键词搜索。点选一条记录即可预览，按住 **⌘** 多选，或按住 **⇧** 连选。

| 操作 | 快捷键 |
| --- | --- |
| 显示或隐藏面板 | ⌥⌘C |
| 粘贴所选内容 / 单条内容 | 回车 / 双击 |
| 仅复制 | ⌘C |
| 复制文件和图片的绝对路径，跳过文字 | ⌥⌘P |
| 快速查看 | 空格 |
| 隐藏面板，继续记录 | Esc 或 ⌘Q |

PDF 使用 PDFKit 预览，其他支持的文件使用系统快速查看。文件在同一磁盘卷内移动或改名时，ClipShelf 会尝试通过书签找到它。链接失效时，可在预览区重新关联原文件。预览依赖原文件，缓存图片的路径会随清理失效。

## 从源码构建

在 Mac 上安装较新的 Xcode 或命令行工具，在项目目录运行以下命令。默认按本机架构构建。

```sh
bash build.sh
```

解压脚本在 `build/Archives.noindex/` 下生成的 ZIP，将 ClipShelf.app 拖入“应用程序”后打开。签名和测试步骤见[开发说明](CONTRIBUTING.md)。

## 隐私与退出

复制敏感信息前请阅读[隐私说明](PRIVACY.md)。

如需开机启动，可在“系统设置 → 通用 → 登录项”中添加应用。要停止记录，请在「活动监视器」中选中 ClipShelf 并退出，或在终端运行 `killall ClipShelf`。卸载时先移除登录项、完全退出，再删除应用。[已存数据需另行清理](PRIVACY.md#removal)。
