import Foundation

struct Task: Decodable, Equatable {
    let id: Int
    let stamp: String
    let who: Int
    let title, project, state: String
    let since: Double
    let pending: Bool
    let signal: Double
    let snoozed: Bool
    let outcome: String

    var waiting: Bool { state == "waiting" || state == "blocked" }
    var stopped: Bool {
        ["failure","interruption","superseded","cancellation","unconfirmed"].contains(outcome)
    }
    var label: String {
        if snoozed {return "已稍后提醒"}
        switch state {
        case "waiting": return "等你回复"
        case "blocked": return "等你处理"
        case "working": return "工作中"
        default:
            if stopped {return outcome == "failure" ? "失败" : "已停止"}
            return outcome == "success" ? "已完成" : "已结束"
        }
    }
    var signalKey: String { "\(id)/\(stamp)/\(signal)" }
    var command: String {"\(id) \(stamp)"}
    var summary: String {title.isEmpty ? project : title}
    var tint: Int {
        if stopped {return 0xff9592}
        if waiting {return 0xffc16b}
        return state == "working" ? 0x65e5c1 : 0x9ccaff
    }
    func duration(_ now:Date = Date()) -> String {
        let seconds = max(0,Int(now.timeIntervalSince1970-since/1000))
        if seconds<60 {return "刚刚"}
        if seconds<3600 {return "\(seconds/60) 分钟"}
        return "\(seconds/3600) 小时"
    }
}

struct Reading:Decodable {
    let id:Int
    let text:String
    let alert, low:Bool
    let account:String
}
struct Update: Decodable {
    let stayVisible:Bool
    let readings:[Reading]
    let items: [Task]
    let positions: [[Double]]
    let soloPosition: [Double]
    let partial, hoverOnly, solo, alerts: Bool
    let seconds, completed: Int
}

// Each slot owns a turn. A pending task gets a single uninterrupted announcement.
// While the user is aiming or dragging, preserve the click target, not just its provider.
struct Rotation {
    private(set) var current: Task?
    private(set) var announcement: String?
    private var shown = Set<String>()
    private var deadline: TimeInterval = 0
    private(set) var pinned: Int?
    mutating func pin(_ id: Int?) {
        pinned = id
        if announcement==nil {deadline=0}
    }
    private var history = [Int:TimeInterval]()
    private var providers = [Int:TimeInterval]()

    mutating func select(_ tasks:[Task], now:TimeInterval, every:Int, frozen:Bool) {
        if let id=pinned, !tasks.contains(where:{$0.id==id && $0.state=="working"}) {
            pinned=nil
        }
        if frozen && current != nil {return}
        let fresh = Set(tasks.filter(\.pending).map(\.signalKey))
        shown.formIntersection(fresh)
        let ids=Set(tasks.map(\.id))
        history=history.filter {ids.contains($0.key)}
        let previous=current
        current=tasks.first { $0.id == previous?.id }
        if let current, announcement==current.signalKey && current.pending && now<deadline {return}
        announcement=nil
        if let next=tasks.first(where:{$0.pending && !shown.contains($0.signalKey)}) {
            shown.insert(next.signalKey)
            announcement=next.signalKey
            choose(next,now:now,for:8)
            return
        }
        if let id=pinned, let task=tasks.first(where:{$0.id==id}) {
            if current?.id != id {choose(task,now:now,for:0)}
            return
        }
        // Unread results keep their badge and menu row after the celebration.
        // Give the stage back to running sessions instead of looping old results.
        let active=tasks.filter {($0.pending && $0.waiting) || $0.state=="working"}
        let unresolved=tasks.filter{$0.waiting && !$0.snoozed}
        let pool = !active.isEmpty ? active : (!unresolved.isEmpty ? unresolved : Array(tasks.prefix(1)))
        guard !pool.isEmpty else {current=nil;return}
        if let current, pool.contains(where:{$0.id==current.id}), now<deadline {return}
        // Least recently shown provider first, then session. One provider with many
        // sessions cannot monopolise the solo slot, and no session is starved.
        let next=pool.min {a,b in
            let pa=providers[a.who] ?? -.infinity, pb=providers[b.who] ?? -.infinity
            if pa != pb {return pa<pb}
            return (history[a.id] ?? -.infinity) < (history[b.id] ?? -.infinity)
        }!
        choose(next,now:now,for:TimeInterval(max(3,min(60,every))))
    }
    private mutating func choose(_ task:Task, now:TimeInterval, for duration:TimeInterval) {
        current=task
        deadline=now+duration
        history[task.id]=now
        providers[task.who]=now
    }
}
