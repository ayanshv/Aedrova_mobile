import SwiftUI
import UIKit

/// One type scale for the whole app. Every size follows Dynamic Type.
enum MobileType {
    /// Titles use Plus Jakarta Sans; everything else stays on the system font.
    static let titleFamily = "Plus Jakarta Sans"
    static let screenTitle = Font.custom(titleFamily, size: 34, relativeTo: .largeTitle).weight(.bold)
    static let workspaceTitle = Font.custom(titleFamily, size: 22, relativeTo: .title2).weight(.bold)
    static let headerTitle = Font.custom(titleFamily, size: 17, relativeTo: .headline).weight(.bold)
    static func initials(_ size: CGFloat) -> Font { .custom(titleFamily, size: size).weight(.bold) }
    static let rowTitle = Font.system(.callout, weight: .medium)
    static let message = Font.system(.callout)
    static let author = Font.system(.subheadline, weight: .semibold)
    static let meta = Font.system(.caption2, weight: .medium)
    static let label = Font.system(.footnote, weight: .semibold)
    static let reaction = Font.system(.footnote, weight: .medium)
}

enum MobileTheme {
    static let canvas = adaptive(0xEEF2F9, 0x1B1B1B)
    static let surface = adaptive(0xFFFFFF, 0x222222)
    static let control = adaptive(0xE3EAF6, 0x292929)
    static let line = adaptive(0xDCE3F0, 0x444444)
    static let ink = adaptive(0x20242C, 0xF2F2F2)
    static let secondary = adaptive(0x414955, 0xBDBDBD)
    static let muted = adaptive(0x667180, 0xB0B0B0)
    static let accent = adaptive(0x246BFD, 0x246BFD)
    static let link = adaptive(0x1954D1, 0xA6C2FF)
    static let selection = adaptive(0xE2ECFF, 0x353535)

    private static func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((hex >> 16) & 255) / 255,
                           green: CGFloat((hex >> 8) & 255) / 255,
                           blue: CGFloat(hex & 255) / 255, alpha: 1)
        })
    }
}

extension View {
    func aedrovaScreen(_ color: Color = MobileTheme.canvas) -> some View {
        foregroundStyle(MobileTheme.ink)
            .background { color.ignoresSafeArea() }
            .toolbarBackground(color, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
    }

    /// The calm full-screen backdrop used by setup: the canvas with a soft blue and teal glow.
    func aedrovaZen() -> some View {
        foregroundStyle(MobileTheme.ink)
            .background { ZenBackdrop() }
            .toolbarBackground(.hidden, for: .navigationBar)
    }

    /// Rounded, inset groups on the tinted canvas, like the system Settings app.
    func aedrovaGroupedRows() -> some View {
        listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .tint(MobileTheme.link)
            .aedrovaScreen()
    }

    func aedrovaPanelRows() -> some View {
        listStyle(.plain)
            .scrollContentBackground(.hidden)
            .tint(MobileTheme.link)
            .aedrovaScreen()
    }
}

/// Liquid Glass on iOS 26 and later, with the earlier flat look as the fallback.
extension View {
    @ViewBuilder func aedrovaGlass<S: InsettableShape>(_ shape: S, tint: Color? = nil,
                                             interactive: Bool = false) -> some View {
        if #available(iOS 26, *) {
            modifier(GlassGloss(shape: shape))
                .glassEffect(glass(tint: tint, interactive: interactive), in: shape)
        } else {
            background(MobileTheme.canvas, in: shape)
                .overlay { shape.strokeBorder(MobileTheme.line, lineWidth: 1) }
        }
    }

    @ViewBuilder func aedrovaPrimaryButton() -> some View {
        if #available(iOS 26, *) { buttonStyle(.glassProminent) } else { buttonStyle(.borderedProminent) }
    }

    /// Chrome that floats over content on iOS 26 and stays a solid bar before it.
    @ViewBuilder func aedrovaBarBackground() -> some View {
        if #available(iOS 26, *) { self } else { background(MobileTheme.surface) }
    }
}

