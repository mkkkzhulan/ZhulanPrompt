import AppKit
import ClarifyCore
import SwiftUI

// SDK 27 offers both a State macro and the original property wrapper.
// Command Line Tools ships the wrapper but not the SwiftUIMacros plugin.
typealias ViewState<Value> = SwiftUI.State<Value>

extension Color {
    init(_ day: UInt32, _ night: UInt32) {
        self.init(
            nsColor: NSColor(name: nil) { a in
                let v = a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? night : day
                return NSColor(
                    srgbRed: CGFloat(v >> 16) / 255, green: CGFloat((v >> 8) & 255) / 255,
                    blue: CGFloat(v & 255) / 255, alpha: 1)
            })
    }
    static let lake = Color(0x08796E, 0x69DCC3)
    static let deep = Color(0x183437, 0xEFF6F5)
    static let dim = Color(0x607272, 0xA5B8B8)
    static let mist = Color(0xEAF5F2, 0x243D3B)
    static let edge = Color(0xDCE5E4, 0x384747)
    static let paper = Color(0xFFFFFF, 0x222D2E)
    static let wash = Color(0xF8FAFA, 0x192122)
    static let rail = Color(0xEEF3F2, 0x141B1C)
    static let tintButton = Color(0x08796E, 0x126E63)
    static let warningInk = Color(0x965118, 0xFFCD8A)
}
struct Logo: View {
    var size: CGFloat = 34
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.265, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.10, green: 0.61, blue: 0.54), Color(red: 0.03, green: 0.32, blue: 0.31),
                        ], startPoint: .topLeading, endPoint: .bottomTrailing))
            Canvas { ctx, sz in
                let k = sz.width / 100
                func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * k, y: y * k) }
                let style = StrokeStyle(lineWidth: 6.2 * k, lineCap: .round, lineJoin: .round)
                var rear = Path()
                rear.move(to: point(20, 60))
                rear.addLine(to: point(20, 30))
                rear.addQuadCurve(to: point(28, 22), control: point(20, 22))
                rear.addLine(to: point(57, 22))
                rear.addQuadCurve(to: point(65, 30), control: point(65, 22))
                rear.addLine(to: point(65, 38))
                ctx.stroke(rear, with: .color(.white), style: style)
                var front = Path()
                front.move(to: point(36, 47))
                front.addQuadCurve(to: point(44, 39), control: point(36, 39))
                front.addLine(to: point(73, 39))
                front.addQuadCurve(to: point(81, 47), control: point(81, 39))
                front.addLine(to: point(81, 63))
                front.addQuadCurve(to: point(73, 71), control: point(81, 71))
                front.addLine(to: point(64, 71))
                front.addLine(to: point(50, 81))
                front.addLine(to: point(50, 71))
                front.addLine(to: point(44, 71))
                front.addQuadCurve(to: point(36, 63), control: point(36, 71))
                front.closeSubpath()
                ctx.stroke(front, with: .color(Color(red: 0.59, green: 1, blue: 0.89)), style: style)
            }
        }
        .frame(width: size, height: size).accessibilityHidden(true)
    }
}
struct ClickStyle: ButtonStyle {
    enum Mode { case solid, quiet, plain, highlight }
    let mode: Mode
    var small = false
    @Environment(\.isEnabled) var enabled
    @ViewState private var over = false
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.system(size: small ? 12 : 13, weight: mode == .solid ? .semibold : .medium))
            .lineLimit(1)
            .foregroundStyle(mode == .solid ? .white : mode == .highlight ? Color.lake : Color.deep)
            .padding(.horizontal, small ? 8 : 13).frame(height: small ? 28 : 35)
            .background {
                RoundedRectangle(cornerRadius: small ? 7 : 9, style: .continuous)
                    .fill(
                        mode == .solid
                            ? Color.tintButton
                            : mode == .highlight ? Color.mist : mode == .plain ? Color.clear : Color.paper
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: small ? 7 : 9, style: .continuous)
                            .strokeBorder(mode == .quiet ? Color.edge : .clear)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: small ? 7 : 9)
                            .fill(
                                c.isPressed ? Color.black.opacity(0.12) : (over ? Color.lake.opacity(0.11) : .clear)))
            }
            .contentShape(Rectangle()).opacity(enabled ? 1 : 0.48).onHover { over = $0 }
    }
}
struct TextAction: View {
    let title: String
    let icon: String
    let mode: ClickStyle.Mode
    let small: Bool
    let fire: () -> Void
    init(
        _ title: String, _ icon: String = "", _ mode: ClickStyle.Mode = .quiet, small: Bool = false,
        fire: @escaping () -> Void
    ) {
        self.title = title
        self.icon = icon
        self.mode = mode
        self.small = small
        self.fire = fire
    }
    var body: some View {
        Button(action: fire) {
            HStack(spacing: 6) {
                if !icon.isEmpty { Image(systemName: icon).font(.system(size: small ? 11 : 13, weight: .medium)) }
                Text(title)
            }
        }
        .buttonStyle(ClickStyle(mode: mode, small: small))
    }
}
struct IconAction: View {
    var icon: String
    var title: String
    var active: Bool
    let fire: () -> Void
    @ViewState private var over = false
    init(_ icon: String, _ title: String, active: Bool = false, fire: @escaping () -> Void) {
        self.icon = icon
        self.title = title
        self.active = active
        self.fire = fire
    }
    var body: some View {
        Button(action: fire) {
            Image(systemName: icon).font(.system(size: 14, weight: .medium))
                .foregroundStyle(active ? Color.lake : Color.dim)
                .frame(width: 30, height: 30)
                .background(
                    RoundedRectangle(cornerRadius: 8).fill(over || active ? Color.lake.opacity(0.09) : .clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { over = $0 }.help(title).accessibilityLabel(title)
    }
}
struct Drop<T: Choice>: View where T.AllCases: RandomAccessCollection {
    var icon: String
    @Binding var value: T
    var name: String
    var body: some View {
        Menu {
            ForEach(T.allCases) { item in
                Button {
                    value = item
                } label: {
                    if value == item { Label(item.displayName, systemImage: "checkmark") } else { Text(item.displayName) }
                }
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: icon)
                Text(value.displayName).lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold))
            }
            .font(.system(size: 12, weight: .medium)).foregroundStyle(Color.dim)
            .padding(.horizontal, 6).padding(.vertical, 7).contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help(name)
        .accessibilityLabel(name + " " + value.displayName)
    }
}
struct Caption: View {
    let title: String
    let icon: String
    init(_ title: String, _ icon: String = "") {
        self.title = title
        self.icon = icon
    }
    var body: some View {
        HStack(spacing: 6) {
            if !icon.isEmpty { Image(systemName: icon) }
            Text(title)
        }
        .font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.dim)
    }
}
extension View {
    func card(corner: CGFloat = 14, raised: Bool = false) -> some View {
        background(
            RoundedRectangle(cornerRadius: corner, style: .continuous).fill(Color.paper)
                .shadow(color: Color.black.opacity(raised ? 0.038 : 0), radius: 12, y: 4)
        )
        .overlay(RoundedRectangle(cornerRadius: corner, style: .continuous).strokeBorder(Color.edge, lineWidth: 1))
    }
}

