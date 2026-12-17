import Cocoa

func check(_ ok: Bool, _ msg: @autoclosure () -> String) { if !ok { fatalError(msg()) } }

// Offscreen preview of the menu rows, plus a check that every column edge lines up.
@main
enum Columns {
    /// The sentinel keeps trailing padding from being measured as line-end whitespace;
    /// what the sentinel itself adds after `last` (a Latin "x" after CJK inflates by ~1.7pt) is taken back out.
    static func width(_ piece: MenuPiece, kerned: Bool = true, last: String = "") -> CGFloat {
        let line = (kerned ? piece.attributed : NSAttributedString(string: piece.text, attributes: [.font: menuFont]))
        let out = NSMutableAttributedString(attributedString: line)
        out.append(NSAttributedString(string: "x", attributes: [.font: menuFont]))
        let after = menuWidth(last + "x") - menuWidth(last) - menuWidth("x")
        return out.size().width - menuWidth("x") - after
    }
    /// Mirrors Team.swift: 窄列在前（账号 / 状态或额度），项目与标题合并进最后一列。
    static func bodyText(_ project: String, _ title: String) -> String {
        let t = String(title.prefix(40)), p = String(project.prefix(40))
        if t.isEmpty { return p }
        return p.isEmpty ? "· " + t : p + " · " + t
    }
    static func main() throws {
        let textW: CGFloat = 170
        let rows: [(account: String, num: String, text: String)] = [
            ("Antigravity", "12 分钟", bodyText("webapp", "Fix the drawer that fails to open after a reload")),
            ("Claude Code", "刚刚", bodyText("docs-site", "")),
            ("Codex", "3 小时", bodyText("api-gateway", "Add retry with backoff to the upstream client")),
            ("ZCode", "等你回复", bodyText("一个非常非常长的项目名称用来验证截断省略号是否正常", "短标题")),
            ("DSH", "2 分钟", bodyText("webapp", "Check the pet animation")),
            ("Claude Code", "已停止", bodyText("x", "另一个")),
            ("Codex", "5h 20%  ·  7d 55%", bodyText("webapp", "")),
            ("Claude Code", "5h 100%  ·  7d 100%", bodyText("api-gateway", ""))
        ]
        let accountW = rows.map { menuWidth($0.account) }.max()!
        let numW = max(menuWidth("88 分钟"), menuWidth("88 小时"), menuWidth("已稍后提醒"),
            rows.map { menuWidth($0.num) }.max() ?? 0)
        let full = menuWidth(" "), hair = menuWidth("\u{200A}"), gap = 2 * full
        check(full > 0 && hair > 0 && hair < full, "hair space unusable: \(full) \(hair)")
        check(abs(menuWidth(String(repeating: " ", count: 5)) - 5 * full) < 0.01, "spaces are not additive")
        func build(_ row: (account: String, num: String, text: String)) -> (MenuPiece, MenuPiece, MenuPiece) {
            (menuCell(row.account, accountW) + "  ", menuRight(menuClip(row.num, to: numW), numW) + "  ",
             menuCell(row.text, textW))
        }
        let prefixW = accountW + gap + numW + gap
        let rowW = prefixW + textW
        for (n, row) in rows.enumerated() {
            let (a, b, c) = build(row)
            // Column edges must be identical on every row: account | number | text.
            check(abs(width(a) - (accountW + gap)) < 0.05, "row \(n): account \(width(a)) not \(accountW + gap)")
            check(abs(width(a + b) - prefixW) < 0.05, "row \(n): prefix \(width(a + b)) not \(prefixW)")
            check(abs(width(a + b, kerned: false) - prefixW) < 3 * hair, "row \(n): kern-less \(width(a + b, kerned: false)) not \(prefixW)")
            // The text cell is clipped into textW and padded from inside, so the whole row is exactly rowW
            // whenever the text leaves padding room; a clipped cell only ever ends short of rowW.
            check(abs(width(a + b + c) - rowW) < 0.05 || width(a + b + c) < rowW, "row \(n): row \(width(a + b + c)) not \(rowW)")
            // Every cell fits its column; the number column never clips a quota/status value.
            check(menuWidth(menuClip(row.num, to: numW)) <= numW + 0.01, "row \(n): number \(row.num) overflows \(numW)")
            check(menuWidth(c.text) <= textW + 0.01, "row \(n): text cell \(menuWidth(c.text)) overflows \(textW)")
            let clipped = menuClip(row.text, to: textW)
            check(c.text.hasPrefix(clipped), "row \(n): text cell is not the clipped body of \(row.text)")
            check(clipped.hasSuffix("…") == (menuWidth(row.text) > textW), "row \(n): ellipsis mismatch for \(row.text)")
        }
        let W = Int(rowW) + 44, H = 26 * rows.count + 8
        let image = NSImage(size: NSSize(width: W, height: H))
        image.lockFocus()
        NSColor(white: 0.16, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
        for (n, row) in rows.enumerated() {
            if n == 2 { NSColor.controlAccentColor.setFill(); NSRect(x: 4, y: H - 26 * (n + 1) - 4, width: W - 8, height: 26).fill() }
            let color: NSColor = n == 2 ? .white : NSColor(white: 0.92, alpha: 1)
            NSAttributedString(string: "▪", attributes: [.font: menuFont, .foregroundColor: color]).draw(at: NSPoint(x: 10, y: CGFloat(H - 26 * (n + 1) + 2)))
            let (a, b, c) = build(row)
            let line = NSMutableAttributedString(attributedString: (a + b + c).attributed)
            line.addAttribute(.foregroundColor, value: color, range: NSRange(location: 0, length: line.length))
            line.draw(at: NSPoint(x: 32, y: CGFloat(H - 26 * (n + 1) + 2)))
        }
        image.unlockFocus()
        let rep = NSBitmapImageRep(data: image.tiffRepresentation!)!
        try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
        let oldW = accountW + 150 + 200 + 72 + 3 * gap
        print("menu row width: \(Int(rowW))pt (was \(Int(oldW))pt)")
    }
}
