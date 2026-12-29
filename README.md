# NotchOverflow

一只帮你收拾 Mac 菜单栏的小狗。把偶尔才用的图标放在它左边，收起来给常用图标留出空间。想用时，点小狗就能找回来。

<p align="center">
  <img src="docs/menu.png" width="300" alt="蓝围巾小狗站在骨头形菜单上，下面是六个示例应用"><img src="docs/fetch.png" width="300" alt="小狗叼着骨头跑回来，应用列表淡出并模糊">
</p>

<p align="center">菜单与捡骨头的离屏实拍 · 使用虚构的示例应用 · 系统玻璃效果随桌面背景变化</p>

## 从源码运行

需要 Mac、Swift 编译器和 macOS 26 或更新的 SDK。构建脚本以 macOS 13 为最低部署目标，按本机架构编译。macOS 26 及以上使用额外的玻璃效果，旧系统使用原生毛玻璃。当前在 Apple Silicon 上测试。

```sh
git clone https://github.com/BossXuInChina/NotchOverflow.git
cd NotchOverflow
./build.sh
open build/NotchOverflow.app
```

脚本只在本地编译和临时签名，无需下载第三方依赖。长期使用可以先退出，再将 `build/NotchOverflow.app` 移到「应用程序」中打开。更新或移动后，macOS 可能要求重新授予辅助功能权限。

## 第一次使用

1. 点菜单栏的小狗，进入「更多」并展开左侧图标。按住 ⌘ 拖动可移动的图标，把常用的留在右边。
2. 选择「收起左侧图标」。如果小狗位置太靠近刘海，先按住 ⌘ 往右拖一点，再试一次。
3. 在「更多」中选择「授权辅助功能」，允许自动识别隐藏的应用。点列表项打开应用，按住 ⌥ 点击则尝试操作它原来的菜单栏图标。部分应用不支持此操作。

右键点小狗可以打开系统样式的菜单。找不到小狗时，再次打开正在运行的 NotchOverflow 可展开图标。「更多」里也可以开启 Dock 小狗。

## 陪小狗玩一会儿

点脚边的骨头随机抛出，也可以拖动后松手。骨头会在菜单边缘弹跳，小狗追上后叼回来，跑到原位再放下。此时应用列表和按钮会模糊并变淡，小狗和玻璃底板保持原样。想带它散步，可以拖动小狗，或选「更多 → 遛一圈」。

## 权限与本地数据

收起和展开图标无需辅助功能权限。授权后，应用通过 macOS 辅助功能接口读取菜单栏项目的位置和大小，并在你选择操作原图标时尝试触发它。未授权时只能显示之前缓存过的应用快捷方式，第一次使用时列表可能为空。

- `~/Library/Application Support/NotchOverflow/config.json` 保存收起状态。
- 同一目录的 `shortcuts.json` 缓存应用路径，供未授权时使用。
- Dock 开关和菜单栏位置由系统偏好设置保存。

菜单由本地 WebKit 页面渲染，没有遥测或远程服务。多显示器、不同的菜单栏布局和第三方图标的辅助功能支持情况都可能影响识别结果。

## 开发与测试

```sh
./test.sh
```

测试覆盖菜单栏布局稳定性和离屏菜单交互，无需移动鼠标或授权辅助功能。布局判断在 `CollapseLayout.swift`，系统菜单和应用启动在 `NotchOverflow.swift`，菜单栏与 Dock 动画在 `Pup.swift`。骨头形面板由 `BonePanel.swift` 和 `BoneMenu.html` 共同实现。

[MIT License](LICENSE) © 2026 BossXuInChina
