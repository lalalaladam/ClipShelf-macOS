<p align="center"><img src="Resources/icon.png" width="112" alt="ClipShelf"></p>
<h1 align="center">ClipShelf</h1>
<p align="center">在 Mac 上搜索剪贴板历史，预览内容，一次粘贴多条记录。</p>
<p align="center"><a href="README.md">English</a> · <a href="PRIVACY.md">隐私说明</a> · <a href="CHANGELOG.md">更新记录</a> · <a href="LICENSE">MIT 许可</a></p>

**Apple Silicon (ARM64)** · [下载最新版本](https://github.com/lalalaladam/ClipShelf-macOS/releases/latest)

发布包使用临时签名，未经 Apple 公证，macOS 可能会阻止打开。也可以按下方步骤从源码构建。

![ClipShelf 左侧历史列表与右侧行程预览](docs/screenshots/history.png)

*界面使用虚构的旅行计划演示，当前仅支持简体中文。*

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

## 构建和安装

在 Mac 上安装较新的 Xcode 或命令行工具，在项目目录运行以下命令。默认按本机架构构建。

```sh
bash build.sh
```

解压脚本在 `build/Archives.noindex/` 下生成的 ZIP，将 ClipShelf.app 拖入“应用程序”后打开。默认临时签名仅供本地构建，其他签名方式和测试步骤见[开发说明](CONTRIBUTING.md)。

**打开应用就会开始记录。** 复制敏感信息前请阅读[隐私说明](PRIVACY.md)。自动粘贴需要在“系统设置 → 隐私与安全性 → 辅助功能”中允许 ClipShelf。也可以仅复制，再手动粘贴。

如需开机启动，可在“系统设置 → 通用 → 登录项”中添加应用。要停止记录，请右键点按历史列表，选择 **退出 ClipShelf**。卸载时先移除登录项、完全退出，再删除应用。[已存数据需另行清理](PRIVACY.md#removal)。