private final class WritingView: NSTextView {
    var onSubmit: (() -> Void)?
    var onEscape: (() -> Void)?
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.keyCode == 36, !hasMarkedText(),
            event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
            let onSubmit
        {
            onSubmit()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53, !hasMarkedText(), let onEscape {
            onEscape()
            return
        }
        super.keyDown(with: event)
    }
}
private struct NativeWriter: NSViewRepresentable {
    @Binding var text: String
    var font: CGFloat
    var title: String
    var focus: UUID?
    var action: (() -> Void)?
    var escape: (() -> Void)?
    var editable: Bool
    var connect: ((NSTextView) -> Void)?
    final class Coord: NSObject, NSTextViewDelegate {
        var parent: NativeWriter
        var key: UUID?
        var changing = false
        init(_ parent: NativeWriter) { self.parent = parent }
        func textDidChange(_ notification: Notification) {
            guard !changing, let editor = notification.object as? NSTextView, !editor.hasMarkedText() else { return }
            if parent.text != editor.string { parent.text = editor.string }
        }
        func textDidEndEditing(_ notification: Notification) { textDidChange(notification) }
    }
    func makeCoordinator() -> Coord { Coord(self) }
    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        let editor = WritingView()
        scroll.borderType = .noBorder
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        editor.minSize = NSSize(width: 0, height: 0)
        editor.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        editor.isVerticallyResizable = true
        editor.isHorizontallyResizable = false
        editor.autoresizingMask = [.width]
        editor.textContainer?.containerSize = NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)
        editor.textContainer?.widthTracksTextView = true
        editor.textContainer?.lineFragmentPadding = 0
        editor.isRichText = false
        editor.importsGraphics = false
        editor.drawsBackground = false
        editor.isAutomaticQuoteSubstitutionEnabled = false
        editor.isAutomaticDashSubstitutionEnabled = false
        editor.isAutomaticTextReplacementEnabled = false
        editor.isAutomaticSpellingCorrectionEnabled = false
        editor.isContinuousSpellCheckingEnabled = false
        editor.isAutomaticLinkDetectionEnabled = false
        editor.isAutomaticDataDetectionEnabled = false
        editor.allowsUndo = true
        editor.font = NSFont.systemFont(ofSize: font)
        editor.textColor = NSColor.labelColor
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 5
        style.paragraphSpacing = 3
        style.lineBreakMode = .byWordWrapping
        editor.defaultParagraphStyle = style
        editor.typingAttributes = [
            .font: NSFont.systemFont(ofSize: font), .foregroundColor: NSColor.labelColor, .paragraphStyle: style,
        ]
        editor.setAccessibilityLabel(title)
        editor.delegate = context.coordinator
        scroll.documentView = editor
        connect?(editor)
        return scroll
    }
    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let editor = scroll.documentView as? WritingView else { return }
        let co = context.coordinator
        co.parent = self
        editor.onSubmit = action
        editor.onEscape = escape
        editor.isEditable = editable
        editor.isSelectable = true
        if !editor.hasMarkedText() && editor.string != text {
            co.changing = true
            editor.string = text
            editor.undoManager?.removeAllActions(withTarget: editor)
            editor.setSelectedRange(NSRange(location: 0, length: 0))
            editor.scrollToBeginningOfDocument(nil)
            co.changing = false
        }
        if let focus, co.key != focus {
            co.key = focus
            DispatchQueue.main.async { [weak editor] in
                guard let editor, let win = editor.window, editor.isEditable else { return }
                win.makeFirstResponder(editor)
                editor.setSelectedRange(NSRange(location: editor.string.utf16.count, length: 0))
            }
        }
    }
}
struct Writer: View {
    @Binding var text: String
    let placeholder: String
    var font: CGFloat = 15
    var focus: UUID? = nil
    var action: (() -> Void)? = nil
    var escape: (() -> Void)? = nil
    var editable = true
    var connect: ((NSTextView) -> Void)? = nil
    var body: some View {
        ZStack(alignment: .topLeading) {
            if text.isEmpty {
                Text(placeholder).lineSpacing(5).font(.system(size: font)).foregroundStyle(Color.dim.opacity(0.77))
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
            NativeWriter(
                text: $text, font: font, title: placeholder, focus: focus, action: action, escape: escape,
                editable: editable, connect: connect)
        }
    }
}
