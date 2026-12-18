import SwiftUI

// MARK: - Palette and type

enum Theme {
    static let background = Color(hex: 0x0A0C19)
    static let border = Color(hex: 0x8A8EE6)
    static let divider = Color(hex: 0x262838)
    static let tile = Color(hex: 0x151726)
    static let tileHover = Color(hex: 0x1D2033)
    static let peach = Color(hex: 0xF7C8A6)
    static let text = Color(hex: 0xF4DCCB)
    static let muted = Color(hex: 0x8F8C96)
    static let track = Color(hex: 0x2B2C36)
    static let red = Color(hex: 0xE5534B)
    static let accent = Color(hex: 0x8085E6)
    static let claude = Color(hex: 0xD97757)

    static func mono(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        let name: String
        switch weight {
        case .bold, .heavy, .black: name = "RobotoMono-Bold"
        case .semibold, .medium: name = "RobotoMono-Medium"
        default: name = "RobotoMono-Regular"
        }
        if NSFont(name: name, size: size) != nil { return .custom(name, size: size) }
        return .system(size: size, weight: weight, design: .monospaced)
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

// MARK: - Panel

struct PanelView: View {
    @ObservedObject var store: Store

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header.padding(.bottom, 22)
            ForEach(store.accounts) { account in
                Divider().overlay(Theme.divider)
                AccountRow(account: account, store: store).padding(.vertical, 20)
            }
            Divider().overlay(Theme.divider)
            makeSomethingCool.padding(.top, 18)
        }
        .padding(22)
        .frame(width: 304)
        .background(Theme.background)
        .overlay(Rectangle().stroke(Theme.border, lineWidth: 2))
        .preferredColorScheme(.dark)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 0) {
            RobotIcon(color: Theme.peach).frame(width: 30, height: 30).padding(.trailing, 18)
            VStack(alignment: .leading, spacing: 4) {
                Text("Agents").font(Theme.mono(16, .bold)).foregroundStyle(Theme.text)
                Text("\(Format.tokens(store.tokensToday)) TOKENS TODAY")
                    .font(Theme.mono(11, .semibold)).kerning(1.2).foregroundStyle(Theme.muted)
                    .lineLimit(1).fixedSize()
            }
            Spacer()
            Button { store.showMenu() } label: { SquareButton(symbol: "doc.text.fill") }
                .buttonStyle(.plain).help("Settings").padding(.trailing, 8)
            Button { store.addAccount() } label: { SquareButton(symbol: "plus") }
                .buttonStyle(.plain).help("Add a Claude account")
        }
    }

    private var makeSomethingCool: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("MAKE SOMETHING COOL").font(Theme.mono(11, .semibold)).kerning(0.8).foregroundStyle(Theme.muted)
            Grid(horizontalSpacing: 7, verticalSpacing: 7) {
                GridRow {
                    Tile(symbol: "paintpalette.fill", title: "Theme") { store.make(.theme) }
                    Tile(symbol: "puzzlepiece.extension.fill", title: "Plugin") { store.make(.plugin) }
                }
                GridRow {
                    Tile(symbol: "macwindow", title: "App") { store.make(.app) }
                    Tile(symbol: "gamecontroller.fill", title: "Game") { store.make(.game) }
                }
            }
        }
    }
}

struct SquareButton: View {
    let symbol: String
    @State private var hover = false
    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Theme.peach.opacity(0.85))
            .frame(width: 25, height: 25)
            .background(hover ? Theme.tileHover : Theme.tile)
            .onHover { hover = $0 }
    }
}

struct Tile: View {
    let symbol: String
    let title: String
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.accent)
                Text(title).font(Theme.mono(13, .semibold)).foregroundStyle(Theme.text)
            }
            .frame(maxWidth: .infinity, minHeight: 30)
            .background(hover ? Theme.tileHover : Theme.tile)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

// MARK: - Account

struct AccountRow: View {
    let account: Account
    @ObservedObject var store: Store
    @State private var hover = false

