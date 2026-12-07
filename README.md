# Clipcove

[中文说明](README.zh-CN.md)

Clipcove is a lightweight clipboard history manager for macOS. It lives in the menu bar, opens as a native popover under its icon, and keeps everything on your Mac.

Clipcove is an independent project based on [Maccy](https://github.com/p0deje/Maccy) 2.8.0 by Alex Rodionov, used under the MIT License.

## Features

- **Menu bar popover** – click the icon or press <kbd>⇧</kbd><kbd>⌘</kbd><kbd>C</kbd>. Click the icon again, press <kbd>Esc</kbd>, or click anywhere else to close it.
- **Search as you type** – exact, fuzzy, regular expression, or mixed matching.
- **Categories** – All, Pinned, Text, Image, File, Link and more; choose which ones appear in Settings, or hide the bar.
- **Filter panel** – narrow the list by type, source app, and date (today, yesterday, this week, this month, or a custom range).
- **Preview bubble** – a second bubble beside the popup shows the full text or image of the selected item, with buttons to copy text recognized in an image, edit, pin, and delete. Toggle it with the preview button or <kbd>⌃</kbd><kbd>Space</kbd>.
- **Multi-select merge copy** – click the checkbox button, tick items in the order you want, then click it again: the texts are joined line by line and copied.
- **Pins** – <kbd>⌥</kbd><kbd>P</kbd> keeps an item at the top.
- **No item limit** – history is kept until you clean it up. Settings › Storage shows how much space it uses. Copied files and apps are stored as a path only, never their contents.
- **Clean up** – right-click the icon › Clean Up › a custom date range or all history. Pinned items are kept unless you choose otherwise.
- **Pause recording** – from the right-click menu, or <kbd>⌥</kbd>-click the icon. <kbd>⌥</kbd><kbd>⇧</kbd>-click ignores only the next copy.
- **Fast and light** – the list loads a small index and pages rows in as you scroll; search runs off the main thread.
- **English and Simplified Chinese.**

## Usage

| Action | Keys |
|---|---|
| Open or close | <kbd>⇧</kbd><kbd>⌘</kbd><kbd>C</kbd>, or click the menu bar icon |
| Move the selection | <kbd>↑</kbd> <kbd>↓</kbd> |
| Copy the selected item | <kbd>Return</kbd> or click |
| Copy and paste into the previous app | <kbd>⌥</kbd><kbd>Return</kbd> or <kbd>⌥</kbd>-click |
| Paste without formatting | <kbd>⌥</kbd><kbd>⇧</kbd><kbd>Return</kbd> |
| Pin or unpin | <kbd>⌥</kbd><kbd>P</kbd> |
| Delete the item | <kbd>⌥</kbd><kbd>⌫</kbd> |
| Toggle the preview | <kbd>⌃</kbd><kbd>Space</kbd> |
| Clear unpinned / all items | <kbd>⌥</kbd><kbd>⌘</kbd><kbd>⌫</kbd> / <kbd>⇧</kbd><kbd>⌥</kbd><kbd>⌘</kbd><kbd>⌫</kbd> |
| Settings | <kbd>⌘</kbd><kbd>,</kbd> or right-click the icon |

To paste automatically every time you pick an item, turn on "Paste automatically" in Settings.

## Install

1. Download `Clipcove-x.y.z.dmg` from [Releases](https://github.com/uhovohu/clipcove/releases/latest), open it, and drag Clipcove into Applications.
2. Clipcove is not signed with an Apple Developer ID, so macOS blocks it on first launch. Run this once in Terminal, then open Clipcove normally:

```sh
xattr -dr com.apple.quarantine /Applications/Clipcove.app
```

Works on both Apple silicon and Intel Macs.

## Requirements

- macOS 14 Sonoma or later
- Accessibility permission (System Settings › Privacy & Security › Accessibility) – only needed for pasting into other apps. Clipcove pastes only when the app you came from is back in front and the clipboard still holds the item you picked.

## Building from source

1. Open `Clipcove.xcodeproj` in Xcode 26 or later.
2. Select the `Clipcove` scheme and build.

From the command line:

```sh
xcodebuild -project Clipcove.xcodeproj -scheme Clipcove -configuration Release build
```

## Advanced

Pause and resume recording from a script:

```sh
defaults write com.uhovohu.Clipcove ignoreEvents true   # pause
defaults write com.uhovohu.Clipcove ignoreEvents false  # resume
```

Change how often the clipboard is checked (seconds, default 0.5):

```sh
defaults write com.uhovohu.Clipcove clipboardCheckInterval 0.1
```

To skip copies from other devices via Universal Clipboard, add `com.apple.is-remote-clipboard` in Settings › Ignore › Pasteboard Types.

## Privacy

Everything stays on your Mac. Clipcove makes no network requests and does not check for updates. Notifications, if enabled, say only "Copied" and never show what you copied.

## License

MIT. See [LICENSE](LICENSE). The original Maccy copyright notice is kept in the license file and in the About window.
