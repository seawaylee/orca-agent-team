import Cocoa

struct Focus: Decodable {
    let ref: Int
    let title: String
}

// The host has terminal.focus but no equivalent for an existing native chat.
// Only click an Orca tab whose own text is an exact unique match. Do not target
// the descendant close button or fall back to coordinates, keystrokes or prefixes.
enum ChatTabs {
    static func text(_ input: String) -> String {
        input.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }
    static func value(_ n: AXUIElement, _ key: String) -> CFTypeRef? {
        var result: CFTypeRef?
        AXUIElementCopyAttributeValue(n, key as CFString, &result)
        return result
    }
    static func values(_ n: AXUIElement, _ keys: [String]) -> [Any] {
        var result: CFArray?
        AXUIElementCopyMultipleAttributeValues(n, keys as CFArray, AXCopyMultipleAttributeOptions(rawValue: 0), &result)
        return result as? [Any] ?? []
    }
    static func matching(_ win: AXUIElement, _ title: String) -> [AXUIElement] {
        var hits: [AXUIElement] = []
        var budget = 1600
        func walk(_ n: AXUIElement, _ depth: Int) {
            guard budget > 0, depth < 40 else { budget = -1; return }
            budget -= 1
            let a = values(n, ["AXRole","AXRoleDescription","AXChildren"])
            guard a.count == 3, let role=a[0] as? String else {return}
            let children=a[2] as? [AXUIElement] ?? []
            if role == "AXButton" && a[1] as? String == "sortable" {
                let css = value(n,"AXDOMClassList") as? [String] ?? []
                guard css.contains("text-tab-active-foreground") || css.contains("text-tab-inactive-foreground") ||
                      css.contains("h-pill") || css.contains("bg-pill-active-bg") else {return}
                for child in children where value(child,"AXRole") as? String == "AXStaticText" {
                    if let label = value(child,"AXValue") as? String, text(label)==title {
                        hits.append(n)
                        break
                    }
                }
                return
            }
            guard ["AXWindow","AXGroup","AXSplitGroup","AXScrollArea","AXWebArea","AXToolbar","AXTabGroup"].contains(role) else {return}
            for node in children {walk(node,depth+1)}
        }
        walk(win,0)
        return budget<0 ? [] : hits
    }
    static func active(_ n: AXUIElement) -> Bool {
        let classes=value(n,"AXDOMClassList") as? [String] ?? []
        return classes.contains("text-tab-active-foreground") || classes.contains("bg-pill-active-bg") ||
            (value(n,"AXSelected") as? Bool == true)
    }
    static func select(_ title: String) -> String {
        guard AXIsProcessTrusted() else {return "permission"}
        guard !title.isEmpty, let front = NSWorkspace.shared.frontmostApplication,
              front.bundleIdentifier == "com.stablyai.orca" else {return "background"}
        let app = AXUIElementCreateApplication(front.processIdentifier)
        AXUIElementSetMessagingTimeout(app,0.6)
        AXUIElementSetAttributeValue(app,"AXManualAccessibility" as CFString,kCFBooleanTrue)
        for _ in 0..<4 {
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier==front.processIdentifier,
                  let raw=value(app,"AXFocusedWindow") else {return "background"}
            let window=raw as! AXUIElement
            let matches=matching(window,text(title))
            if matches.count>1 {return "ambiguous"}
            if let tab=matches.first {
                if active(tab) {return "ok"}
                guard NSWorkspace.shared.frontmostApplication?.processIdentifier==front.processIdentifier,
                      AXUIElementPerformAction(tab,kAXPressAction as CFString) == .success else {return "failed"}
                for _ in 0..<10 {
                    Thread.sleep(forTimeInterval:0.06)
                    if active(tab) {return "ok"}
                }
                let check=matching(window,text(title))
                return check.count==1 && active(check[0]) ? "ok" : "failed"
            }
            Thread.sleep(forTimeInterval:0.13)
        }
        return "missing"
    }
}
