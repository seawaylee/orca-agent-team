import Cocoa

// A short-lived, nonactivating speech bubble. Anchor it on the side with room,
// independent of any saved position, even on screens above the main display.
final class Bubble: NSView {
    private var caption = ""
    private var detail = ""
    private var accent = 0xffffff
    private var target: String?
    private var pressed: String?
    private var left = true
    private let panel: NSPanel
    private var until:TimeInterval = 0
    var over: Bool {panel.isVisible && panel.frame.contains(NSEvent.mouseLocation)}
    var showing: Bool {panel.isVisible}
    var owner: Int?
    override var isFlipped: Bool {true}
    override func acceptsFirstMouse(for event:NSEvent?) -> Bool {true}
    init() {
        let bounds = NSRect(x:0,y:0,width:235,height:66)
        panel = floatingPanel(bounds)
        super.init(frame:bounds)
        panel.contentView=self
        panel.hasShadow=true
        panel.level=NSWindow.Level(rawValue:NSWindow.Level.floating.rawValue+1)
    }
    required init?(coder:NSCoder) {fatalError()}
    func show(_ title:String, _ body:String, pet:Pet, color:Int,
              action:String?, seconds:TimeInterval, force:Bool=false) {
        guard let frame=pet.window?.frame, visible, force || !over else {return}
        // 宠物在宿主里时气泡留在宿主内；拖到宿主外面以后改按它所在的那块屏收边。
        let limit = host.contains(frame) ? host : Layout.room(frame, Layout.screens) ?? host
        let leftRoom=frame.minX-limit.minX
        let rightRoom=limit.maxX-frame.maxX
        left = leftRoom>=bounds.width || leftRoom>rightRoom
        let side=left ? frame.minX-bounds.width+7 : frame.maxX-7
        let x=min(max(side,limit.minX+3),limit.maxX-bounds.width-3)
        let y=min(max(frame.maxY-74,limit.minY+30),limit.maxY-bounds.height-10)
        owner=pet.slot
        caption=title; detail=body; accent=color; target=action
        until=ProcessInfo.processInfo.systemUptime+seconds
        panel.setFrameOrigin(NSPoint(x:x,y:y))
        panel.orderFrontRegardless()
        needsDisplay=true
    }
    func expire(_ now:TimeInterval) {
        if showing && now>=until && !over && pressed==nil {hide()}
    }
    func hide() {
        if showing {panel.orderOut(nil)}
        owner=nil;pressed=nil;target=nil
    }
    override func mouseDown(with event:NSEvent) {pressed=target}
    override func mouseUp(with event:NSEvent) {
        if let key=pressed, key==target, over {emit("open "+key)}
        hide()
    }
    override func draw(_ dirtyRect:NSRect) {
        NSColor.clear.setFill()
        bounds.fill(using:.copy)
        let x:CGFloat = left ? 1:9
        let rect=NSRect(x:x,y:1,width:225,height:64)
        let box=NSBezierPath(roundedRect:rect,xRadius:15,yRadius:15)
        let base=left ? rect.maxX-1 : rect.minX+1
        let tip=NSBezierPath()
        tip.move(to:NSPoint(x:base,y:33))
        tip.line(to:NSPoint(x:left ? 235:0,y:41))
        tip.line(to:NSPoint(x:base,y:47))
        tip.close()
        paint(0x202637).setFill()
        box.fill();tip.fill()
        let style=NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        func write(_ s:String, _ r:NSRect, _ size:CGFloat, _ weight:NSFont.Weight, _ color:NSColor) {
            (s as NSString).draw(in:r,withAttributes:[.font:NSFont.systemFont(ofSize:size,weight:weight),
                                                        .foregroundColor:color,.paragraphStyle:style])
        }
        paint(accent).setFill()
        NSBezierPath(ovalIn:NSRect(x:x+13,y:16,width:7,height:7)).fill()
        write(caption,NSRect(x:x+26,y:10,width:176,height:19),12,.semibold,paint(accent))
        write(detail,NSRect(x:x+12,y:33,width:target==nil ? 201:184,height:22),13,.medium,.white)
        if target != nil {
            write("↗",NSRect(x:x+198,y:32,width:17,height:22),14,.medium,paint(accent))
        }
    }
}
