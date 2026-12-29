import Cocoa
import WebKit
import SwiftUI

// Same 360 x 440 coordinate system as the SVG and collision boundary.
struct BoneShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        func line(_ x:CGFloat,_ y:CGFloat){p.addLine(to:.init(x:x,y:y))}
        func cubic(_ a:CGFloat,_ b:CGFloat,_ c:CGFloat,_ d:CGFloat,_ x:CGFloat,_ y:CGFloat){
            p.addCurve(to:.init(x:x,y:y),control1:.init(x:a,y:b),control2:.init(x:c,y:d))
        }
        func quad(_ a:CGFloat,_ b:CGFloat,_ x:CGFloat,_ y:CGFloat){
            p.addQuadCurve(to:.init(x:x,y:y),control:.init(x:a,y:b))
        }
        p.move(to:.init(x:180,y:33))
        cubic(148,33,145,1,86,1)
        cubic(14,1,-20,58,24,105)
        quad(45,124,45,149)
        line(45,291)
        quad(45,316,24,335)
        cubic(-20,382,14,439,86,439)
        cubic(145,439,148,407,180,407)
        cubic(212,407,215,439,274,439)
        cubic(346,439,380,382,336,335)
        quad(315,316,315,291)
        line(315,149)
        quad(315,124,336,105)
        cubic(380,58,346,1,274,1)
        cubic(215,1,212,33,180,33)
        p.closeSubpath()
        return p.applying(CGAffineTransform(translationX:rect.minX,y:rect.minY)
            .scaledBy(x:rect.width/360,y:rect.height/440))
    }
}

final class BoneBackdrop: NSView {
    private let blur = NSVisualEffectView()
    override init(frame:NSRect) {
        super.init(frame:frame)
        appearance = NSAppearance(named:.aqua)
        blur.material = .popover
        blur.blendingMode = .behindWindow
        blur.state = .active
        addSubview(blur)
        if #available(macOS 26.0, *) {
            blur.alphaValue = 0.86
            // The frosted backdrop provides text contrast. The clear layer lenses its edge.
            let glass = NSHostingView(rootView: Color.clear
                .glassEffect(.clear, in: BoneShape())
                .environment(\.colorScheme, .light)
                .allowsHitTesting(false))
            glass.sizingOptions = []
            addSubview(glass)
        }
    }
    required init?(coder:NSCoder){fatalError("Programmatic view")}
    func fit(_ frame:NSRect) {
        self.frame = frame
        for layer in subviews { layer.frame = bounds }
        let size = frame.size
        if blur.maskImage?.size != size {
            blur.maskImage = NSImage(size:size,flipped:true) { rect in
                guard let cg = NSGraphicsContext.current?.cgContext else {return false}
                cg.setFillColor(NSColor.black.cgColor)
                cg.addPath(BoneShape().path(in:rect).cgPath)
                cg.fillPath()
                return true
            }
        }
    }
}


// Keep the system status button and the Dock native. Only the local menu is web content.
final class BoneWindow: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

final class MenuWebView: WKWebView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func rightMouseDown(with event: NSEvent) {}
}

final class BonePanel: NSObject, WKNavigationDelegate, WKScriptMessageHandler, NSWindowDelegate {
    private let backdrop = BoneBackdrop(frame:.zero)
    let window: BoneWindow
    let view: MenuWebView
    var onAction: ((String,Int,Bool)->Void)?
    var onDismiss: (()->Void)?
    var onError: (()->Void)?
    private var ready = false
    private var session = ""
    private var payload: [String:Any] = [:]
    private var monitors: [Any] = []
    private var timeout: DispatchWorkItem?
    private weak var anchor: NSStatusBarButton?
    var showing: Bool { !session.isEmpty }

