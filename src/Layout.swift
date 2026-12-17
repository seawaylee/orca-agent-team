import AppKit

// 宠物的位置记成相对宿主右下角的偏移：dx = 宿主右边 − 宠物右边，dy = 宠物底边 − 宿主底边。
// 没拖过时落在宿主右下角；拖过的偏移可以为负（拖到 Orca 窗口外面），只按屏幕收边，保证始终够得着。
enum Layout {
    static func offset(host: NSRect, pet: NSRect) -> [Double] {
        [Double(host.maxX - pet.maxX), Double(pet.minY - host.minY)]
    }
    static func origin(host: NSRect, fromRight: Int, count: Int, offset: [Double], size: CGSize, screens: [NSRect]) -> NSPoint {
        if offset.count == 2 {
            let point = NSPoint(x: host.maxX - size.width - offset[0], y: host.minY + offset[1])
            return settle(NSRect(origin: point, size: size), screens)
        }
        // Wrap undragged pets in narrow windows. Only tighten spacing if both dimensions are short.
        let capacity = min(count, max(1, Int(host.width / size.width)))
        let rows = (count + capacity - 1) / capacity
        let fits = CGFloat(rows) * size.height + 64 <= host.height
        let columns = fits ? capacity : count
        let span = max(0, host.width - size.width)
        let step = min(size.width, span / CGFloat(max(1, columns - 1)))
        let right = min(46, span - CGFloat(columns - 1) * step)
        let bottom = max(26, min(116, host.height - CGFloat(fits ? rows : 1) * size.height - 38))
        let point = NSPoint(x: host.maxX - size.width - right - CGFloat(fromRight % columns) * step,
                            y: host.minY + bottom + CGFloat(fromRight / columns) * size.height)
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
