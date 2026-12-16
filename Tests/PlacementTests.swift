#if PLACEMENT_TESTS
import Foundation
@main struct PlacementTests {
    static func main() {
        let a = CGRect(x: 0, y: 65, width: 1440, height: 808)
        let left = CGRect(x: -2560, y: -270, width: 2560, height: 1400)
        let above = CGRect(x: 280, y: 920, width: 1080, height: 1920)
        let small = CGRect(x: 740, y: -960, width: 520, height: 920)
        var count = 0
        for screen in [a, left, above, small] {
            let initial = CaptionPlacement.frame(in:screen, around:nil,height:161.2)
            precondition(initial.height == 162 && initial.midX == screen.midX)
            let expanded = CaptionPlacement.frame(in: screen, around: initial, height: 320)
            precondition(initial.minY == expanded.minY && expanded.height == 320)
            for x in stride(from: -3800, to: 3600, by: 400) {
                for y in stride(from: -1280, to: 3180, by: 360) {
                    for h: CGFloat in [0, 48, 65.1, 217.8, 502, 3000] {
                        let next = CaptionPlacement.frame(in:screen, around:CGRect(x:x, y:y, width:950, height:180), height:h)
                        precondition(screen.contains(next))
                        precondition(next.width <= 920 && next.height >= 48)
                        precondition(CaptionPlacement.frame(in:screen, around: next, height:h) == next)
                        count += 1
                    }
                }
            }
        }
        print("CaptionPlacement tests passed, \(count) combinations")
    }
}
#endif