    override init() {
        let rect = NSRect(x:0,y:0,width:352,height:472)
        window = BoneWindow(contentRect:rect, styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        view = MenuWebView(frame:rect,configuration:config)
        super.init()
        window.title = "NotchOverflow"
        window.backgroundColor = .clear
        window.isOpaque = false
        window.hasShadow = false
        window.level = .popUpMenu
        window.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.transient,.ignoresCycle]
        window.hidesOnDeactivate = false
        window.isReleasedWhenClosed = false
        window.delegate = self
        view.setValue(false,forKey:"drawsBackground")
        view.underPageBackgroundColor = .clear
        view.navigationDelegate = self
        window.animationBehavior = .none
        let root = NSView(frame:rect)
        root.addSubview(backdrop)
        root.addSubview(view)
        window.contentView = root
        config.userContentController.add(self,name:"pup")
        NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(spaceChanged),name:NSWorkspace.activeSpaceDidChangeNotification,object:nil)
    }

    @objc private func spaceChanged() { dismiss() }

    func load() {
        guard let file = Bundle.main.url(forResource:"BoneMenu",withExtension:"html"),
              let html = try? String(contentsOf:file,encoding:.utf8) else { fail(); return }
        view.loadHTMLString(html,baseURL:nil)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        ready = true
        if showing { populate() }
    }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        ready = false
        if showing { fail() }
    }
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy)->Void) {
        decisionHandler(action.request.url?.absoluteString == "about:blank" ? .allow : .cancel)
    }

    static func icon(_ image: NSImage?) -> String {
        guard let image,let bitmap=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:56,pixelsHigh:56,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:32) else {return ""}
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current=NSGraphicsContext(bitmapImageRep:bitmap)
        NSGraphicsContext.current?.imageInterpolation = .high
        image.draw(in:NSRect(x:0,y:0,width:56,height:56))
        NSGraphicsContext.restoreGraphicsState()
        return "data:image/png;base64," + (bitmap.representation(using:.png,properties:[:])?.base64EncodedString() ?? "")
    }

    func present(from button:NSStatusBarButton, apps:[NSMenuItem], collapsed:Bool, dock:Bool, trusted:Bool) {
        if motion != nil { finishClosing() }
        anchor = button
        session = UUID().uuidString
        let rows = apps.map { ["title":$0.title,"icon":Self.icon($0.image)] }
        payload = ["solid":NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency,"session":session,"apps":rows,"collapsed":collapsed,"dock":dock,"trusted":trusted]
        let job = DispatchWorkItem { [weak self] in self?.fail() }
        timeout = job
        DispatchQueue.main.asyncAfter(deadline:.now()+3, execute:job)
        let mask: NSEvent.EventTypeMask = [.leftMouseDown,.rightMouseDown,.otherMouseDown]
        if let m = NSEvent.addGlobalMonitorForEvents(matching:mask, handler:{ [weak self] _ in self?.dismiss() }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching:mask, handler:{ [weak self] event in
            if event.window !== self?.window && event.window !== self?.anchor?.window { self?.dismiss() }
            return event
        }) { monitors.append(m) }
        if ready { populate() } else { load() }
    }

    private func populate() {
        let id = session
        view.callAsyncJavaScript("""
        window.presentMenu(data)
        const r = document.getElementById('plate').getBoundingClientRect()
        return [r.left,r.top,r.width,r.height]
        """, arguments:["data":payload],in:nil,in:.page) { [weak self] result in
            guard let self, self.session == id, self.showing else {return}
            guard case .success(let value) = result, let rect=value as? [Double],rect.count==4,
                  let anchor = self.anchor?.window, let screen = anchor.screen else {self.fail();return}
            self.timeout?.cancel()
            let size = self.window.frame.size
            let x = max(screen.frame.minX,min(screen.frame.maxX-size.width,anchor.frame.midX-size.width/2))
            self.backdrop.fit(NSRect(x:rect[0],y:size.height-rect[1]-rect[3],width:rect[2],height:rect[3]))
            self.backdrop.isHidden = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
            self.destination = NSPoint(x:round(x),y:round(max(screen.frame.minY,anchor.frame.minY-size.height)))
            let offset:CGFloat = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 18
            self.window.setFrameOrigin(NSPoint(x:self.destination.x,y:self.destination.y+offset))
            self.window.ignoresMouseEvents = false
            self.window.alphaValue = 0
            self.view.evaluateJavaScript("window.revealRows()")
            self.transition(open:true)
            self.window.makeKeyAndOrderFront(nil)
            self.window.makeFirstResponder(self.view)
        }
    }

    // Move the entire window so the glass, dog and clickable rows stay registered.
    private var motion: Timer?
    private var destination = NSPoint.zero
    private func transition(open:Bool) {
        motion?.invalidate()
        let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let start = CACurrentMediaTime()
        let duration = reduced ? 0.08 : (open ? 0.23 : 0.145)
        let origin = window.frame.origin
        let initialAlpha = window.alphaValue
        let endY = destination.y + (open || reduced ? 0 : 12)
        let timer = Timer(timeInterval:1/90.0,repeats:true) { [weak self] t in
            guard let self else { t.invalidate(); return }
            let u = min(1,(CACurrentMediaTime()-start)/duration)
            let f = open ? (1-pow(1-u,4)) : u*u
            let opacity = open ? (1-pow(1-u,3)) : u*(2-u)
            self.window.alphaValue = initialAlpha + ((open ? 1 : 0)-initialAlpha)*opacity
            if !reduced {
                self.window.setFrameOrigin(NSPoint(x:origin.x,y:origin.y+(endY-origin.y)*f))
            }
            if u >= 1 {
                t.invalidate()
                self.motion = nil
                if !open { self.finishClosing() }
            }
        }
        motion = timer
        RunLoop.main.add(timer,forMode:.common)
    }

    private func finishClosing() {
        motion?.invalidate()
        motion = nil
        window.orderOut(nil)
        if ready { view.evaluateJavaScript("window.pauseMenu()") }
    }

    private func fail() {
        guard showing else { return }
        ready=false
        dismiss()
        onError?()
    }

    func dismiss() {
        guard showing else {return}
        session = ""
        payload = [:]
        monitors.forEach { NSEvent.removeMonitor($0) }
        monitors.removeAll()
        timeout?.cancel()
        window.ignoresMouseEvents = true
        if window.isVisible && ready { transition(open:false) }
        else { finishClosing() }
        onDismiss?()
    }

    func windowDidResignKey(_ notification: Notification) {
        // A second click on the trigger is handled by the button action.
        if let frame = anchor?.window?.frame, frame.contains(NSEvent.mouseLocation) { return }
        dismiss()
    }

    func userContentController(_ controller:WKUserContentController,didReceive message:WKScriptMessage) {
        guard showing, message.frameInfo.isMainFrame, message.webView === view,
              let data=message.body as? [String:Any], data["session"] as? String == session,
              let name=data["action"] as? String else {return}
        let index = data["index"] as? Int ?? -1
        let option = data["option"] as? Bool ?? false
        dismiss()
        onAction?(name,index,option)
    }
}
