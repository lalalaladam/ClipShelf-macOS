<p align="center"><img src="Resources/icon.png" width="112" alt="ClipShelf"></p>
<h1 align="center">ClipShelf</h1>
<p align="center">Search your Mac’s clipboard history, preview a selection, and paste several items at once.</p>
<p align="center"><a href="README.md">简体中文</a> · <a href="PRIVACY.md">Privacy</a> · <a href="CHANGELOG.md">Changes</a> · <a href="LICENSE">MIT</a></p>

**Apple Silicon (ARM64) · Simplified Chinese UI** · [Download v1.0.9 · Build 49](https://github.com/lalalaladam/ClipShelf-macOS/releases/tag/v1.0.9)

The release uses an ad hoc signature and is not notarized by Apple. macOS may block it. You can also build from source below.

Arrows and the scroll indicator sit beside the preview, clear of text and images. Click an arrow to move one page. The indicator fades after scrolling stops. Both controls disappear when everything fits.

The panel opens with 15 recent clips. Press ↓ on clip 15 or hold ↓ to expand the list and move to clip 16. Moving back up keeps the list open. You can also click 展开全部 or 收起. The preview stays in place when the selection is unchanged. Search always covers the full history.

Open **All Snippets → ＋ 添加 Snippet** to save text with a name, optional keyword and category. Matching snippets appear first in history searches. Press Return to paste or right-click a starred row to edit or delete it. Keywords do not trigger text expansion.

Click the gear in **All Snippets** to manage categories in a separate window. Deleting a category returns its entries to 默认. Search, sort by column, double-click to edit, or move and delete multiple rows. Export saves every category and snippet as plain JSON. Import merges a ClipShelf backup without overwriting existing entries.

Use Return or commas to enter multiple keywords and aliases. In the manager, search for any text and drag matching rows to save their order for that query, ignoring case. The main panel follows the same order. 恢复默认排序 resets only that query. Clear the search to sort by column.

## Installation and Accessibility

**Updating?** Quit ClipShelf in Activity Monitor or run `killall ClipShelf` in Terminal before replacing the app. Your existing history stays in place.

Download **Build-49.zip**, unzip it, move **ClipShelf.app** to Applications and open it there. Recording starts on launch.

**macOS 27.3 and later** — Open **System Settings → Privacy & Security**.

- **System & App Protection Override** — For automatic paste, add or select **ClipShelf**. If prompted, choose the apps you paste into. If paste fails in one app, click ⓘ next to ClipShelf and check that app’s access.
- **Full Disk Access** — If a protected file cannot be previewed or copied, check **Files & Folders** first. If offered, choose only the folders you need. Text history and automatic paste do not require full disk access.

If ClipShelf is missing, click **+** and select **ClipShelf.app** in Applications. Avoid bypassing system protections for routine use. [Apple’s permission guide](https://support.apple.com/en-us/149699)

**Accessibility settings on earlier systems**

- macOS 13 through 27 where available: System Settings → Privacy & Security → Accessibility
- macOS 12: System Preferences → Security & Privacy → Privacy → Accessibility

**Test automatic paste** by copying text, clicking a text field in the destination app, pressing **⌥⌘C**, selecting the clip and pressing Return.

Without permission, press **⌘C** on the selected clip, then **⌘V** in the destination app.

![ClipShelf showing a sample itinerary beside the history list](docs/screenshots/history.png)

## Try it

Copy a paragraph, a picture and a file in Finder. Press **⌥⌘C** and type a word to find a clip. Click a row to preview it. Hold **⌘** to add individual rows or **⇧** to select a range.

| Action | Shortcut |
| --- | --- |
| Show or hide the panel | ⌥⌘C |
| Paste the selection / one item | Return / double-click |
| Copy without pasting | ⌘C |
| Copy file and image paths, skipping text | ⌥⌘P |
| Delete selected history entries, keeping original files | ⌥⌘⌫ |
| Quick Look | Space |
| Hide and keep recording | Esc or ⌘Q |

Preview PDFs with PDFKit and other supported files with Quick Look. ClipShelf uses bookmarks to follow files moved on the same volume. If a link breaks, locate the original in the preview pane. File previews depend on the original file. Paths to cached images can expire.

## Build from source

Use a Mac with a recent Xcode or Command Line Tools installation. The build targets the current Mac.

```sh
bash build.sh
```

Unzip the archive printed by the script under `build/Archives.noindex/`, move ClipShelf.app to Applications, then open it. See [development notes](CONTRIBUTING.md) for signing and tests.

## Privacy and quitting

Read [Privacy](PRIVACY.md) before copying sensitive material.

To start at login, add the app in System Settings → General → Login Items. To stop recording, quit ClipShelf in Activity Monitor or run `killall ClipShelf` in Terminal. To uninstall, remove the login item, quit, then remove the app. [Remove saved data separately](PRIVACY.md#removal).