    var isFavorite: Bool { store.favorite == account.id }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                logo.frame(width: 18, height: 18).padding(.trailing, 12)
                Text(account.provider == .claude ? "Claude" : "Codex")
                    .font(Theme.mono(14, .bold)).foregroundStyle(Theme.text).padding(.trailing, 6)
                Text(subtitle).font(Theme.mono(11)).foregroundStyle(Theme.muted).lineLimit(1)
                if let stale = account.staleReason {
                    Image(systemName: "info.circle").font(.system(size: 9)).foregroundStyle(Theme.muted)
                        .padding(.leading, 5).help(stale)
                }
                Spacer(minLength: 6)
                if account.provider == .claude && (isFavorite || hover) {
                    Button { store.favorite = account.id } label: {
                        Image(systemName: isFavorite ? "star.fill" : "star")
                            .font(.system(size: 12)).foregroundStyle(isFavorite ? Theme.accent : Theme.muted)
                    }
                    .buttonStyle(.plain).help(isFavorite ? "Main account" : "Make this the main account")
                    .padding(.trailing, 14)
                }
                Button { Terminal.run(account.launch) } label: {
                    Text(">_").font(Theme.mono(12, .bold)).foregroundStyle(Theme.peach)
                }
                .buttonStyle(.plain).help("Open \(account.launch) in Terminal")
            }
            .padding(.bottom, account.windows.isEmpty && account.note == nil ? 0 : 16)

            VStack(spacing: 13) {
                ForEach(account.windows, id: \.self) { w in
                    HStack(spacing: 0) {
                        Text(w.label).font(Theme.mono(12)).foregroundStyle(Theme.text).frame(width: 74, alignment: .leading)
                        UsageBar(window: w, showPace: w.label == "Weekly" && w.remaining > 0).frame(height: 14)
                        Text(w.remaining > 0 ? Format.duration(w.remaining) : "–").font(Theme.mono(12)).foregroundStyle(Theme.muted)
                            .frame(width: 58, alignment: .trailing)
                    }
                    .help("\(Int(w.usedPercent.rounded())) % used · resets \(w.resetsAt.formatted(date: .abbreviated, time: .shortened))")
                }
                if account.windows.isEmpty && account.note == nil {
                    Text("No usage yet").font(Theme.mono(11)).foregroundStyle(Theme.muted).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            if let note = account.note {
                Text(note).font(Theme.mono(11)).foregroundStyle(Theme.muted).padding(.top, 14)
            }
        }
        .contentShape(Rectangle())
        .onHover { hover = $0 }
    }

    private var subtitle: String {
        [account.label.capitalized, account.plan].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    @ViewBuilder private var logo: some View {
        switch account.provider {
        case .claude: ClaudeLogo().fill(Theme.claude)
        case .codex: CodexLogo()
        }
    }
}

struct UsageBar: View {
    let window: Window
    let showPace: Bool

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, mid = geo.size.height / 2
            let fraction = min(1, max(0, window.usedPercent / 100))
            let color = window.usedPercent >= 90 ? Theme.red : Theme.peach
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.track).frame(height: 4).position(x: w / 2, y: mid)
                Capsule().fill(color).frame(width: max(5, w * fraction), height: 5)
                    .position(x: max(5, w * fraction) / 2, y: mid)
                if showPace && window.usedPercent < 90 {
                    // Where usage would be at an even pace through the window.
                    RoundedRectangle(cornerRadius: 1).fill(Theme.peach)
                        .frame(width: 2, height: 13).position(x: max(1, w * window.pace), y: mid)
                }
            }
        }
        .padding(.trailing, 10)
    }
}

// MARK: - Drawn icons

struct ClaudeLogo: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let c = CGPoint(x: r.midX, y: r.midY), outer = r.width / 2, inner = r.width * 0.08
        for i in 0..<12 {
            let a = Double(i) / 12 * 2 * .pi + (i.isMultiple(of: 2) ? 0 : 0.12)
            let len = outer * (i.isMultiple(of: 3) ? 1 : 0.82)
            let dir = CGPoint(x: cos(a), y: sin(a)), side = CGPoint(x: -sin(a), y: cos(a))
            let width = r.width * 0.055
            p.move(to: CGPoint(x: c.x + dir.x * inner + side.x * width, y: c.y + dir.y * inner + side.y * width))
            p.addLine(to: CGPoint(x: c.x + dir.x * len, y: c.y + dir.y * len))
            p.addLine(to: CGPoint(x: c.x + dir.x * inner - side.x * width, y: c.y + dir.y * inner - side.y * width))
            p.closeSubpath()
        }
        return p
    }
}

struct CodexLogo: View {
    var body: some View {
        ZStack {
            Image(systemName: "cloud.fill").resizable().scaledToFit().foregroundStyle(.white)
            Text(">_").font(.system(size: 7, weight: .heavy, design: .monospaced)).foregroundStyle(.black).offset(y: 1.5)
        }
    }
}

struct RobotIcon: View {
    let color: Color
    var body: some View {
        GeometryReader { g in
            let s = g.size.width
            ZStack {
                Circle().fill(color).frame(width: s * 0.16).position(x: s / 2, y: s * 0.09)
                Rectangle().fill(color).frame(width: s * 0.06, height: s * 0.16).position(x: s / 2, y: s * 0.2)
                Capsule().fill(color).frame(width: s * 0.12, height: s * 0.26).position(x: s * 0.06, y: s * 0.6)
                Capsule().fill(color).frame(width: s * 0.12, height: s * 0.26).position(x: s * 0.94, y: s * 0.6)
                RoundedRectangle(cornerRadius: s * 0.22).fill(color).frame(width: s * 0.8, height: s * 0.62).position(x: s / 2, y: s * 0.6)
                RoundedRectangle(cornerRadius: s * 0.14).fill(Theme.background).frame(width: s * 0.6, height: s * 0.34).position(x: s / 2, y: s * 0.58)
                Circle().fill(color).frame(width: s * 0.1).position(x: s * 0.38, y: s * 0.56)
                Circle().fill(color).frame(width: s * 0.1).position(x: s * 0.62, y: s * 0.56)
            }
        }
    }
}
