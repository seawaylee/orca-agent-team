import Cocoa

func emit(_ message: String) {
    if message.hasPrefix("open "), NSWorkspace.shared.frontmostApplication?.bundleIdentifier != "com.stablyai.orca",
       let orca=NSRunningApplication.runningApplications(withBundleIdentifier:"com.stablyai.orca").first {
        orca.unhide()
        orca.activate(options:[])
    }
    FileHandle.standardOutput.write(Data((message + "\n").utf8))
}
let names = Atlas.models.map(\.name)
func paint(_ value: Int) -> NSColor {
    NSColor(srgbRed: CGFloat(value >> 16)/255, green: CGFloat((value >> 8)&255)/255,
            blue: CGFloat(value&255)/255, alpha: 1)
}
let width: CGFloat = 104, height: CGFloat = 136
var host = NSRect.zero
var pets = [Pet]()
var lastMessage = Date()
var board: Update?
var bubble: Bubble!
var menuOpen=false
var lastFront: Bool?
var feedbackSlot=0

func floatingPanel(_ bounds:NSRect) -> NSPanel {
    let p=NSPanel(contentRect:bounds,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
    p.backgroundColor = .clear
    p.isOpaque=false
    p.hasShadow=false
    p.level = .floating
    p.hidesOnDeactivate=false
    p.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary,.ignoresCycle]
    return p
}

