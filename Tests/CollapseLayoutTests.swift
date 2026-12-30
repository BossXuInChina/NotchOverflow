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
        var shifted = base
        shifted.trigger.origin.x += 38
        precondition(shifted.placementDistances(saved:642) == [643,605,626])
        precondition(base.placementDistances(saved:642) == [643,664])
        precondition(base.placementDistances(saved:0) == [643,664])
        print("PASS saved order after neighboring items resize")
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
        let before = [Sample?](repeating:base,count:6)
        var wide = base
        wide.spacer = CGRect(x:-3844,y:1130,width:5002,height:39)
        let after = [Sample?](repeating:wide,count:14)
        let stable = before + after
        let ok:[Step]=[.insert,.expand,.commit]
        run("normal",stable,ok)
        run("startup",[nil,nil,notch]+stable,ok)
        run("status item still moving at 80ms",[base,base,unset,wrong,nil]+stable,ok)
        run("temporary offscreen at 120ms",before+[left,left,notch,notch,nil]+after,ok)
        run("persistent notch obstruction",before+Array(repeating:notch,count:15),[.insert,.expand,.retry])
        run("wrong side",[base,base]+Array(repeating:wrong,count:15),[.insert,.retry])
        run("another item between",[base,base]+Array(repeating:distant,count:15),[.insert,.retry])
        run("trigger not ready",Array(repeating:nil,count:15),[.retry])
        var externalWide = wide
        externalWide.screen = external.screen
        externalWide.notchRight = nil
        externalWide.trigger = external.trigger
        externalWide.spacer?.origin.x -= 1800
        run("second screen",Array(repeating:external,count:6)+Array(repeating:externalWide,count:14),ok)
        let retry: [Step] = [.insert,.expand,.retry]
        run("spacer stayed narrow",Array(repeating:base,count:20),retry)
        run("spacer disappeared",before+Array(repeating:unset,count:14),retry)
        var misplaced = wide
        misplaced.spacer?.origin.x -= 44
        run("icon slipped between spacer and dog",before+Array(repeating:misplaced,count:14),retry)
        run("slow spacer",before+Array(repeating:base,count:9)+after,ok)
    }
}
