import SwiftUI

public enum AccentTheme: String, CaseIterable, Identifiable {
    case emerald, amber, sapphire, amethyst, ruby

    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .emerald: return "Émeraude"
        case .amber: return "Ambre"
        case .sapphire: return "Saphir"
        case .amethyst: return "Améthyste"
        case .ruby: return "Rubis"
        }
    }

    public var color: Color {
        switch self {
        case .emerald: return Color(red: 0.05, green: 0.47, blue: 0.33)
        case .amber: return Color(red: 0.72, green: 0.32, blue: 0.10)
        case .sapphire: return Color(red: 0.12, green: 0.37, blue: 0.78)
        case .amethyst: return Color(red: 0.45, green: 0.28, blue: 0.76)
        case .ruby: return Color(red: 0.74, green: 0.14, blue: 0.30)
        }
    }
}

/// Fond teinté par la couleur choisie, avec une grande courbe : rien n'est carré.
struct Backdrop: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack(alignment: .top) {
            Color(uiColor: .systemGroupedBackground)
            Rectangle().fill(.tint).opacity(scheme == .dark ? 0.12 : 0.09)
            Ellipse().fill(.tint).opacity(scheme == .dark ? 0.22 : 0.14)
                .frame(width: 720, height: 460).offset(x: 90, y: -270)
        }
        .ignoresSafeArea()
    }
}

struct Card: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }
}

extension View {
    func card() -> some View { modifier(Card()) }
}

struct PillButton: ButtonStyle {
    var filled = true
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: 54)
            .foregroundStyle(filled ? AnyShapeStyle(.white) : AnyShapeStyle(.tint))
            .background { if filled { Capsule().fill(.tint) } else { Capsule().fill(Color(uiColor: .secondarySystemGroupedBackground)) } }
            .opacity(!enabled ? 0.4 : configuration.isPressed ? 0.75 : 1)
    }
}

/// Pastille d'un compte : son initiale, sa couleur, toujours la même.
struct Badge: View {
    let title: String
    var type = "login"
    var size: CGFloat = 46

    private static let colors: [Color] = [
        Color(red: 0.80, green: 0.24, blue: 0.27), Color(red: 0.78, green: 0.38, blue: 0.08), Color(red: 0.13, green: 0.50, blue: 0.35),
        Color(red: 0.07, green: 0.48, blue: 0.55), Color(red: 0.18, green: 0.39, blue: 0.78), Color(red: 0.44, green: 0.30, blue: 0.75), Color(red: 0.72, green: 0.22, blue: 0.52)
    ]

    private var color: Color {
        Self.colors[title.unicodeScalars.reduce(0) { ($0 * 31 + Int($1.value)) % 9973 } % Self.colors.count]
    }

    var body: some View {
        Circle().fill(color).frame(width: size, height: size)
            .overlay {
                Group {
                    if type != "login", let icon = Template.basics.first(where: { $0.type == type })?.icon {
                        Image(systemName: icon).font(.system(size: size * 0.4, weight: .semibold))
                    } else {
                        Text(title.first.map { String($0).uppercased() } ?? "?").font(.system(size: size * 0.46, weight: .bold, design: .rounded))
                    }
                }
                .foregroundStyle(.white)
            }
            .accessibilityHidden(true)
    }
}

/// Code à usage unique avec son temps restant.
struct OTPView: View {
    let otp: OTP
    var large = false
    let copy: (String) -> Void

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { time in
            let code = otp.code(at: time.date), left = otp.remaining(at: time.date)
            Button { copy(code) } label: {
                HStack(spacing: 12) {
                    Text(String(code.prefix(code.count / 2)) + " " + String(code.suffix(code.count - code.count / 2)))
                        .font(.system(large ? .largeTitle : .title3, design: .rounded).weight(.bold).monospacedDigit())
                        .foregroundStyle(left < 6 ? AnyShapeStyle(.red) : AnyShapeStyle(.tint))
                    if large { Spacer() }
                    ZStack {
                        Circle().stroke(.tint.opacity(0.2), lineWidth: 3)
                        Circle().trim(from: 0, to: left / Double(otp.period)).stroke(.tint, style: StrokeStyle(lineWidth: 3, lineCap: .round)).rotationEffect(.degrees(-90))
                        if large { Text("\(Int(left.rounded(.up)))").font(.footnote.monospacedDigit().weight(.semibold)) }
                    }
                    .frame(width: large ? 38 : 20, height: large ? 38 : 20)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Code \(code), copier")
        }
    }
}
