# Nook 本地维护说明

Nook 是 [Maccy](https://github.com/p0deje/Maccy) 的私有副本，自己编译自用，不发布。沿用 MIT 许可证，关于窗口保留原作者署名。

## 仓库

- `origin`：`uhovohu/nook`（私有）
- `upstream`：`p0deje/Maccy`
- `main` 基于 Maccy 2.8.0 标签

## 和 Maccy 的区别

**弹窗**
- 弹窗是系统气泡 `NSPopover`，尖角指向菜单栏图标（`Maccy/PopupPopover.swift`）
- 宽 320，高度跟内容走，最高 450（`Popup.width`、`Popup.maxHeight`）
- 打开时激活 Nook，关闭时把焦点还给原来的前台应用；粘贴会等焦点切回再按 ⌘V（`Clipboard.paste`）
- 删掉的功能：弹出位置设置（鼠标处、窗口中央等）、选屏幕、拖动移动、拖边缘改大小、隐藏菜单栏图标
- 预览栏保留，手动打开；打开时气泡往一侧变宽，宽度用设置里的 `previewWidth`，不能拖
- 滚动条保持系统默认

**改名和外观**
- 应用名 Nook，Bundle ID `com.uhovohu.Nook`；模块名、target、scheme、文件夹仍叫 Maccy，方便合并上游
- 应用图标在 `Maccy/Assets.xcassets/AppIcon.appiconset`；菜单栏默认图标是系统符号 `archivebox`
- 删掉的功能 `.strings` 文案没删，以免合并上游时冲突

**更新**
- Sparkle 自动更新已去掉：不链接 Sparkle、没有检查更新入口、`Info.plist` 没有更新地址。工程里的 Sparkle 包引用还在，没用到

## 编译安装

```bash
./build-app.sh --install
```

- Release 编译，用钥匙串里的自签名证书「Nook Local Signing」签名，装到 `/Applications/Nook.app` 并启动；不带 `--install` 只编译
- 证书固定，重新编译后辅助功能权限不用重新授权；换了证书就要到「系统设置 → 隐私与安全性 → 辅助功能」重新给 Nook 打勾
- 证书丢了重建：用 openssl 生成带 `codeSigning` 用途的自签名证书，`security import` 进登录钥匙串，再用 `security add-trusted-cert -r trustRoot -p codeSign` 设为信任（会弹密码框）

## 数据

- 沙盒容器：`~/Library/Containers/com.uhovohu.Nook/`
- 历史库：容器内 `Data/Library/Application Support/Maccy/Storage.sqlite`
- 设置：容器内 `Data/Library/Preferences/com.uhovohu.Nook.plist`
- 从 Maccy 迁移过一次（历史库和设置）；Maccy 的旧容器 `~/Library/Containers/org.p0deje.Maccy/` 留作备份

## 跟进上游新版

1. `git fetch upstream --tags`
2. `git merge <新版本标签>`，例如 `git merge 2.9.0`
3. 解决冲突，重点看：
   - `Maccy/AppDelegate.swift`、`Maccy/Observables/Popup.swift`、`Maccy/Observables/SlideoutController.swift`、`Maccy/Views/SlideoutView.swift`、`Maccy/Views/ContentView.swift`
   - 上游改了 `FloatingPanel.swift`、`PopupPosition.swift`：这两个文件 Nook 已删，把上游改动的意思搬进 `PopupPopover.swift`，或者确认不需要
   - `project.pbxproj`：Bundle ID、`PRODUCT_NAME = Nook`、`PRODUCT_MODULE_NAME = Maccy`、不链接 Sparkle
   - 新增的 `.strings` 里出现的「Maccy」改成「Nook」
4. `./build-app.sh --install`，试一遍：弹出、搜索、选中复制、粘贴、预览
5. commit + push

## 已知问题

- 单元测试在 Xcode 26.3 上编译不过：上游 `MaccyTests/ClipboardTests.swift` 用了 Xcode 26.4 才有的 `Test.cancel`。升级 Xcode 后再跑
