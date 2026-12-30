import Cocoa
import WebKit

// Drive the bundled menu without displaying a window or accessing other apps.
final class MenuTests: NSObject, WKNavigationDelegate {
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        webView.evaluateJavaScript("""
        (() => {
          const controls = document.getElementById('controls')
          const outline = document.getElementById('outline')
          const fill = () => getComputedStyle(outline).fill
          const click = id => document.getElementById(id).click()
          function check(active, background) {
            // An invisible WKWebView may suspend the animation clock.
            controls.getAnimations().forEach(animation => animation.finish())
            const style = getComputedStyle(controls)
            if (Math.abs(Number(style.opacity) - (active ? 0.52 : 1)) > 0.001 ||
                style.filter !== (active ? 'blur(4px)' : 'none') ||
                fill() !== background) throw Error('Unexpected menu appearance')
            for (const id of ['park', 'pet', 'toy', 'plate']) {
              const node = document.getElementById(id)
              if (controls.contains(node) || getComputedStyle(node).opacity !== '1')
                throw Error('Dimmed artwork: ' + id)
            }
          }
          const actions = []
          send = action => actions.push(action)
          for (const collapsed of [false, false, true, true, false]) {
            presentMenu({session:'test', apps:[], collapsed})
            click('more')
            const title = document.querySelector('#collapse span').textContent
            click('collapse')
            if (title !== (collapsed ? '展开左侧图标' : '收起左侧图标') ||
                actions.pop() !== (collapsed ? 'expand' : 'collapse'))
              throw Error('Action disagrees with label')
          }
          for (const solid of [false, true]) {
            presentMenu({session:'test', apps:[], solid, collapsed:true, dock:false, trusted:false})
            const initial = fill()
            check(false, initial)
            click('more')
            if (document.querySelector('#collapse span').textContent !== '展开左侧图标')
              throw Error('Unexpected collapse state')
            click('fetch')
            check(true, initial)
            restartPup()
            check(false, initial)
            click('more')
            click('walk')
            check(false, initial)
            click('more')
            click('fetch')
            check(true, initial)
            pauseMenu()
            check(false, initial)
          }
          return true
        })()
        """) { result, error in
            guard result as? Bool == true, error == nil else {
                print("FAIL", error as Any)
                exit(1)
            }
            print("PASS menu controls, fetch, reset, walk and reduced transparency")
            exit(0)
        }
    }
}

@main
struct RunMenuTests {
    static func main() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let tests = MenuTests()
        let view = WKWebView(frame: NSRect(x: 0, y: 0, width: 352, height: 472))
        view.navigationDelegate = tests
        view.loadHTMLString(try String(contentsOfFile: "BoneMenu.html", encoding: .utf8), baseURL: nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) {
            print("FAIL menu timed out")
            exit(1)
        }
        withExtendedLifetime((tests, view)) { app.run() }
    }
}
