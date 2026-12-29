import Foundation
import CoreGraphics

@main
struct CollapseLayoutTests {
    static func main() {
        typealias Sample = CollapseLayout.Sample
        typealias Step = CollapseLayout.Step
        let base = Sample(screen:CGRect(x:0,y:0,width:1800,height:1169),notchRight:1012,
                          trigger:CGRect(x:1158,y:1130,width:44,height:39),
                          spacer:CGRect(x:1141,y:1130,width:17,height:39))
        precondition(base.distance == 642)
        var left = base
        left.trigger.origin.x = -9000
        var notch = base
        notch.trigger.origin.x = 996
        var wrong = base
        wrong.spacer?.origin.x = 1202
        var distant = base
        distant.spacer?.origin.x = 1024
        var unset = base
        unset.spacer = .zero
        var external = base
        external.screen.origin.x = -1800
        external.notchRight = nil
        external.trigger.origin.x -= 1800
        external.spacer?.origin.x -= 1800
        precondition(external.distance == 642)
        func run(_ name:String, _ input:[Sample?], _ expected:[Step]){
            var layout=CollapseLayout()
            var actual=[Step]()
            for sample in input {
                let step=layout.read(sample)
                if step != .wait {actual.append(step)}
                if step == .commit || step == .retry {break}
            }
            precondition(actual==expected, "\(name) \(actual)")
            print("PASS",name,actual)
        }
        let stable=[Sample?](repeating:base,count:20)
        let before=Array(stable.prefix(6))
        let ok:[Step]=[.insert,.expand,.commit]
        run("normal",stable,ok)
        run("startup",[nil,nil,notch]+stable,ok)
        run("status item still moving at 80ms",[base,base,unset,wrong,nil]+stable,ok)
        run("temporary offscreen at 120ms",before+[left,left,notch,notch,nil]+stable,ok)
        run("persistent notch obstruction",before+Array(repeating:notch,count:15),[.insert,.expand,.retry])
        run("wrong side",[base,base]+Array(repeating:wrong,count:15),[.insert,.retry])
        run("another item between",[base,base]+Array(repeating:distant,count:15),[.insert,.retry])
        run("trigger not ready",Array(repeating:nil,count:15),[.retry])
        run("second screen",Array(repeating:external,count:20),ok)
    }
}
