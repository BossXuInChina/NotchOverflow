import Cocoa

struct PupPose: Equatable {
    var x = 0.0, y = 0.0, eyes = 1.0, nose = 1.0
    static func frame(_ motion: String, _ t: Double) -> PupPose {
        func pulse(_ center: Double, _ radius: Double) -> Double {
            let u = min(1,abs(t-center)/radius)
            return (1+cos(.pi*u))/2
        }
        switch motion {
        case "hello":
            return PupPose(y: 83*pulse(0.30,0.19)-24*pulse(0.10,0.10)-10*pulse(0.51,0.11),
                           eyes: 1-0.83*pulse(0.10,0.09), nose: 1+0.22*(pulse(0.30,0.09)+pulse(0.46,0.08)))
        case "wake": return PupPose(eyes: 1-0.88*(pulse(0.10,0.10)+pulse(0.34,0.10)))
        case "close": return PupPose(y:-25*pulse(0.17,0.17), eyes:1-0.87*pulse(0.17,0.17))
        default: return PupPose(eyes:1-0.88*pulse(0.10,0.10))
        }
    }

    func image(bar: Bool) -> NSImage {
        let side: CGFloat = bar ? 19 : 128
        let result = NSImage(size:NSSize(width:side,height:side), flipped:true) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.saveGState()
            defer { context.restoreGState() }
            let scale = rect.width / (bar ? 892 : 1024)
            context.translateBy(x:rect.midX, y:rect.midY)
            context.scaleBy(x:scale,y:scale)
            context.translateBy(x:-512,y:-512)
            let p = NSBezierPath()
            func line(_ x:Double,_ y:Double) { p.line(to: CGPoint(x:x,y:y)) }
            func curve(_ a:Double,_ b:Double,_ c:Double,_ d:Double,_ x:Double,_ y:Double) {
                p.curve(to:CGPoint(x:x,y:y),controlPoint1:CGPoint(x:a,y:b),controlPoint2:CGPoint(x:c,y:d))
            }
            p.move(to:CGPoint(x:310,y:100))
            line(332,100); curve(372,100,350,192,421,192); line(603,192)
            curve(674,192,652,100,692,100); line(714,100)
            curve(866,100,924,158,924,310); line(924,714)
            curve(924,866,866,924,714,924); line(310,924)
            curve(158,924,100,866,100,714); line(100,310)
            curve(100,158,158,100,310,100); p.close()
            if bar {
                NSColor.black.setStroke(); p.lineWidth = 59; p.stroke()
            } else {
                NSColor.white.setFill(); p.fill()
            }
            NSColor.black.setFill()
            func dot(_ cx:Double, _ cy:Double, _ r:Double, _ aspect:Double) {
                let h = max(bar ? 23 : 8,r*aspect)
                NSBezierPath(ovalIn: CGRect(x:cx+x-r,y:cy-y-h,width:r*2,height:h*2)).fill()
            }
            for cx in [332.0,692.0] { dot(cx,bar ? 460 : 506,bar ? 75 : 65,eyes) }
            dot(512,bar ? 625 : 616,(bar ? 60 : 51)*nose,1)
            return true
        }
        result.isTemplate = bar
        return result
    }
}

final class PupAnimator: NSObject {
    weak var button: NSStatusBarButton?
    private var tileView: NSImageView?
    private var timer: Timer?
    private var pose = PupPose()
    private var look = CGPoint.zero
    private var action = ""
    private var start = 0.0
    private var blinkAt = 0.0
    private var hovering = false
    private var menuOpen = false
    private var asleep = false
    private var now: Double { ProcessInfo.processInfo.systemUptime }
    private var reduced: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    func attach(_ view: NSStatusBarButton) {
        button = view
        view.addTrackingArea(NSTrackingArea(rect:.zero,options:[.activeAlways,.inVisibleRect,.mouseEnteredAndExited,.mouseMoved],owner:self,userInfo:nil))
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didWakeNotification,NSWorkspace.screensDidWakeNotification] {
            center.addObserver(self,selector:#selector(wake),name:name,object:nil)
        }
        center.addObserver(self,selector:#selector(refresh),name:NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,object:nil)
        blinkAt = now + 4
        draw()
        tick()
    }

    func setDock(_ enabled: Bool) {
        let tile = NSApp.dockTile
        if enabled {
            let view = NSImageView(frame:CGRect(origin:.zero,size:tile.size))
            view.imageScaling = .scaleProportionallyUpOrDown
            tileView = view
        } else { tileView = nil }
        tile.contentView = tileView
        draw()
    }
    private func draw() {
        button?.image = pose.image(bar:true)
        if let view = tileView {
            view.image = pose.image(bar:false)
            NSApp.dockTile.display()
        }
    }
    @objc private func refresh() { tick() }
    @objc private func wake() { play("wake") }
    func play(_ name:String) {
        action = name
        start = now
        blinkAt = start + Double.random(in:5...11)
        tick()
    }
    func menu(_ open:Bool) {
        menuOpen = open
        hovering = false
        look = .zero
        play(open ? "hello" : "close")
    }
    @objc func mouseEntered(with event:NSEvent) { mouseMoved(with:event) }
    @objc func mouseMoved(with event:NSEvent) {
        guard !menuOpen, let b = button else { return }
        let p = b.convert(event.locationInWindow,from:nil)
        hovering = true
        look = CGPoint(x:(p.x-b.bounds.midX)*4,y:(p.y-b.bounds.midY)*3*(b.isFlipped ? -1 : 1))
        if action.isEmpty { tick() }
    }
    @objc func mouseExited(with event:NSEvent) {
        hovering = false
        look = .zero
        tick()
    }
    private func tick() {
        timer?.invalidate()
        if reduced {
            action = ""
            if pose != PupPose() { pose = PupPose(); draw() }
            return
        }
        let time = now
        if !action.isEmpty && time-start >= 0.63 { action = "" }
        let idle = !hovering && !menuOpen && action.isEmpty &&
            CGEventSource.secondsSinceLastEventType(.combinedSessionState,eventType:CGEventType(rawValue:UInt32.max)!) > 120
        if asleep && !idle && action.isEmpty { blinkAt = time+5 }
        asleep = idle
        if time >= blinkAt && !idle && !menuOpen {
            action = "blink"; start = time; blinkAt = time+Double.random(in:5...11)
        }
        var next = PupPose.frame(action,time-start)
        if action.isEmpty { next = idle ? PupPose(y:-22,eyes:0.14) : PupPose() }
        next.x += look.x
        next.y += look.y
        if next != pose { pose = next; draw() }
        // Common modes keep the reaction running during menu tracking.
        let delay = !action.isEmpty ? 1.0/30 : idle ? 1 : menuOpen ? 2 : max(0.05,min(5,blinkAt-time))
        let t = Timer(timeInterval:delay,repeats:false) { [weak self] _ in self?.tick() }
        t.fireDate = Date(timeIntervalSinceNow:delay)
        timer = t
        RunLoop.main.add(t,forMode:.common)
    }
}