final class Pet: NSView {
    let slot: Int
    var index: Int
    var tasks = [Task]()
    var offset: [Double] = []
    var resting = Date()
    let folder: URL
    var start: NSPoint?
    var origin = NSPoint.zero
    var dragged = false
    var waveUntil = Date.distantPast
    var rotation=Rotation()
    private var spoken: String?
    private var hoveredSince: TimeInterval?
    private var mouseTarget:String?
    private var clickedList=false
    private var badgeRect = NSRect(x:79,y:4,width:24,height:22)
    private var activeCount:Int {tasks.filter {$0.state=="working" || $0.waiting}.count}
    private var hasBadge:Bool {activeCount>1 || tasks.contains(where: \.pending)}
    private var solo:Bool {board?.solo==true}
    private var current:Task? {rotation.current}
    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    init(_ id: Int, folder: URL) {
        self.folder = folder
        slot=id
        index=id
        super.init(frame: NSRect(x:0,y:0,width:width,height:height))
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityHelp("打开当前会话，显示菜单可选其他任务")
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        figure.frame = NSRect(x:0, y:0, width:width, height:width)
        figure.contentsScale = 2
        layer?.addSublayer(figure)
    }
    required init?(coder: NSCoder) { fatalError() }
    func update(_ data:Update, changedMode:Bool) {
        if changedMode {
            rotation=Rotation()
            spoken=nil
            start=nil
            index=slot
            hover=false
            playing=nil
        }
        let next = data.solo ? (slot==0 ? data.items:[]) : data.items.filter {$0.who==slot}
        if !tasks.isEmpty && next.isEmpty {resting=Date()}
        if tasks != next || changedMode {needsDisplay=true}
        tasks=next
        if start==nil {
            offset = data.solo ? data.soloPosition : data.positions[slot]
            place()
        }
        if data.solo && slot>0 {
            window?.orderOut(nil)
            figure.removeAnimation(forKey:"motion")
            figure.contents=nil
            playing=nil
        }
    }
    func place() {
        guard !host.isEmpty, start == nil else {return}
        let point=Layout.origin(host:host,fromRight:solo ? 0 : Atlas.models[slot].fromRight,
                                count:solo ? 1 : names.count,offset:offset,
                                size:CGSize(width:width,height:height),screens:Layout.screens)
        if window?.frame.origin != point {window?.setFrameOrigin(point)}
    }
    override func mouseDown(with event: NSEvent) {
        let local=convert(event.locationInWindow,from:nil)
        clickedList=local.y>=102 || (hasBadge && badgeRect.contains(local))
        mouseTarget=current?.command
        start=NSEvent.mouseLocation
        origin=window!.frame.origin
        dragged=false
    }
    override func mouseDragged(with event: NSEvent) {
        guard let point=start else {return}
        let mouse=NSEvent.mouseLocation
        let x=mouse.x-point.x, y=mouse.y-point.y
        guard dragged || abs(x)+abs(y)>3 else {return}
        dragged=true
        bubble.hide()
        window?.setFrameOrigin(NSPoint(x:origin.x+x,y:origin.y+y))
    }
    override func mouseUp(with event: NSEvent) {
        guard start != nil else {return}
        start=nil
        feedbackSlot=slot
        if dragged {
            offset=Layout.offset(host:host,pet:window!.frame)
            place()
            offset=Layout.offset(host:host,pet:window!.frame) // 记按屏幕收边以后的落点
            let slotName=solo ? "solo":String(slot)
            emit("move \(slotName) \(offset[0]) \(offset[1])")
        } else if clickedList {
            showMenu()
        } else {activate(mouseTarget)}
    }
    private func activate(_ target:String?) {
        feedbackSlot=slot
        if let target {
            bubble.hide()
            emit("open "+target)
        } else {
            waveUntil=Date().addingTimeInterval(1.2)
            let n=board?.completed ?? 0
            bubble.show(n>0 ? "今天已有 \(n) 次任务结束":"暂时没有任务",
                        n>0 ? "辛苦啦，歇一会儿吧。":"我在这儿，有消息就叫你。",
                        pet:self,color:0x90ebda,action:nil,seconds:3)
        }
    }
    override func rightMouseDown(with event:NSEvent) {showMenu()}
    override func accessibilityPerformPress() -> Bool {
        activate(current?.command)
        return true
    }
    override func accessibilityPerformShowMenu() -> Bool {
        DispatchQueue.main.async {self.showMenu()}
        return true
    }
    private func showMenu() {
        guard let data=board else {return}
        feedbackSlot=slot
        menuOpen=true
        defer {menuOpen=false}
        bubble.hide()
        let menu=NSMenu()
        menuFont=menu.font ?? NSFont.menuFont(ofSize:0)
        let rows=data.items
        // 三列：账号 / 状态或额度（右对齐的窄列）/ 项目与标题（最后一列，超长截断）。
        // 窄列贴前面对齐，长文字全挤到行尾，整行比旧版四列窄一截。
        let accountW=menuWidth(names.max{menuWidth($0)<menuWidth($1)} ?? "Codex")
        let textW:CGFloat=170
        let numW=max(menuWidth("88 分钟"),menuWidth("88 小时"),menuWidth("已稍后提醒"),
            rows.map{menuWidth($0.snoozed ? "稍后提醒" : $0.stopped ? $0.label : $0.duration())}.max() ?? 0,
            data.readings.map{menuWidth($0.text)}.max() ?? 0)
        func bodyText(_ project:String, _ title:String) -> String {
            let t=String(title.prefix(40)), p=String(project.prefix(40))
            if t.isEmpty {return p}
            return p.isEmpty ? "· "+t : p+" · "+t
        }
        func entryPiece(_ piece:MenuPiece, _ command:String, _ symbol:String, _ tint:Int?=nil) -> NSMenuItem {
            let row=entry(piece.text,command,symbol,tint)
            row.attributedTitle=piece.attributed
            return row
        }
        func taskRow(_ task:Task, _ titleText:String, _ status:String) -> MenuPiece {
            menuCell(names[task.who],accountW)+"  "+menuRight(menuClip(status,to:numW),numW)+"  "
            + menuCell(bodyText(task.project,titleText),textW)
        }
        func entry(_ title:String, _ command:String, _ symbol:String, _ tint:Int?=nil) -> NSMenuItem {
            let row=menu.addItem(withTitle:title,action:#selector(dispatch(_:)),keyEquivalent:"")
            row.target=self
            row.representedObject=command
            if let icon=NSImage(systemSymbolName:symbol,accessibilityDescription:nil) {
                if let tint {row.image=icon.withSymbolConfiguration(.init(paletteColors:[paint(tint)]))}
                else {row.image=icon}
            }
            return row
        }
        let needs=rows.filter(\.waiting).count
        let active=rows.filter{$0.state=="working"}.count
        let results=rows.filter{$0.state=="done" && $0.pending}.count
        menu.addItem(.sectionHeader(title:"\(needs) 等你 · \(active) 运行 · \(results) 待看　今日结束 \(data.completed) 次"))
        if !data.readings.isEmpty {
            menu.addItem(.sectionHeader(title:"账号剩余额度"))
            var listed=Set<String>()
            for reading in data.readings {
                guard let task=rows.first(where:{$0.id==reading.id}) else {continue}
                let line=menuCell(names[task.who],accountW)+"  "+menuRight(menuClip(reading.text,to:numW),numW)+"  "
                    + menuCell(String(reading.account.prefix(40)),textW)
                if listed.insert(line.text).inserted {
                    _=entryPiece(line,"open "+task.command,reading.low ? "exclamationmark.circle.fill":"gauge.medium",reading.low ? 0xed792b:nil)
                }
            }
        }
        let sections:[(String,[Task])] = [
            ("等你确认或回复",rows.filter(\.waiting)),
            ("新结果",rows.filter{$0.pending && $0.state=="done"}),
            ("进行中",rows.filter{$0.state=="working"}),
            ("已看过的结果",rows.filter{!$0.pending && $0.state=="done"})]
        for (heading,items) in sections where !items.isEmpty {
            menu.addItem(.sectionHeader(title:heading))
            for task in items {
                let icon=task.snoozed ? "clock" : task.waiting ? "exclamationmark.circle.fill" :
                    task.state=="working" ? "play.circle.fill" : task.stopped ? "minus.circle" : "checkmark.circle.fill"
                let duration=task.duration()
                let status=task.snoozed ? "稍后提醒" : task.stopped ? task.label : duration
                let row=entryPiece(taskRow(task,String(task.title.prefix(40)),status), "open "+task.command,icon,task.tint)
                row.toolTip=task.summary+" · "+task.label
                if task.id==current?.id {row.state = .on}
            }
        }
        let candidates=tasks.filter {$0.state=="working"}
        if let id=rotation.pinned, let pinned=candidates.first(where:{$0.id==id}) {
            menu.addItem(.separator())
            _=entry("取消盯住 · "+menuClip(pinned.summary,to:textW),"unpin","pin.slash")
        } else if candidates.count>1 || (!candidates.isEmpty && tasks.contains(where: \.pending)) {
            menu.addItem(.separator())
            let chooser=entry("盯住一条进行中的会话","choose","pin")
            let options=NSMenu()
            for task in candidates {
                let piece=menuCell(names[task.who],accountW)+"  "
                    + menuCell(bodyText(task.project,String(task.title.prefix(30))),textW)
                let option=options.addItem(withTitle:piece.text,action:#selector(dispatch(_:)),keyEquivalent:"")
                option.attributedTitle=piece.attributed
                option.representedObject="pin "+String(task.id)
                option.target=self
                option.toolTip=task.summary
            }
            chooser.submenu=options
        }
        if let t=current, (t.waiting || t.pending) && !t.snoozed {
            menu.addItem(.separator())
            _=entry("这条 10 分钟后再提醒","snooze "+t.command,"clock.arrow.circlepath")
            if t.pending {_=entry("这条我看过了","seen "+t.command,"checkmark")}
        }
        if results>1 {_=entry("把当前新结果全部标为已看","clear","checkmark.circle")}
        menu.addItem(.separator())
        entry("只显示一只 · 自动轮换","mode","person.crop.circle").state=data.solo ? .on:.off
        entry("仅悬停时显示名牌","labels","tag").state=data.hoverOnly ? .on:.off
        entry("切到其他应用时保留宠物","stay","macwindow").state=data.stayVisible ? .on:.off
        entry("离开 Orca 后桌面提醒","alerts","bell").state=data.alerts ? .on:.off
        _=entry(data.solo ? "回到右下角":"一键重新排队","reset","rectangle.3.group")
        _=entry("隐藏宠物","hide","eye.slash")
        menu.popUp(positioning:nil,at:NSPoint(x:width/2, y:102),in:self)
    }
    @objc func dispatch(_ item:NSMenuItem) {
        guard let action=item.representedObject as? String else {return}
        if action.hasPrefix("pin ") || action=="unpin" {
            rotation.pin(Int(action.dropFirst(4)))
            needsDisplay=true
            return
        }
        emit(action)
    }
    private let figure=CALayer()
    private var playing:Motion?
    private var still=false
    private var hover=false
    private var lastState=""
    private var lastID:Int?
    private var nameplate=true

    func advance(now:Date,reduced:Bool,pointer:CGPoint) {
        guard let data=board else {return}
        let time=ProcessInfo.processInfo.systemUptime
        let local=window.map {CGPoint(x:pointer.x-$0.frame.minX,y:$0.frame.maxY-pointer.y)} ?? .zero
        let onPet=NSRect(x:7,y:6,width:width-14,height:width-8).contains(local) || (hasBadge && badgeRect.contains(local))
        let onLabel=NSRect(x:2,y:102,width:width-4,height:current==nil ? 20:33).contains(local)
        let over=onPet || (onLabel && (hover || !data.hoverOnly))
        let moving=start != nil
        if over && !hover && !moving {
            hoveredSince=time
            if current==nil {waveUntil=now.addingTimeInterval(1.2)}
        }
        if !over {hoveredSince=nil}
        hover=over
        let locked=hover && lastState != "" && (rotation.pinned==nil || rotation.pinned==current?.id)
        let frozen = menuOpen || moving || (bubble.owner==slot && bubble.over) || locked
        if !frozen, let before=current, bubble.owner==slot,
           !tasks.contains(where:{$0.id==before.id && $0.signalKey==before.signalKey && $0.pending==before.pending}) {
            bubble.hide()
        }
        rotation.select(tasks,now:time,every:data.seconds,frozen:frozen)
        if let t=current, index != t.who {
            index=t.who
            playing=nil
            if !reduced {
                let fade=CATransition()
                fade.type = .fade
                fade.duration=0.18
                figure.add(fade,forKey:"change")
            }
        }
        let state=current?.state ?? (data.partial ? "unknown":"idle")
        let show = !data.hoverOnly || over || moving
        if state != lastState || lastID != current?.id || nameplate != show {
            lastState=state;lastID=current?.id;nameplate=show
            setAccessibilityLabel(names[index]+" · "+(current?.project ?? "空闲")+" · "+(current?.label ?? ""))
            needsDisplay=true
        }
        if let panel=window, !moving {
            let passThrough=panel.frame.contains(pointer) && !over
            if panel.ignoresMouseEvents != passThrough {panel.ignoresMouseEvents=passThrough}
        }
        if let t=current, !moving && !menuOpen {
            let announce=rotation.announcement==t.signalKey && spoken != t.signalKey
            let peek = hoveredSince.map {time-$0>0.42} ?? false
            if (announce || peek) && !bubble.showing {
                let ready = announce && t.state=="done" && !t.stopped && t.outcome=="success"
                let messageState = ready ? "交卷啦" : t.label
                let heading="\(names[index]) · \(messageState) · \(t.project)"
                let message=t.title.isEmpty ? (t.waiting ? "点我去处理" : t.state=="working" ? "点我回到对话":"点我查看结果") : t.title
                let quota=data.readings.first(where:{$0.id==t.id})
                let preview = !announce && quota != nil ? "剩余 "+quota!.text : message
                bubble.show(heading,preview,pet:self,color:t.tint,action:t.command,seconds:announce ? 8:4)
                if announce && bubble.owner==slot {spoken=t.signalKey}
                hoveredSince=nil
            }
        }
        let age=now.timeIntervalSince1970-(current?.since ?? 0)/1000
        let cheer=rotation.announcement != nil && current?.state=="done"
        let motion=Motion.choose(state:current?.snoozed==true ? "idle":state,age:current?.stopped==true ? 10 : cheer ? 1:age,
                                 idle:now.timeIntervalSince(resting),hello:waveUntil>now)
        guard motion != playing || still != reduced else {return}
        do {
            let atlas = try Atlas(folder: folder, pet: index, motion: motion)
            playing = motion
            still = reduced
            play(atlas)
        } catch {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent("ready"))
            FileHandle.standardError.write(Data("动画缓存读取失败 \(error)\n".utf8))
            exit(1) // The worker restarts us and repairs an incomplete cache.
        }
    }

    // Core Animation handles playback. Don't repaint the text or decode on each frame.
    private func play(_ atlas: Atlas) {
        let motion = atlas.motion
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        figure.removeAnimation(forKey:"motion")
        figure.contents = atlas.images[motion == .cheer ? motion.frames/2 : 0]
        guard !still, motion.frames>1 else {return}
        let loop = CAKeyframeAnimation(keyPath:"contents")
        loop.values = atlas.images
        loop.calculationMode = .discrete
        loop.duration = Double(motion.frames) / motion.fps
        if motion != .cheer && motion != .hello {
            loop.timeOffset = Double(Atlas.models[index].phase % motion.frames) / motion.fps
        }
        loop.repeatCount = .infinity
        figure.add(loop,forKey:"motion")
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.clear.setFill()
        bounds.fill(using:.copy)
        if hasBadge {
            let pending=tasks.filter(\.pending)
            let n=pending.isEmpty ? activeCount : pending.count
            let color=pending.isEmpty ? 0x364563 : pending.contains(where:\.waiting) ? 0xee7819:0x347bd9
            let circle=NSBezierPath(roundedRect:badgeRect.insetBy(dx:1,dy:1),xRadius:10,yRadius:10)
            paint(color).setFill();circle.fill()
            NSColor.white.withAlphaComponent(0.9).setStroke();circle.lineWidth=1.35;circle.stroke()
            let badge=n>99 ? "99+" : String(n)
            let font=NSFont.monospacedDigitSystemFont(ofSize:n>99 ? 9:11,weight:.bold)
            let style=NSMutableParagraphStyle()
            style.alignment = .center
            (badge as NSString).draw(in:badgeRect.offsetBy(dx:0,dy:4),withAttributes:[.font:font,.foregroundColor:NSColor.white,.paragraphStyle:style])
        }
        if nameplate {drawLabel()}
    }

    private func drawLabel() {
        let tint=current?.tint ?? 0xaeb8cd
        let siblings=tasks.filter {$0.who==index && ($0.state=="working" || $0.waiting)}
        var name=names[index]
        if let t=current, rotation.pinned==t.id {name="◆ "+name}
        else if siblings.count>1, let number=siblings.firstIndex(where:{$0.id==current?.id}) {
            name+="  \(number+1)/\(siblings.count)"
        }
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.lineBreakMode = .byTruncatingTail
        let font = NSFont.systemFont(ofSize: name.count>13 ? 9:10.5, weight: .semibold)
        let attrs: [NSAttributedString.Key:Any] = [.font:font, .foregroundColor:NSColor.white, .paragraphStyle:style]
        let textWidth = min(78,ceil((name as NSString).size(withAttributes:attrs).width)+1)
        let detail = current != nil || lastState=="unknown"
        let w:CGFloat = detail ? width-4 : textWidth+27
        let rect = NSRect(x:(width-w)/2,y:102,width:w,height:detail ? 33 : 20)
        let shape = NSBezierPath(roundedRect:rect,xRadius:10,yRadius:10)
        paint(0x1b2133).withAlphaComponent(0.925).setFill()
        shape.fill()
        NSColor.white.withAlphaComponent(0.25).setStroke()
        shape.lineWidth=0.7
        shape.stroke()
        let dot = NSRect(x:(width-textWidth)/2-7.5,y:109,width:6,height:6)
        paint(tint).withAlphaComponent(0.17).setFill()
        NSBezierPath(ovalIn:dot.insetBy(dx:-1.5,dy:-1.5)).fill()
        paint(tint).setFill()
        NSBezierPath(ovalIn:dot).fill()
        (name as NSString).draw(in:NSRect(x:(width-textWidth)/2+5,y:105,width:textWidth,height:14),withAttributes:attrs)
        if detail {
            let textFont = NSFont.systemFont(ofSize:9.5,weight:.medium)
            let project=current?.project ?? ""
            let status=current?.label ?? "未同步"
            let short=current?.waiting==true ? "等你" : lastState=="working" ? "忙" : current?.stopped==true ? "停止":"结束"
            let choices=project.isEmpty ? [status] : [status+" · "+project,(current?.snoozed==true ? "稍后":short)+" · "+project]
            let line=choices.first{($0 as NSString).size(withAttributes:[.font:textFont]).width<=width-12} ?? choices.last!
            (line as NSString).draw(in:NSRect(x:6,y:118,width:width-12,height:15),withAttributes:[
                .font:textFont,.foregroundColor:paint(tint).blended(withFraction:0.26,of:.white) ?? .white,.paragraphStyle:style])
        }
    }
}

var windows=[NSPanel]()
func orcaWindow(_ app: NSRunningApplication?) -> NSRect? {
    guard let app, app.bundleIdentifier=="com.stablyai.orca",
          let screen=NSScreen.screens.first,
          let list=CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],0) as? [[String:Any]] else {return nil}
    for w in list where w["kCGWindowOwnerPID"] as? Int32 == app.processIdentifier && w["kCGWindowLayer"] as? Int == 0 {
        guard let b=w["kCGWindowBounds"] as? [String:CGFloat],
              let x=b["X"],let y=b["Y"],let h=b["Height"],let size=b["Width"],
              h>220,size>430 else {continue}
        return NSRect(x:x,y:screen.frame.maxY-y-h,width:size,height:h)
    }
    return nil
}
func backgroundHost() -> NSRect? {
    if !host.isEmpty && NSScreen.screens.contains(where:{$0.visibleFrame.intersects(host)}) {return host}
    // After a reload there is no previous frame yet. Keep the pets on Orca's display
    // without activating the app or treating it as foreground for notifications.
    let orca=NSRunningApplication.runningApplications(withBundleIdentifier:"com.stablyai.orca").first
    return orcaWindow(orca) ?? NSScreen.main?.visibleFrame
}
var quotaQueue=[(Task,String)]()
var visible=false
func follow() {
    if Date().timeIntervalSince(lastMessage)>45 {exit(0)}
    let foreground=orcaWindow(NSWorkspace.shared.frontmostApplication)
    if lastFront != (foreground != nil) {
        lastFront=foreground != nil
        emit(foreground==nil ? "front 0":"front 1")
    }
    let rect = foreground ?? (board?.stayVisible==true ? backgroundHost() : nil)
    guard let rect, let data=board else {
        if visible {
            bubble.hide()
            windows.forEach{$0.orderOut(nil)}
            visible=false
        }
        return
    }
    if host != rect || !visible {
        host=rect
        bubble.hide()
        for p in pets {p.place()}
    }
    visible=true
    for (i,w) in windows.enumerated() {
        let show = !data.solo || i==0
        if show && !w.isVisible {w.orderFrontRegardless()}
        if !show && w.isVisible {w.orderOut(nil)}
    }
}