/// Dark surfaces give the system glass little light to catch, so dark mode adds its own:
/// a sheen from the top edge and a bright rim. Light mode is left to the system.
private struct GlassGloss<S: InsettableShape>: ViewModifier {
    let shape: S
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let dark = scheme == .dark
        // The sheen sits over the content, since tiles paint their own fill underneath the glass.
        content
            .overlay {
                shape.fill(LinearGradient(stops: [
                    .init(color: .white.opacity(0.17), location: 0),
                    .init(color: .white.opacity(0.06), location: 0.45),
                    .init(color: .white.opacity(0.02), location: 0.7),
                    .init(color: .white.opacity(0.08), location: 1)
                ], startPoint: .top, endPoint: .bottom))
                .opacity(dark ? 1 : 0)
                .allowsHitTesting(false)
            }
            .overlay {
                shape.strokeBorder(LinearGradient(stops: [
                    .init(color: .white.opacity(0.55), location: 0),
                    .init(color: .white.opacity(0.10), location: 0.4),
                    .init(color: .white.opacity(0.06), location: 0.65),
                    .init(color: .white.opacity(0.30), location: 1)
                ], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
                .opacity(dark ? 1 : 0)
                .allowsHitTesting(false)
            }
    }
}

@available(iOS 26, *)
private func glass(tint: Color?, interactive: Bool) -> Glass {
    var value = Glass.regular
    if let tint { value = value.tint(tint) }
    return interactive ? value.interactive() : value
}

struct AedrovaPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.78 : 1)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: configuration.isPressed ? 0.08 : 0.14),
                       value: configuration.isPressed)
    }
}

struct AedrovaLockup: View {
    var body: some View {
        HStack(spacing: 6) {
            Image("AedrovaMark").resizable().scaledToFit().frame(width: 25, height: 25)
            Image("AedrovaWordmark").resizable().scaledToFit().frame(width: 90)
        }
        .foregroundStyle(MobileTheme.ink)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Aedrova")
    }
}

struct AedrovaGlyph: View {
    let symbol: String
    var size: CGFloat = 38
    var highlighted = false

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.42, weight: .medium))
            .foregroundStyle(highlighted ? MobileTheme.link : MobileTheme.secondary)
            .frame(width: size, height: size)
            .background(highlighted ? MobileTheme.selection : MobileTheme.control,
                        in: RoundedRectangle(cornerRadius: size * 0.26))
            .accessibilityHidden(true)
    }
}

struct AedrovaInitials: View {
    let name: String
    var size: CGFloat = 38
    var emphasized = false

    var body: some View {
        let initials = name.split(whereSeparator: \.isWhitespace).prefix(2)
            .compactMap(\.first).map(String.init).joined().uppercased()
        Text(initials.isEmpty ? "?" : initials)
            .font(.system(size: size * 0.35, weight: .semibold))
            .foregroundStyle(emphasized ? MobileTheme.link : MobileTheme.secondary)
            .frame(width: size, height: size)
            .background(emphasized ? MobileTheme.selection : MobileTheme.control,
                        in: RoundedRectangle(cornerRadius: size * 0.28))
            .accessibilityHidden(true)
    }
}

struct AedrovaState: View {
    let title: String
    let detail: String
    let symbol: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            AedrovaGlyph(symbol: symbol, size: 40)
            Text(title).font(.headline)
            Text(detail).font(.subheadline).foregroundStyle(MobileTheme.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

struct AedrovaTextAction: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(MobileTheme.link)
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .background(MobileTheme.selection, in: RoundedRectangle(cornerRadius: 10))
            .opacity(configuration.isPressed ? 0.72 : 1)
    }
}


struct AedrovaActivityDots: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scene

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.045, paused: reduceMotion || scene != .active)) { time in
            HStack(spacing: 3) {
                ForEach(0..<3) { index in
                    let phase = time.date.timeIntervalSinceReferenceDate * 7 - Double(index) * 1.1
                    let lift = reduceMotion ? 0 : max(0, sin(phase))
                    Circle()
                        .fill(MobileTheme.muted)
                        .frame(width: 4, height: 4)
                        .offset(y: -CGFloat(lift) * 3)
                }
            }
        }
        .accessibilityHidden(true)
    }
}


/// Blue from the top left and teal from the top right, stronger in dark mode.
struct ZenBackdrop: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        ZStack(alignment: .top) {
            MobileTheme.canvas
            RadialGradient(colors: [Color(red: 0.30, green: 0.50, blue: 0.98).opacity(dark ? 0.20 : 0.16), .clear],
                           center: .topLeading, startRadius: 0, endRadius: 420)
            RadialGradient(colors: [Color(red: 0.25, green: 0.78, blue: 0.78).opacity(dark ? 0.14 : 0.12), .clear],
                           center: .topTrailing, startRadius: 0, endRadius: 380)
        }
        .ignoresSafeArea()
    }
}
