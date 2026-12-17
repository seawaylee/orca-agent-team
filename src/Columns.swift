import Cocoa

// NSMenu 的行是一段带属性的文本：把每列截断、补空格到固定像素宽，多行才能纵向对齐
var menuFont = NSFont.menuFont(ofSize: 0)
func menuWidth(_ text: String) -> CGFloat {
    (text as NSString).size(withAttributes: [.font: menuFont]).width
}
/// 截到 w 像素以内，截过就带省略号
func menuClip(_ text: String, to w: CGFloat) -> String {
    if menuWidth(text) <= w { return text }
    var s = text
    while !s.isEmpty && menuWidth(s + "…") > w { s.removeLast() }
    return s == text ? s : s + "…"
}
/// 一段列文本；kern 是补在最后一个字符后面的零头字距，让列宽精确到 w
struct MenuPiece {
    var text: String
    var attributed: NSAttributedString
    init(_ text: String, kern: CGFloat = 0) {
        self.text = text
        let attrs: [NSAttributedString.Key: Any] = [.font: menuFont]
        guard kern != 0, let last = text.last else { attributed = NSAttributedString(string: text, attributes: attrs); return }
        let out = NSMutableAttributedString(string: String(text.dropLast()), attributes: attrs)
        out.append(NSAttributedString(string: String(last), attributes: [.font: menuFont, .kern: kern]))
        attributed = out
    }
    static func + (lhs: MenuPiece, rhs: MenuPiece) -> MenuPiece {
        let out = NSMutableAttributedString(attributedString: lhs.attributed)
        out.append(rhs.attributed)
        return MenuPiece(lhs.text + rhs.text, attributed: out)
    }
    static func + (lhs: MenuPiece, rhs: String) -> MenuPiece { lhs + MenuPiece(rhs) }
    init(_ text: String, attributed: NSAttributedString) { self.text = text; self.attributed = attributed }
}
/// 宽 w 的空隙：整空格 + 发丝空格铺到不足一个发丝，零头记在 kern 上
func menuSpaces(_ w: CGFloat) -> MenuPiece {
    guard w > 0.05 else { return MenuPiece("") }
    let full = menuWidth(" "), hair = menuWidth("\u{200A}")
    let n = Int(w / full)
    let rest = w - CGFloat(n) * full
    let fine = hair > 0 && hair < full ? Int(rest / hair) : 0
    let text = String(repeating: " ", count: max(0, n)) + String(repeating: "\u{200A}", count: max(0, fine))
    return MenuPiece(text, kern: rest - CGFloat(max(0, fine)) * hair)
}
/// 左对齐列，右侧补空
func menuCell(_ text: String, _ w: CGFloat) -> MenuPiece {
    let s = menuClip(text, to: w)
    let pad = menuSpaces(w - menuWidth(s))
    return pad.text.isEmpty ? MenuPiece(s) : MenuPiece(s) + pad
}
/// 右对齐列，左侧补空
func menuRight(_ text: String, _ w: CGFloat) -> MenuPiece {
    let pad = menuSpaces(w - menuWidth(text))
    return pad.text.isEmpty ? MenuPiece(text) : pad + MenuPiece(text)
}
