# Clipcove 维护说明

Clipcove（剪贴湾）基于 [Maccy](https://github.com/p0deje/Maccy) 2.8.0 独立维护。沿用 MIT 许可证，关于窗口保留原作者署名。

## 仓库

- `origin`：`uhovohu/clipcove`（公开）
- `upstream`：`p0deje/Maccy`
- `main` 基于 Maccy 2.8.0 标签

## 和 Maccy 的区别

**弹窗**
- 弹窗是系统气泡 `NSPopover`，尖角指向菜单栏图标（`Clipcove/Popover/MainPopoverPresenter.swift`）
- 宽 320，高度跟内容走，最高 450（`Popup.width`、`Popup.maxHeight`）
- 打开时激活 Clipcove，关闭时把焦点还给原来的前台应用；粘贴会等焦点切回再按 ⌘V（`Clipboard.paste`）
- 删掉的功能：弹出位置设置（鼠标处、窗口中央等）、选屏幕、拖动移动、拖边缘改大小、隐藏菜单栏图标
- 预览栏保留，手动打开；打开时气泡往一侧变宽，宽度用设置里的 `previewWidth`，不能拖
- 滚动条保持系统默认

**改名和外观**
- 应用名 Clipcove，Bundle ID `com.uhovohu.Clipcove`；工程、模块名、target、scheme、源码目录已改为 Clipcove
- 应用图标在 `Clipcove/Resources/Assets.xcassets/AppIcon.appiconset`；菜单栏默认图标是系统符号 `archivebox`

**更新**
- Sparkle 自动更新已去掉：不链接 Sparkle、没有检查更新入口、`Info.plist` 没有更新地址。工程里的 Sparkle 包引用还在，没用到

## 编译安装

```bash
./build-app.sh --install
```

- Release 编译，用钥匙串里的本机自签名证书签名，装到 `/Applications/Clipcove.app` 并启动；不带 `--install` 只编译

## 发布

- 版本号改 `project.pbxproj` 里的 `MARKETING_VERSION`，构建号 `CURRENT_PROJECT_VERSION` 加 1
- 通用包（arm64 + x86_64）、临时签名（ad-hoc，不用本机证书）：

```bash
xcodebuild -project Clipcove.xcodeproj -scheme Clipcove -configuration Release -derivedDataPath /tmp/clipcove-release ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= CODE_SIGN_STYLE=Manual CODE_SIGN_ENTITLEMENTS="$PWD/Clipcove/Clipcove.entitlements" build
```

- 打 DMG：建一个目录，放入 `Clipcove.app` 和指向 `/Applications` 的替身，`hdiutil create -volname "Clipcove x.y.z" -srcfolder 目录 -fs HFS+ -format UDZO Clipcove-x.y.z.dmg`
- `gh release create vx.y.z Clipcove-x.y.z.dmg`；没有开发者证书，用户首次打开要跑 README 里的 `xattr` 命令

## 上游

- 不再合并上游 Maccy 的新版本，Clipcove 独立维护；`upstream` 远程只留作查阅原版代码

## 已知问题

- 单元测试在 Xcode 26.3 上编译不过：上游 `ClipcoveTests/ClipboardTests.swift` 用了 Xcode 26.4 才有的 `Test.cancel`。升级 Xcode 后再跑
