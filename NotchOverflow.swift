import ApplicationServices
import Cocoa
import Foundation

// MARK: - Models

struct OverflowConfig: Codable {
    var collapseLeft: Bool = true
}

struct DiscoveredItem {
    let key: String
    let bundleId: String
    let appName: String
    let icon: NSImage?
    let pid: pid_t
    let axElement: AXUIElement
    let frame: CGRect
    let isHidden: Bool
}

// An embedded launcher belongs to the enclosing application.
func launchTarget(_ url: URL?) -> URL? {
    guard var target = url, target.pathExtension == "app" else { return nil }
    var parent = target.deletingLastPathComponent()
    while parent.path.count > 1 {
        if parent.pathExtension == "app" { target = parent }
        parent.deleteLastPathComponent()
    }
    guard !target.path.hasPrefix("/System/Library/") else { return nil }
    return target
}

// MARK: - AppDelegate

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let configPath: String = {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return appSupport.appendingPathComponent("NotchOverflow/config.json").path
    }()

    private let pup = PupAnimator()
    private var dockEnabled: Bool { UserDefaults.standard.bool(forKey: "ShowPupInDock") }
    private var statusItem: NSStatusItem?
    private var spacerItem: NSStatusItem?
    private let dropdownMenu = NSMenu()
    private lazy var boneMenu: BonePanel = {
        let panel = BonePanel()
        panel.onDismiss = { [weak self] in
            self?.statusItem?.button?.highlight(false)
            self?.pup.menu(false)
        }
        panel.onError = { [weak self] in self?.showNativeMenu() }
        panel.onAction = { [weak self] action, index, option in
            self?.handlePanelAction(action,index:index,option:option)
        }
        return panel
    }()
    private var panelItems: [NSMenuItem] = []
    private var config = OverflowConfig()
    private var layoutGeneration = 0
    private var collapsePending = false
    private var isCollapsed: Bool { layoutSample()?.collapsed == true }
    private var placements = [CGFloat]()
    private var recollapseWorkItem: DispatchWorkItem?

    private let triggerAutosave = "NotchOverflowTrigger"
    private let spacerAutosave = "NotchOverflowSpacer"
    // 380pt from right edge keeps ··· safely to the LEFT of Battery, Input, Spotlight, Control Center & Clock
    private let defaultTriggerDistFromRight: Double = 380.0

    func applicationDidFinishLaunching(_ notification: Notification) {
        config = loadConfig()
        setupStatusItem()
        dropdownMenu.delegate = self
        if dockEnabled { configureDock(true) }
    }

    // Re-launching / clicking app in Spotlight or /Applications always expands hidden bar safely
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        pup.play("hello")
        if collapsePending || config.collapseLeft { requestCollapse(false) }
        return true
    }

    private func rightEdgeOfNotch() -> CGFloat {
        NSScreen.main?.auxiliaryTopRightArea?.minX ?? 0
    }

    private func setupStatusItem() {
        let ud = UserDefaults.standard
        let triggerPosKey = "NSStatusItem Preferred Position \(triggerAutosave)"
        if ud.object(forKey: triggerPosKey) == nil {
            ud.set(defaultTriggerDistFromRight, forKey: triggerPosKey)
            ud.synchronize()
        }

        let item = NSStatusBar.system.statusItem(withLength: 28)
        item.autosaveName = triggerAutosave
        item.button?.target = self
        item.button?.action = #selector(togglePanel(_:))
        item.button?.sendAction(on:[.leftMouseUp,.rightMouseUp])
        if let btn = item.button {
            btn.toolTip = "NotchOverflow · 左键打开小狗菜单，右键打开系统菜单"
            btn.setAccessibilityLabel("NotchOverflow")
            pup.attach(btn)
        }
        statusItem = item

        if config.collapseLeft || CommandLine.arguments.contains("--collapse-left") {
            requestCollapse(true)
        }
    }

    @objc private func togglePanel(_ button:NSStatusBarButton) {
        if boneMenu.showing { boneMenu.dismiss(); return }
        if NSApp.currentEvent?.type == .rightMouseUp || NSEvent.modifierFlags.contains(.control) {
            showNativeMenu()
            return
        }
        menuNeedsUpdate(dropdownMenu)
        panelItems = dropdownMenu.items.filter { $0.representedObject is URL || $0.representedObject is DiscoveredItem }
        pup.menu(true)
        button.highlight(true)
        boneMenu.present(from:button,apps:panelItems,collapsed:isCollapsed,dock:dockEnabled,trusted:AXIsProcessTrusted())
    }

    private func showNativeMenu() {
        guard let button = statusItem?.button else {return}
        dropdownMenu.popUp(positioning:nil,at:NSPoint(x:0,y:button.bounds.maxY),in:button)
    }

    private func handlePanelAction(_ name:String,index:Int,option:Bool) {
        switch name {
        case "app":
            guard panelItems.indices.contains(index) else {return}
            let entry = panelItems[index]
            if let item = entry.representedObject as? DiscoveredItem {
                launchItem(item,option:option)
            } else { openShortcut(entry) }
        case "collapse": setCollapsed(true)
        case "expand": setCollapsed(false)
        case "dock": toggleDock()
        case "auth": requestAccessibility()
        case "quit": quitApp()
        default: break
        }
    }

    private func layoutSample() -> CollapseLayout.Sample? {
        guard let window = statusItem?.button?.window, let screen = window.screen else {return nil}
        return .init(screen:screen.frame, notchRight:screen.auxiliaryTopRightArea?.minX,
                     trigger:window.frame, spacer:spacerItem?.button?.window?.frame)
    }

    private func removeSpacer() {
        guard let sp = spacerItem else {return}
        sp.length = 1
        NSStatusBar.system.removeStatusItem(sp)
        spacerItem = nil
    }

    private func requestCollapse(_ collapse: Bool) {
        layoutGeneration += 1
        recollapseWorkItem?.cancel()
        recollapseWorkItem = nil
        collapsePending = collapse
        statusItem?.button?.toolTip = "NotchOverflow · 左键打开小狗菜单，右键打开系统菜单"
        if !collapse {
            removeSpacer()
            saveConfig(OverflowConfig(collapseLeft:false))
            return
        }
        removeSpacer()
        placements.removeAll()
        // Let the nonactivating menu end its exit animation before measuring.
        pollLayout(CollapseLayout(), generation:layoutGeneration, attempt:0, delay:0.17)
    }

    private func pollLayout(_ state: CollapseLayout, generation:Int, attempt:Int, delay:Double = 0.05) {
        DispatchQueue.main.asyncAfter(deadline:.now()+delay) { [weak self] in
            guard let self, self.layoutGeneration == generation, self.collapsePending else { return }
            let sample = self.layoutSample()
            var next = state
            let step = next.read(sample)
            if step != .wait {
                NSLog("NotchOverflow layout attempt=\(attempt) phase=\(state.phase) step=\(step) trigger=\(String(describing:sample?.trigger)) spacer=\(String(describing:sample?.spacer)) notch=\(sample?.notchRight ?? 0)")
            }
            switch step {
            case .wait: break
            case .insert:
                guard let sample else {return}
                let ud = UserDefaults.standard
                // The spacer is a separate menu bar item. Never rewrite the dog's saved position.
                if self.placements.isEmpty {
                    let saved = ud.double(forKey:"NSStatusItem Preferred Position \(self.triggerAutosave)")
                    self.placements = sample.placementDistances(saved:saved)
                }
                ud.set(self.placements[attempt], forKey:"NSStatusItem Preferred Position \(self.spacerAutosave)")
                let sp = NSStatusBar.system.statusItem(withLength:1)
                sp.autosaveName = self.spacerAutosave
                sp.button?.title = ""
                sp.button?.isEnabled = false
                self.spacerItem = sp
            case .expand:
                self.spacerItem?.length = 10000
            case .commit:
                self.collapsePending = false
                self.saveConfig(OverflowConfig(collapseLeft:true))
                return
            case .retry:
                self.removeSpacer()
                if attempt + 1 < max(2, self.placements.count) {
                    self.pollLayout(CollapseLayout(),generation:generation,attempt:attempt+1,delay:0.20)
                } else {
                    self.collapsePending = false
                    self.saveConfig(OverflowConfig(collapseLeft:false))
                    self.statusItem?.button?.toolTip = "收起失败，请按住 ⌘ 将小狗往右拖一点再试"
                    self.pup.play("wake")
                }
                return
            }
            self.pollLayout(next,generation:generation,attempt:attempt)
        }
    }

    // MARK: - Persistence

    private func loadConfig() -> OverflowConfig {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: configPath)),
              let cfg = try? JSONDecoder().decode(OverflowConfig.self, from: data) else {
            return OverflowConfig()
        }
        return cfg
    }

    private func saveConfig(_ cfg: OverflowConfig) {
        config = cfg
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(cfg) {
            let url = URL(fileURLWithPath: configPath)
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: url, options: .atomic)
        }
    }

    // MARK: - Discovery

    private func discoverHiddenItems() -> [DiscoveredItem] {
        guard AXIsProcessTrusted() else { return [] }
        let notchRightX = rightEdgeOfNotch()
        let myPid = ProcessInfo.processInfo.processIdentifier
        var results: [DiscoveredItem] = []

        for app in NSWorkspace.shared.runningApplications {
            let pid = app.processIdentifier
            if pid == myPid { continue }
            if app.activationPolicy == .prohibited { continue }
            guard let name = app.localizedName, !name.isEmpty else { continue }
            let bundleId = app.bundleIdentifier ?? name
            if bundleId == "com.apple.controlcenter" ||
               bundleId == "com.apple.systemuiserver" ||
               bundleId.contains(".WebKit.") ||
               bundleId.lowercased().contains(".helper") ||
               bundleId.lowercased().contains(".renderer") { continue }

            let axApp = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(axApp, 0.15)
            var extrasRef: CFTypeRef?
            let err = AXUIElementCopyAttributeValue(axApp, kAXExtrasMenuBarAttribute as CFString, &extrasRef)
            guard err == .success, let extrasBar = extrasRef else { continue }

            var childrenRef: CFTypeRef?
            let cErr = AXUIElementCopyAttributeValue(extrasBar as! AXUIElement, kAXChildrenAttribute as CFString, &childrenRef)
            guard cErr == .success, let children = childrenRef as? [AXUIElement], !children.isEmpty else { continue }

            for (idx, child) in children.enumerated() {
                var posRef: CFTypeRef?
                var sizeRef: CFTypeRef?
                var pos = CGPoint.zero
                var size = CGSize.zero
                if AXUIElementCopyAttributeValue(child, kAXPositionAttribute as CFString, &posRef) == .success,
                   let pVal = posRef {
                    AXValueGetValue(pVal as! AXValue, .cgPoint, &pos)
                }
                if AXUIElementCopyAttributeValue(child, kAXSizeAttribute as CFString, &sizeRef) == .success,
                   let sVal = sizeRef {
                    AXValueGetValue(sVal as! AXValue, .cgSize, &size)
                }
                let rect = CGRect(origin: pos, size: size)
                let isZeroSize = (rect.width <= 1 || rect.height <= 1)
                let hidden = isZeroSize || (notchRightX > 0 ? rect.minX < notchRightX + 4 : rect.minX < 0)
                if !hidden { continue }

                let key = children.count > 1 ? "\(bundleId)#\(idx)" : bundleId
                let displayName = children.count > 1 ? "\(name) (\(idx + 1))" : name
                results.append(DiscoveredItem(
                    key: key,
                    bundleId: bundleId,
                    appName: displayName,
                    icon: resizedIcon(app.icon, size: 16),
                    pid: pid,
                    axElement: child,
                    frame: rect,
                    isHidden: true
                ))
            }
        }

        results.sort { $0.appName.localizedCaseInsensitiveCompare($1.appName) == .orderedAscending }
        return results
    }

    private func resizedIcon(_ icon: NSImage?, size: CGFloat = 16) -> NSImage? {
        guard let icon = icon else { return nil }
        let copy = icon.copy() as? NSImage ?? icon
        copy.size = NSSize(width: size, height: size)
        return copy
    }

    // MARK: - Menu Construction

    private var shortcutsURL: URL {
        URL(fileURLWithPath: configPath).deletingLastPathComponent().appendingPathComponent("shortcuts.json")
    }

    @objc private func openShortcut(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        DispatchQueue.main.async {
            NSWorkspace.shared.openApplication(at: url, configuration: .init()) { _, error in
                if let error { NSLog("Open failed: %@", error.localizedDescription) }
            }
        }
    }

    func menuWillOpen(_ menu: NSMenu) { pup.menu(true) }
    func menuDidClose(_ menu: NSMenu) { pup.menu(false) }

    private func configureDock(_ enabled: Bool) {
        guard NSApp.setActivationPolicy(enabled ? .regular : .accessory) else { return }
        pup.setDock(enabled)
        UserDefaults.standard.set(enabled, forKey: "ShowPupInDock")
    }

    @objc private func toggleDock() {
        let enabled = !dockEnabled
        DispatchQueue.main.async { self.configureDock(enabled) }
    }

    @objc private func greet() { pup.play("hello") }

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let m = NSMenu()
        m.addItem(withTitle:"和小狗打招呼", action:#selector(greet), keyEquivalent:"").target = self
        addCollapseAction(to:m)
        m.addItem(withTitle:"从 Dock 隐藏小狗", action:#selector(toggleDock), keyEquivalent:"").target = self
        return m
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        if !AXIsProcessTrusted() {
            // Without AX only offer ordinary app launches from the last known list.
            if let data = try? Data(contentsOf: shortcutsURL),
               let paths = try? JSONDecoder().decode([String].self, from: data) {
                var seen = Set<URL>()
                for path in paths {
                    guard let url = launchTarget(URL(fileURLWithPath: path)),
                          seen.insert(url).inserted, FileManager.default.fileExists(atPath: url.path) else { continue }
                    let display = FileManager.default.displayName(atPath: url.path)
                    let name = display.hasSuffix(".app") ? String(display.dropLast(4)) : display
                    let shortcut = NSMenuItem(title: name, action: #selector(openShortcut(_:)), keyEquivalent: "")
                    shortcut.target = self
                    shortcut.image = resizedIcon(NSWorkspace.shared.icon(forFile: url.path))
                    shortcut.representedObject = url
                    menu.addItem(shortcut)
                }
                if !seen.isEmpty { menu.addItem(.separator()) }
            }
            let warn = NSMenuItem(title: "授权辅助功能以自动识别和操作原图标", action: #selector(requestAccessibility), keyEquivalent: "")
            warn.target = self
            menu.addItem(warn)
        } else {
            let hiddenItems = discoverHiddenItems()
            let paths = hiddenItems.compactMap { NSRunningApplication(processIdentifier: $0.pid)?.bundleURL?.path }
            if !paths.isEmpty, let data = try? JSONEncoder().encode(paths) {
                try? data.write(to: shortcutsURL, options: .atomic)
            }
            if hiddenItems.isEmpty {
                let empty = NSMenuItem(title: "当前没有被隐藏的应用", action: nil, keyEquivalent: "")
                empty.isEnabled = false
                menu.addItem(empty)
            } else {
                for item in hiddenItems {
                    let mi = NSMenuItem(title: item.appName, action: #selector(triggerItem(_:)), keyEquivalent: "")
                    mi.target = self
                    mi.image = item.icon
                    mi.representedObject = item
                    menu.addItem(mi)
                }
            }
        }

        menu.addItem(.separator())

        addCollapseAction(to:menu)
        let dock = menu.addItem(withTitle:"在 Dock 显示小狗", action:#selector(toggleDock), keyEquivalent:"")
        dock.target = self
        dock.state = dockEnabled ? .on : .off

        let hint = NSMenuItem(title: AXIsProcessTrusted() ? "点击打开应用，按住 ⌥ 点击操作原图标" : "上次识别的应用，点击打开", action: nil, keyEquivalent: "")
        hint.isEnabled = false
        menu.addItem(hint)

        let tipItem = NSMenuItem(title: "展开后按住 ⌘ 拖动图标到小狗左右侧分组", action: nil, keyEquivalent: "")
        tipItem.isEnabled = false
        menu.addItem(tipItem)

        menu.addItem(.separator())

        let quit = NSMenuItem(title: "退出 NotchOverflow", action: #selector(quitApp), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
    }

    // MARK: - Actions

    @objc private func triggerItem(_ sender: NSMenuItem) {
        guard let item = sender.representedObject as? DiscoveredItem else { return }
        launchItem(item,option:NSEvent.modifierFlags.contains(.option))
    }

    private func launchItem(_ item:DiscoveredItem,option:Bool) {
        guard let owner = NSRunningApplication(processIdentifier: item.pid),
              (owner.bundleIdentifier ?? owner.localizedName) == item.bundleId else { return }
        guard !option,
              let target = launchTarget(owner.bundleURL) else {
            pressStatusItem(item)
            return
        }

        // Let the overflow menu close before sending the app its reopen event.
        DispatchQueue.main.async {
            let options = NSWorkspace.OpenConfiguration()
            options.activates = true
            options.createsNewApplicationInstance = false
            NSWorkspace.shared.openApplication(at: target, configuration: options) { _, error in
                if error != nil {
                    DispatchQueue.main.async { self.pressStatusItem(item) }
                }
            }
        }
    }

    private func pressStatusItem(_ item: DiscoveredItem) {
        if config.collapseLeft {
            recollapseWorkItem?.cancel()
            layoutGeneration += 1
            collapsePending = false
            let generation = layoutGeneration
            removeSpacer()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
                guard self?.layoutGeneration == generation else { return }
                self?.performPress(item)
                let work = DispatchWorkItem { [weak self] in
                    guard let self, self.layoutGeneration == generation, self.config.collapseLeft else { return }
                    self.requestCollapse(true)
                }
                self?.recollapseWorkItem = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 6.0, execute: work)
            }
        } else {
            performPress(item)
        }
    }

    private func performPress(_ item: DiscoveredItem) {
        let pressErr = AXUIElementPerformAction(item.axElement, kAXPressAction as CFString)
        if pressErr != .success {
            let showErr = AXUIElementPerformAction(item.axElement, kAXShowMenuAction as CFString)
            if showErr != .success {
                NSRunningApplication(processIdentifier: item.pid)?.activate()
            }
        }
    }

    private func addCollapseAction(to menu:NSMenu) {
        let collapsed = isCollapsed
        let item = menu.addItem(withTitle:collapsed ? "展开左侧图标" : "收起左侧图标",
                                action:#selector(changeCollapse(_:)), keyEquivalent:"")
        item.target = self
        item.tag = collapsed ? 0 : 1
    }

    @objc private func changeCollapse(_ item:NSMenuItem) {
        setCollapsed(item.tag == 1)
    }

    private func setCollapsed(_ target:Bool) {
        if target && (collapsePending || isCollapsed) { return }
        requestCollapse(target)
        pup.play(target ? "close" : "hello")
    }

    @objc private func requestAccessibility() {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(opts)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func quitApp() {
        NSApplication.shared.terminate(nil)
    }
}

@main
struct NotchOverflowMain {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
