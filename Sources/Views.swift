import SwiftUI

// MARK: - Look: system font, system colours, popover material, light and dark

enum Theme {
    static let claude = Color(red: 0.85, green: 0.47, blue: 0.34)
    static let cornerRadius: CGFloat = 12
    static let width: CGFloat = 320

    static func barColor(_ percent: Double) -> Color {
        percent >= 90 ? .red : percent >= 75 ? .orange : .accentColor
    }
}

/// The translucent background of menu bar popovers.
struct VisualEffect: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .popover
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }
    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

// MARK: - Panel

struct PanelView: View {
    @ObservedObject var store: Store
    /// The picture renderer cannot draw the translucent material: it gets a plain window background.
    var solidBackground = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header.padding(.horizontal, 4).padding(.bottom, 2)
            ForEach(store.activeAccounts) { account in
                AccountCard(account: account, store: store)
            }
            if store.activeAccounts.isEmpty {
                Text("No account in use").font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity).padding(.vertical, 16)
            }
            inactiveSection
        }
        .padding(12)
        .frame(width: Theme.width)
        .background {
            if solidBackground { Color(nsColor: .windowBackgroundColor) } else { VisualEffect() }
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
            .strokeBorder(.primary.opacity(0.12), lineWidth: 0.5))
    }

    private var header: some View {
        HStack(spacing: 10) {
            RobotIcon(color: .white, face: .accentColor)
                .padding(5)
                .frame(width: 30, height: 30)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.accentColor.gradient))
            VStack(alignment: .leading, spacing: 1) {
                Text("Agents").font(.system(size: 13, weight: .semibold))
                Text("\(Format.tokens(store.tokensToday)) tokens today")
                    .font(.system(size: 11)).foregroundStyle(.secondary).monospacedDigit()
            }
            Spacer()
            IconButton(symbol: "plus", help: "Add a Claude account") { store.addAccount() }
            IconButton(symbol: "gearshape", help: "Settings") { store.showMenu() }
        }
    }

    @ViewBuilder private var inactiveSection: some View {
        let inactive = store.inactiveAccounts
        if !inactive.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) { store.showInactive.toggle() }
                } label: {
                    HStack(spacing: 5) {
                        Text("Inactive").font(.system(size: 11, weight: .semibold))
                        Text("\(inactive.count)").font(.system(size: 11)).monospacedDigit()
                        Spacer()
                        Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold))
                            .rotationEffect(.degrees(store.showInactive ? 90 : 0))
                    }
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6).padding(.vertical, 3)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Accounts marked inactive, or not used for two weeks. Using one again brings it back.")
                if store.showInactive {
                    ForEach(inactive) { account in
                        AccountCard(account: account, store: store, compact: true)
                    }
                }
            }
            .padding(.top, 2)
        }
    }
}

/// A borderless symbol button that shows a rounded highlight on hover, as in Control Center.
struct IconButton: View {
    let symbol: String
    let help: String
    var size: CGFloat = 13
    var tint: Color = .secondary
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .medium))
                .foregroundStyle(tint)
                .frame(width: 24, height: 24)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(.primary.opacity(hover ? 0.1 : 0)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .onHover { hover = $0 }
    }
}

// MARK: - Account

struct AccountCard: View {
    let account: Account
    @ObservedObject var store: Store
    var compact = false
    @State private var hover = false