struct Request:Decodable {
    let focus:Focus?
    let feedback:String?
}

@main
enum AgentTeam {
    static func main() throws {
        let args=CommandLine.arguments
        if args.count==4 && args[1]=="--bake" {
            try Renderer.bake(shader:args[2],into:URL(fileURLWithPath:args[3]))
            return
        }
        guard args.count==2 else {exit(2)}
        let folder=URL(fileURLWithPath:args[1])
        let app=NSApplication.shared
        app.setActivationPolicy(.accessory)
        bubble=Bubble()
        for i in names.indices {
            let view=Pet(i,folder:folder)
            let p=floatingPanel(view.bounds)
            p.contentView=view
            windows.append(p);pets.append(view)
        }
        let navigation=DispatchQueue(label:"AgentTeam.chat")
        DispatchQueue.global().async {
            while let line=readLine() {
                let bytes=Data(line.utf8)
                if let update=try? JSONDecoder().decode(Update.self,from:bytes),
                   update.positions.count==names.count && update.items.allSatisfy({names.indices.contains($0.who)}) {
                    DispatchQueue.main.async {
                        lastMessage=Date()
                        let mode=board?.solo != update.solo
                        board=update
                        for reading in update.readings where reading.alert {
                            if let t=update.items.first(where:{$0.id==reading.id}) {quotaQueue.append((t,reading.text))}
                        }
                        if mode {bubble.hide()}
                        for p in pets {p.update(update,changedMode:mode)}
                        if mode {follow()}
                    }
                } else if let request=try? JSONDecoder().decode(Request.self,from:bytes) {
                    if let focus=request.focus {
                        navigation.async {
                            let status=ChatTabs.select(focus.title)
                            emit("focused \(focus.ref) \(status)")
                        }
                    }
                    if let feedback=request.feedback {
                        DispatchQueue.main.async {
                            let pet=pets[board?.solo==true ? 0:feedbackSlot]
                            bubble.show("Agent Team",feedback,pet:pet,color:0xffcd81,action:nil,seconds:5,force:true)
                        }
                    }
                }
            }
            DispatchQueue.main.async {exit(0)}
        }
        var nextFollow:TimeInterval=0
        let timer=Timer(timeInterval:0.10,repeats:true) { _ in
            let time=ProcessInfo.processInfo.systemUptime
            if time>=nextFollow {
                follow()
                nextFollow=time+0.23
            }
            if visible && !menuOpen {
                bubble.expire(time)
                let reduced=NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
                let pointer=NSEvent.mouseLocation
                let now=Date()
                for pet in pets where pet.window?.isVisible==true {
                    pet.advance(now:now,reduced:reduced,pointer:pointer)
                }
                if !bubble.showing && !quotaQueue.isEmpty, let board {
                    let (task,text)=quotaQueue.removeFirst()
                    if let t=board.items.first(where:{$0.id==task.id}), board.readings.contains(where:{$0.id==task.id && $0.low}) {
                        let pet=pets[board.solo ? 0:t.who]
                        bubble.show(names[t.who]+" · 剩余额度 · "+t.project,text,pet:pet,color:0xffbf68,action:t.command,seconds:9)
                    }
                }
            }
        }
        RunLoop.main.add(timer,forMode:.common)
        emit(AXIsProcessTrusted() ? "ready trusted":"ready limited")
        app.run()
    }
}
