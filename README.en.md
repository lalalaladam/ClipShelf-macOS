<p align="center"><img src="Resources/icon.png" width="112" alt="ClipShelf"></p>
<h1 align="center">ClipShelf</h1>
<p align="center">Search your Mac’s clipboard history, preview a selection, and paste several items at once.</p>
<p align="center"><a href="README.md">简体中文</a> · <a href="PRIVACY.md">Privacy</a> · <a href="CHANGELOG.md">Changes</a> · <a href="LICENSE">MIT</a></p>

**Apple Silicon (ARM64)** · [Download the latest release](https://github.com/lalalaladam/ClipShelf-macOS/releases/latest)

The release uses an ad hoc signature and is not notarized by Apple. macOS may block it. You can also build from source below.

## Installation and Accessibility

**Automatic paste with Return or a double-click requires Accessibility access.** ClipShelf uses it to send ⌘V to the destination app.

1. Download **Build-39.zip**, unzip it, move **ClipShelf.app** to Applications and open it there. Recording starts on launch.
2. Enable **ClipShelf** in the list below. If missing, click **+** and choose **ClipShelf.app** from Applications or drag it into the list.

   - **macOS 13 and later**: System Settings → Privacy & Security → Accessibility
   - **macOS 12**: System Preferences → Security & Privacy → Privacy → Accessibility

   These paths describe system settings, not compatibility with older releases.

3. Copy some text, click a text field in another app, press **⌥⌘C**, select the clip and press Return.

Without permission, press **⌘C** on the selected clip, then **⌘V** in the destination app.

![ClipShelf showing a sample itinerary beside the history list](docs/screenshots/history.png)

*Sample data. The interface is currently in Simplified Chinese.*

## Try it

Copy a paragraph, a picture and a file in Finder. Press **⌥⌘C** and type a word to find a clip. Click a row to preview it. Hold **⌘** to add individual rows or **⇧** to select a range.

| Action | Shortcut |
| --- | --- |
| Show or hide the panel | ⌥⌘C |
| Paste the selection / one item | Return / double-click |
| Copy without pasting | ⌘C |
| Copy file and image paths, skipping text | ⌥⌘P |
| Quick Look | Space |
| Hide and keep recording | Esc or ⌘Q |

Preview PDFs with PDFKit and other supported files with Quick Look. ClipShelf uses bookmarks to follow files moved on the same volume. If a link breaks, locate the original in the preview pane. File previews depend on the original file. Paths to cached images can expire.

## Build from source

Use a Mac with a recent Xcode or Command Line Tools installation. The build targets the current Mac.

```sh
bash build.sh
```

Unzip the archive printed by the script under `build/Archives.noindex/`, move ClipShelf.app to Applications, then open it. The default ad hoc signature is for local builds. See [development notes](CONTRIBUTING.md) for signing and tests.

## Privacy and quitting

Read [Privacy](PRIVACY.md) before copying sensitive material.

To start at login, add the app in System Settings → General → Login Items. To stop recording, right-click the list and choose **退出 ClipShelf**. To uninstall, remove the login item, quit, then remove the app. [Remove saved data separately](PRIVACY.md#removal).