    var isFavorite: Bool { store.favorite == account.id }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                logo.frame(width: 16, height: 16)
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 4) {
                        Text(account.provider == .claude ? "Claude" : "Codex").font(.system(size: 13, weight: .semibold))
                        if isFavorite && !compact {
                            Image(systemName: "star.fill").font(.system(size: 9)).foregroundStyle(.yellow)
                                .help("Main account")
                        }
                        if let stale = account.staleReason, !compact {
                            Image(systemName: "info.circle").font(.system(size: 10)).foregroundStyle(.secondary).help(stale)
                        }
                    }
                    Text(compact ? "\(subtitle) · \(lastUsed)" : subtitle)
                        .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 4)
                if hover {
                    IconButton(symbol: compact ? "eye" : "eye.slash", help: compact ? "Mark as active" : "Mark as inactive", size: 11) {
                        withAnimation(.easeInOut(duration: 0.15)) { store.setInactive(account, !compact) }
                    }
                    if !compact && account.provider == .claude && !isFavorite {
                        IconButton(symbol: "star", help: "Make this the main account", size: 11) { store.favorite = account.id }
                    }
                }
                IconButton(symbol: "terminal", help: "Open \(account.launch) in \(Opener.current.title)", size: 12, tint: .primary) {
                    Launcher.open(account.launch, title: account.provider == .claude ? "Claude Code · \(account.label)" : "Codex")
                }
            }

            if !compact {
                ForEach(account.windows, id: \.self) { w in
                    UsageRow(window: w)
                }
                if account.windows.isEmpty && account.note == nil {
                    Text("No usage yet").font(.system(size: 11)).foregroundStyle(.secondary)
                }
                if let note = account.note {
                    Text(note).font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, compact ? 8 : 11)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.primary.opacity(hover ? 0.08 : 0.05)))
        .opacity(compact ? 0.75 : 1)
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .contextMenu {
            Button(compact ? "Mark as Active" : "Mark as Inactive") { store.setInactive(account, !compact) }
            if account.provider == .claude && !isFavorite { Button("Make Main Account") { store.favorite = account.id } }
            Button("Open in \(Opener.current.title)") {
                Launcher.open(account.launch, title: account.provider == .claude ? "Claude Code · \(account.label)" : "Codex")
            }
        }
    }

    private var lastUsed: String {
        guard let at = account.updatedAt else { return "never used" }
        return "last used \(at.formatted(.dateTime.day().month()))"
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

struct UsageRow: View {
    let window: Window

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(window.label).font(.system(size: 11))
                Spacer()
                Text("\(Int(window.usedPercent.rounded())) %").font(.system(size: 11, weight: .medium)).monospacedDigit()
                Text(window.remaining > 0 ? "· \(Format.duration(window.remaining))" : "· reset")
                    .font(.system(size: 11)).foregroundStyle(.secondary).monospacedDigit()
            }
            UsageBar(window: window, showPace: window.label == "Weekly" && window.remaining > 0).frame(height: 6)
        }
        .help("Resets \(window.resetsAt.formatted(date: .abbreviated, time: .shortened))")
    }
}

struct UsageBar: View {
    let window: Window
    let showPace: Bool

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let fraction = min(1, max(0, window.usedPercent / 100))
            ZStack(alignment: .leading) {
                Capsule().fill(.primary.opacity(0.1))
                Capsule().fill(Theme.barColor(window.usedPercent).gradient).frame(width: max(h, w * fraction))
                if showPace {
                    // Where usage would be at an even pace through the window.
                    Capsule().fill(.primary.opacity(0.45)).frame(width: 2, height: h + 4)
                        .offset(x: min(w - 2, max(0, w * window.pace - 1)))
                }
            }
        }
        .help("The mark shows where an even pace through the week would be")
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
        Image(systemName: "apple.terminal.on.rectangle.fill").resizable().scaledToFit().foregroundStyle(.primary)
    }
}

struct RobotIcon: View {
    let color: Color
    var face: Color = .black

    var body: some View {
        GeometryReader { g in
            let s = g.size.width
            ZStack {
                Circle().fill(color).frame(width: s * 0.16).position(x: s / 2, y: s * 0.09)
                Rectangle().fill(color).frame(width: s * 0.06, height: s * 0.16).position(x: s / 2, y: s * 0.2)
                Capsule().fill(color).frame(width: s * 0.12, height: s * 0.26).position(x: s * 0.06, y: s * 0.6)
                Capsule().fill(color).frame(width: s * 0.12, height: s * 0.26).position(x: s * 0.94, y: s * 0.6)
                RoundedRectangle(cornerRadius: s * 0.22).fill(color).frame(width: s * 0.8, height: s * 0.62).position(x: s / 2, y: s * 0.6)
                RoundedRectangle(cornerRadius: s * 0.14).fill(face).frame(width: s * 0.6, height: s * 0.34).position(x: s / 2, y: s * 0.58)
                Circle().fill(color).frame(width: s * 0.1).position(x: s * 0.38, y: s * 0.56)
                Circle().fill(color).frame(width: s * 0.1).position(x: s * 0.62, y: s * 0.56)
            }
        }
    }
}
