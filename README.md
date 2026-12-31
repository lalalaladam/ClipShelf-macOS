<p align="center"><img src="Resources/icon.png" width="112" alt="ClipShelf"></p>
<h1 align="center">ClipShelf</h1>
<p align="center">在 Mac 上搜索剪贴板历史，预览内容，一次粘贴多条记录。</p>
<p align="center"><a href="README.en.md">English</a> · <a href="PRIVACY.md">隐私说明</a> · <a href="CHANGELOG.md">更新记录</a> · <a href="LICENSE">MIT 许可</a></p>

**Apple Silicon (ARM64)** · [下载最新版本](https://github.com/lalalaladam/ClipShelf-macOS/releases/latest)

发布包使用临时签名，未经 Apple 公证，macOS 可能会阻止打开。也可以按下方步骤从源码构建。

## 安装与授权

**按回车或双击记录自动粘贴，需要先给 ClipShelf 开启「无障碍」（旧称「辅助功能」）权限。** ClipShelf 用它向目标应用发送 ⌘V。

1. 下载 **Build-39.zip**，解压后将 **ClipShelf.app** 拖到「应用程序」，再从那里打开。启动后就会记录剪贴板内容。
2. 按系统版本找到权限列表，打开或勾选 **ClipShelf**。如果列表中没有它，点 **＋** 从「应用程序」添加 **ClipShelf.app**，或将它拖入列表。

   - **macOS 27**：系统设置 → 隐私与安全 → 无障碍
   - **macOS 26、15、14、13**：系统设置 → 隐私与安全性 → 辅助功能
   - **macOS 12**：系统偏好设置 → 安全性与隐私 → 隐私 → 辅助功能

   旧版路径仅供参考，不代表当前安装包支持所有旧系统。

3. 复制一段文字，在目标应用中点一下输入框，按 **⌥⌘C** 打开历史，选中记录后按回车。文字应插入刚才的输入框。

**不授权也能用。** 在历史面板中选中记录按 **⌘C**，切回目标应用按 **⌘V** 手动粘贴。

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

## 从源码构建

在 Mac 上安装较新的 Xcode 或命令行工具，在项目目录运行以下命令。默认按本机架构构建。

```sh
bash build.sh
```

解压脚本在 `build/Archives.noindex/` 下生成的 ZIP，将 ClipShelf.app 拖入“应用程序”后打开。默认临时签名仅供本地构建，其他签名方式和测试步骤见[开发说明](CONTRIBUTING.md)。

## 隐私与退出

复制敏感信息前请阅读[隐私说明](PRIVACY.md)。

如需开机启动，可在“系统设置 → 通用 → 登录项”中添加应用。要停止记录，请右键点按历史列表，选择 **退出 ClipShelf**。卸载时先移除登录项、完全退出，再删除应用。[已存数据需另行清理](PRIVACY.md#removal)。
