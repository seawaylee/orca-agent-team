import AppKit

// 宠物的位置记成相对宿主右下角的偏移：dx = 宿主右边 − 宠物右边，dy = 宠物底边 − 宿主底边。
// 没拖过时落在宿主右下角；拖过的偏移可以为负（拖到 Orca 窗口外面），只按屏幕收边，保证始终够得着。
enum Layout {
    static func offset(host: NSRect, pet: NSRect) -> [Double] {
        [Double(host.maxX - pet.maxX), Double(pet.minY - host.minY)]
    }
    static func origin(host: NSRect, slot: Int, offset: [Double], size: CGSize, screens: [NSRect]) -> NSPoint {
        let moved = offset.count == 2
        let step = min(size.width, (host.width - size.width) / 3)
        let dx = moved ? CGFloat(offset[0]) : min(46, host.width - size.width - 3 * step) + CGFloat(3 - slot) * step
        var point = NSPoint(x: host.maxX - size.width - dx, y: host.minY + (moved ? CGFloat(offset[1]) : 116))
        if !moved {
            point.x = max(host.minX, min(host.maxX - size.width, point.x))
            point.y = max(host.minY + 26, min(host.maxY - size.height - 38, point.y))
        }
        return settle(NSRect(origin: point, size: size), screens)
    }
    // 夹进重叠最多（都不重叠时离得最近）的那块屏的可用区域，宠物不会被拖丢。
    static func settle(_ pet: NSRect, _ screens: [NSRect]) -> NSPoint {
        guard let room = room(pet, screens) else {return pet.origin}
        return NSPoint(x: min(max(pet.minX, room.minX), room.maxX - pet.width),
                       y: min(max(pet.minY, room.minY), room.maxY - pet.height))
    }
    static func room(_ rect: NSRect, _ screens: [NSRect]) -> NSRect? {
        var best: (room: NSRect, score: CGFloat)?
        for screen in screens {
            let hit = screen.intersection(rect)
            let score = hit.isNull ? -pow(screen.midX - rect.midX, 2) - pow(screen.midY - rect.midY, 2) : hit.width * hit.height
            if score > (best?.score ?? -.infinity) {best = (screen, score)}
        }
        return best?.room
    }
    static var screens: [NSRect] {NSScreen.screens.map(\.visibleFrame)}
}
