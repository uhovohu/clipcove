# Clipcove（剪贴湾）

[English](README.md)

Clipcove 是一个轻量的 macOS 剪贴板历史工具。它常驻菜单栏，点图标就在下方弹出系统原生气泡，所有数据都只存在你自己的 Mac 上。

Clipcove 是独立维护的项目，基于 Alex Rodionov 的 [Maccy](https://github.com/p0deje/Maccy) 2.8.0，按 MIT 许可证使用。

## 功能

- **菜单栏气泡**：点图标或按 <kbd>⇧</kbd><kbd>⌘</kbd><kbd>C</kbd> 打开。再点一下图标、按 <kbd>Esc</kbd> 或点其他地方即关闭。
- **边打字边搜索**：支持精确、模糊、正则和混合四种匹配方式。
- **分类条**：全部、收藏、文本、图片、文件、链接等；在设置里选要显示哪些，也可以整条隐藏。
- **筛选面板**：按类型、来源应用、日期筛选。日期可选今天、昨天、本周、本月或自定义范围。
- **预览气泡**：主气泡旁边的第二个气泡，显示选中条目的完整文字或图片。工具栏可以复制图片里识别出的文字、编辑、收藏、删除。用预览按钮或 <kbd>⌃</kbd><kbd>Space</kbd> 开关。
- **多选合并复制**：点方框加对勾的按钮，按想要的顺序勾选条目，再点一次按钮，这些文字就按行合并后复制到剪贴板。
- **收藏**：<kbd>⌥</kbd><kbd>P</kbd> 把条目固定在最上方。
- **不限条数**：历史一直保留，直到你主动清理。在"设置 › 存储"里可以看到占用了多少空间。复制文件和程序时只记路径，不存文件内容。
- **清理**：右键图标 › 清理 › 自定义日期或全部历史。默认保留收藏的条目。
- **暂停记录**：在右键菜单里操作，或按住 <kbd>⌥</kbd> 点图标。按住 <kbd>⌥</kbd><kbd>⇧</kbd> 点图标则只忽略下一次复制。
- **又快又省**：启动时只加载一份很小的目录，列表滚动到哪里才加载到哪里，搜索在后台线程进行。
- **界面语言**：英文和简体中文。

## 用法

| 操作 | 按键 |
|---|---|
| 打开或关闭 | <kbd>⇧</kbd><kbd>⌘</kbd><kbd>C</kbd>，或点菜单栏图标 |
| 移动选择 | <kbd>↑</kbd> <kbd>↓</kbd> |
| 复制选中条目 | <kbd>Return</kbd> 或单击 |
| 复制并粘贴到之前的程序 | <kbd>⌥</kbd><kbd>Return</kbd> 或按住 <kbd>⌥</kbd> 单击 |
| 粘贴为纯文本 | <kbd>⌥</kbd><kbd>⇧</kbd><kbd>Return</kbd> |
| 收藏或取消收藏 | <kbd>⌥</kbd><kbd>P</kbd> |
| 删除条目 | <kbd>⌥</kbd><kbd>⌫</kbd> |
| 开关预览 | <kbd>⌃</kbd><kbd>Space</kbd> |
| 清空未收藏 / 全部条目 | <kbd>⌥</kbd><kbd>⌘</kbd><kbd>⌫</kbd> / <kbd>⇧</kbd><kbd>⌥</kbd><kbd>⌘</kbd><kbd>⌫</kbd> |
| 设置 | <kbd>⌘</kbd><kbd>,</kbd>，或右键图标 |

想让每次选中条目都自动粘贴，在设置里打开"自动粘贴"。

## 安装

1. 从 [Releases](https://github.com/uhovohu/clipcove/releases/latest) 下载 `Clipcove-x.y.z.dmg`，打开后把 Clipcove 拖进"应用程序"。
2. Clipcove 没有用 Apple 开发者证书签名，第一次打开会被系统拦下。在"终端"里运行一次下面这行，之后就能正常打开：

```sh
xattr -dr com.apple.quarantine /Applications/Clipcove.app
```

Apple 芯片和 Intel 的 Mac 都能用。

## 系统要求

- macOS 14 Sonoma 或更新版本
- 辅助功能权限（系统设置 › 隐私与安全性 › 辅助功能）：只有往其他程序里粘贴时才需要。Clipcove 只在你原来的程序已经回到前台、剪贴板里还是你选的那条内容时才会粘贴。

## 从源码编译

1. 用 Xcode 26 或更新版本打开 `Clipcove.xcodeproj`。
2. 选择 `Clipcove` scheme，编译。

命令行：

```sh
xcodebuild -project Clipcove.xcodeproj -scheme Clipcove -configuration Release build
```

## 进阶

用脚本暂停和恢复记录：

```sh
defaults write com.uhovohu.Clipcove ignoreEvents true   # 暂停
defaults write com.uhovohu.Clipcove ignoreEvents false  # 恢复
```

调整检查剪贴板的频率（单位秒，默认 0.5）：

```sh
defaults write com.uhovohu.Clipcove clipboardCheckInterval 0.1
```

不想记录"通用剪贴板"从其他设备传来的内容：在"设置 › 忽略 › 忽略剪贴板类型"里添加 `com.apple.is-remote-clipboard`。

## 隐私

所有数据只存在你的 Mac 上。Clipcove 不联网，也不检查更新。如果打开了通知，通知里只显示"已复制"，不会显示复制的内容。

## 许可证

MIT，见 [LICENSE](LICENSE)。原作者 Maccy 的版权声明保留在许可证文件和"关于 Clipcove"窗口里。
