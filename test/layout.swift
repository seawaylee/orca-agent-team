import AppKit

// 宠物能停在 Orca 窗口外面，但始终完整落在一块屏里；没拖过的默认落点与以前一致。
@main
enum LayoutCheck {
    static func main() {
        let size = CGSize(width: 104, height: 136)
        let main = NSRect(x: 0, y: 25, width: 1512, height: 900)        // 内置屏，顶部让给菜单栏
        let side = NSRect(x: 1512, y: -300, width: 1080, height: 1600)  // 右边外接屏，比内置屏更靠下
        let host = NSRect(x: 200, y: 300, width: 900, height: 600)      // Orca 窗口
        let screens = [main, side]
        func lands(_ name: String, _ fromRight: Int, _ offset: [Double], _ want: NSPoint,
                   screens: [NSRect] = screens, host: NSRect = host, count: Int = 5) {
            let got = Layout.origin(host: host, fromRight: fromRight, count: count, offset: offset, size: size, screens: screens)
            precondition(got == want, "\(name): got \(got), want \(want)")
        }
        // 没拖过：仍是宿主右下角那一排。
        lands("默认单只", 0, [46, 116], NSPoint(x: 950, y: 416), count: 1)
        lands("Claude Code 位置不变", 0, [], NSPoint(x: 950, y: 416))
        lands("Codex 位置不变", 3, [], NSPoint(x: 638, y: 416))
        lands("DSH 排最左", 4, [], NSPoint(x: 534, y: 416))
        let narrow = NSRect(x: 200, y: 300, width: 450, height: 400)
        lands("窄窗右下", 0, [], NSPoint(x: 512, y: 390), host: narrow)
        lands("窄窗左下", 3, [], NSPoint(x: 200, y: 390), host: narrow)
        lands("窄窗换行", 4, [], NSPoint(x: 512, y: 526), host: narrow)
        lands("窄窗保留手动位置", 4, [-100, 40], NSPoint(x: 646, y: 340), host: narrow)
        let short = NSRect(x: 200, y: 300, width: 440, height: 250)
        lands("矮窗压缩间距", 4, [], NSPoint(x: 200, y: 376), host: short)
        // 拖出 Orca 窗口：偏移为负，原样落在外面。
        let right = NSRect(x: 1010, y: 400, width: 104, height: 136)
        lands("拖到窗口右侧", 0, Layout.offset(host: host, pet: right), NSPoint(x: 1010, y: 400))
        let below = NSRect(x: 600, y: 200, width: 104, height: 136)
        lands("拖到窗口下方", 0, Layout.offset(host: host, pet: below), NSPoint(x: 600, y: 200))
        let corner = NSRect(x: 60, y: 700, width: 104, height: 136)
        lands("拖到窗口左上外", 0, Layout.offset(host: host, pet: corner), NSPoint(x: 60, y: 700))
        // 跨到外接屏。
        lands("外接屏上", 0, [-1004, 200], NSPoint(x: 2000, y: 500))
        lands("外接屏右缘外收回", 0, [-1554, 200], NSPoint(x: 2488, y: 500))
        // 掉出屏幕的部分收回屏内。
        lands("跨出右边缘", 0, [-504, 100], NSPoint(x: 1512, y: 400))
        lands("拖到屏幕下方", 0, [396, -340], NSPoint(x: 600, y: 25))
        lands("拖到菜单栏里", 0, [396, 580], NSPoint(x: 600, y: 789))
        lands("两屏都不挨着取近的", 0, [-454, 550], NSPoint(x: 896, y: 664),
              screens: [NSRect(x: 0, y: 0, width: 1000, height: 800), NSRect(x: 1300, y: 1000, width: 1000, height: 800)],
              host: NSRect(x: 200, y: 300, width: 500, height: 400))
        lands("不知道屏幕时不收边", 0, [-14, 100], NSPoint(x: 1010, y: 400), screens: [])
        // Orca 窗口挪到屏幕边以后，外面的落点暂时收回屏内；窗口挪回去还在原处。
        let edge = NSRect(x: 700, y: 300, width: 812, height: 600)
        lands("宿主贴屏幕右边", 0, [-14, 100], NSPoint(x: 1408, y: 400), host: edge)
        // 宿主比屏幕列表全变了也一样：先按偏移算，再收边。
        precondition(Layout.room(NSRect(x: 1700, y: 500, width: 20, height: 20), screens) == side)
        precondition(Layout.room(NSRect(x: 300, y: 500, width: 20, height: 20), screens) == main)
        // 任意落点：松手后记下的偏移再放回去还是原处；收过边的不会再伸出一块屏。
        var settled = 0
        for x in stride(from: -300.0, through: 2600.0, by: 37.0) {
            for y in stride(from: -400.0, through: 1200.0, by: 53.0) {
                let dropped = NSRect(x: x, y: y, width: 104, height: 136)
                let at = NSPoint(x: x, y: y)
                let shown = Layout.origin(host: host, fromRight: 4, count: 5, offset: Layout.offset(host: host, pet: dropped), size: size, screens: screens)
                let whole = screens.filter {$0.contains(dropped)}
                if whole.count == 1 {precondition(shown == at, "moved in screen: \(dropped) -> \(shown)")}
                else {
                    settled += 1
                    precondition(screens.contains {$0.contains(NSRect(origin: shown, size: size))}, "off screen: \(dropped) -> \(shown)")
                }
            }
        }
        print("layout: OK, \(settled) placements pulled back onto a screen")
    }
}
