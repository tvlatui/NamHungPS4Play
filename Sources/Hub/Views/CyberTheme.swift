import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

// MARK: - 8 Selectable App Themes (Cyberpunk 2077 is default & saved as theme-cyberpunk-v1)
enum AppTheme: String, CaseIterable, Identifiable {
    case cyberpunk    = "cyberpunk"
    case liquidGlass  = "liquidGlass"
    case tesla        = "tesla"
    case nothing      = "nothing"
    case daylight     = "daylight"
    case ps5          = "ps5"
    case pipboy       = "pipboy"
    case luxuryGold   = "luxuryGold"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .cyberpunk:   return "Cyberpunk 2077"
        case .liquidGlass: return "Liquid Glass"
        case .tesla:       return "Tesla Blueprint"
        case .nothing:     return "Nothing OS"
        case .daylight:    return "Daylight Minimal"
        case .ps5:         return "PS5 Aura"
        case .pipboy:      return "Pip-Boy CRT"
        case .luxuryGold:  return "Luxury Gold"
        }
    }

    var shortDesc: String {
        switch self {
        case .cyberpunk:   return "Neon vát góc · OLED tối"
        case .liquidGlass: return "Kính mờ iOS 26 · Bo mềm"
        case .tesla:       return "Carbon tối giản · Blueprint"
        case .nothing:     return "OLED đen · Dot-Matrix"
        case .daylight:    return "Nền kem sáng · Mặc định"
        case .ps5:         return "Xanh Cobalt · DualSense"
        case .pipboy:      return "Terminal xanh · Fallout"
        case .luxuryGold:  return "Đen nhung · Vàng kim"
        }
    }

    var icon: String {
        switch self {
        case .cyberpunk:   return "bolt.horizontal.fill"
        case .liquidGlass: return "drop.fill"
        case .tesla:       return "car.fill"
        case .nothing:     return "circle.grid.3x3.fill"
        case .daylight:    return "sun.max.fill"
        case .ps5:         return "gamecontroller.fill"
        case .pipboy:      return "terminal.fill"
        case .luxuryGold:  return "crown.fill"
        }
    }

    var usesChamfer: Bool {
        self == .cyberpunk || self == .pipboy
    }

    var cornerRadiusFactor: CGFloat {
        switch self {
        case .cyberpunk, .pipboy: return 0
        case .tesla:              return 0.7
        case .luxuryGold:         return 1.15
        case .liquidGlass:        return 1.45
        case .nothing, .daylight, .ps5: return 1.25
        }
    }

    var hasGlitchHeader: Bool {
        self == .cyberpunk
    }

    var scanlineStrength: Double {
        switch self {
        case .cyberpunk: return 1.0
        case .pipboy:    return 1.6
        default:         return 0.0
        }
    }

    var isLightBackdrop: Bool {
        self == .daylight
    }

    var swatches: [Color] {
        let p = palette
        return [p.bg, p.cyan, p.magenta, p.yellow]
    }

    var palette: ThemePalette {
        switch self {
        case .cyberpunk:
            return ThemePalette(
                bg:          Color(red: 0.027, green: 0.016, blue: 0.059), // #07040F
                cardBg:      Color(red: 0.051, green: 0.039, blue: 0.122), // #0D0A1F
                cardAlt:     Color(red: 0.059, green: 0.063, blue: 0.188), // #0F1030
                panelFill:   Color(red: 0.043, green: 0.137, blue: 0.278), // #0B2347
                cardBorder:  Color(red: 0.000, green: 0.941, blue: 1.000).opacity(0.45),
                magenta:     Color(red: 1.000, green: 0.169, blue: 0.839), // #FF2BD6
                cyan:        Color(red: 0.000, green: 0.941, blue: 1.000), // #00F0FF
                yellow:      Color(red: 0.988, green: 0.933, blue: 0.039), // #FCEE0A
                green:       Color(red: 0.224, green: 1.000, blue: 0.533), // #39FF88
                orange:      Color(red: 1.000, green: 0.624, blue: 0.110), // #FF9F1C
                red:         Color(red: 1.000, green: 0.200, blue: 0.333), // #FF3355
                muted:       Color(red: 0.663, green: 0.647, blue: 0.788), // #A9A5C9
                softText:    Color(red: 0.914, green: 0.902, blue: 1.000), // #E9E6FF
                textPrimary: .white,
                headerInk:   .white
            )
        case .liquidGlass:
            // Duotone: Ice Sky (#38BDF8) + Soft Sky (#7DD3FC) with uniform frosted white border
            return ThemePalette(
                bg:          Color(red: 0.055, green: 0.085, blue: 0.165), // #0E162A
                cardBg:      Color(red: 0.110, green: 0.160, blue: 0.265),
                cardAlt:     Color(red: 0.140, green: 0.205, blue: 0.330),
                panelFill:   Color(red: 0.080, green: 0.220, blue: 0.380),
                cardBorder:  Color.white.opacity(0.18),
                magenta:     Color(red: 0.490, green: 0.827, blue: 0.988), // #7DD3FC
                cyan:        Color(red: 0.220, green: 0.741, blue: 0.973), // #38BDF8
                yellow:      Color(red: 0.729, green: 0.902, blue: 0.992), // #BAE6FD
                green:       Color(red: 0.369, green: 0.918, blue: 0.831), // #5EEAD4
                orange:      Color(red: 0.490, green: 0.827, blue: 0.988), // #7DD3FC
                red:         Color(red: 0.973, green: 0.443, blue: 0.443), // #F87171
                muted:       Color(red: 0.620, green: 0.730, blue: 0.860),
                softText:    Color(red: 0.930, green: 0.960, blue: 1.000),
                textPrimary: .white,
                headerInk:   .white
            )
        case .tesla:
            // Duotone: Electric Blue (#38BDF8) + Steel Silver (#94A3B8) with uniform steel border
            return ThemePalette(
                bg:          Color(red: 0.043, green: 0.055, blue: 0.078), // #0B0E14
                cardBg:      Color(red: 0.078, green: 0.094, blue: 0.125), // #141820
                cardAlt:     Color(red: 0.105, green: 0.125, blue: 0.165),
                panelFill:   Color(red: 0.060, green: 0.145, blue: 0.245),
                cardBorder:  Color(red: 0.220, green: 0.260, blue: 0.330),
                magenta:     Color(red: 0.580, green: 0.639, blue: 0.722), // #94A3B8 Steel Silver
                cyan:        Color(red: 0.220, green: 0.741, blue: 0.973), // #38BDF8 Electric Blue
                yellow:      Color(red: 0.886, green: 0.910, blue: 0.941), // #E2E8F0 Silver Highlight
                green:       Color(red: 0.204, green: 0.827, blue: 0.600), // #34D399 Subtle EV Green
                orange:      Color(red: 0.580, green: 0.639, blue: 0.722), // #94A3B8
                red:         Color(red: 0.937, green: 0.267, blue: 0.267), // #EF4444
                muted:       Color(red: 0.540, green: 0.595, blue: 0.675),
                softText:    Color(red: 0.920, green: 0.940, blue: 0.970),
                textPrimary: .white,
                headerInk:   .white
            )
        case .nothing:
            // Monochromatic Industrial OLED: Crisp White (#F4F4F6) + Gray (#A1A1AA) + Signature Nothing Red-Orange (#FF2E00)
            return ThemePalette(
                bg:          Color(red: 0.000, green: 0.000, blue: 0.000), // #000000
                cardBg:      Color(red: 0.067, green: 0.067, blue: 0.075), // #111113
                cardAlt:     Color(red: 0.102, green: 0.102, blue: 0.114),
                panelFill:   Color(red: 0.110, green: 0.110, blue: 0.125),
                cardBorder:  Color.white.opacity(0.18),
                magenta:     Color(red: 0.631, green: 0.631, blue: 0.667), // #A1A1AA
                cyan:        Color(red: 0.957, green: 0.957, blue: 0.965), // #F4F4F6
                yellow:      Color(red: 1.000, green: 0.180, blue: 0.000), // #FF2E00 Signature
                green:       Color(red: 0.894, green: 0.894, blue: 0.910), // #E4E4E7
                orange:      Color(red: 1.000, green: 0.180, blue: 0.000), // #FF2E00
                red:         Color(red: 1.000, green: 0.180, blue: 0.000), // #FF2E00
                muted:       Color(red: 0.520, green: 0.520, blue: 0.555),
                softText:    Color(red: 0.894, green: 0.894, blue: 0.910),
                textPrimary: .white,
                headerInk:   .white
            )
        case .daylight:
            // True 100% Light Mode: Cream #F4F1EA + White #FFFFFF Cards + Charcoal Text + Sun Amber (#D97706) & Deep Sky (#0284C7)
            return ThemePalette(
                bg:          Color(red: 0.957, green: 0.945, blue: 0.918), // #F4F1EA
                cardBg:      Color(red: 1.000, green: 1.000, blue: 1.000), // #FFFFFF
                cardAlt:     Color(red: 0.937, green: 0.925, blue: 0.898), // #EFECE5
                panelFill:   Color(red: 0.878, green: 0.949, blue: 0.996), // #E0F2FE
                cardBorder:  Color.black.opacity(0.10),                    // Warm stone border
                magenta:     Color(red: 0.012, green: 0.412, blue: 0.631), // #0369A1 Slate Blue
                cyan:        Color(red: 0.008, green: 0.518, blue: 0.780), // #0284C7 Deep Sky Blue
                yellow:      Color(red: 0.851, green: 0.467, blue: 0.024), // #D97706 Sun Amber
                green:       Color(red: 0.020, green: 0.588, blue: 0.412), // #059669 Emerald
                orange:      Color(red: 0.851, green: 0.467, blue: 0.024), // #D97706 Sun Amber
                red:         Color(red: 0.863, green: 0.149, blue: 0.149), // #DC2626 Alert Red
                muted:       Color(red: 0.420, green: 0.460, blue: 0.530),
                softText:    Color(red: 0.200, green: 0.240, blue: 0.300),
                textPrimary: Color(red: 0.070, green: 0.090, blue: 0.130),
                headerInk:   Color(red: 0.070, green: 0.090, blue: 0.130)
            )
        case .ps5:
            // Duotone Cobalt Aura: PlayStation Blue (#2563EB) + DualSense Blue (#60A5FA)
            return ThemePalette(
                bg:          Color(red: 0.020, green: 0.039, blue: 0.110), // #050A1C
                cardBg:      Color(red: 0.047, green: 0.082, blue: 0.200), // #0C1533
                cardAlt:     Color(red: 0.067, green: 0.118, blue: 0.278),
                panelFill:   Color(red: 0.024, green: 0.165, blue: 0.400),
                cardBorder:  Color(red: 0.180, green: 0.320, blue: 0.650),
                magenta:     Color(red: 0.376, green: 0.647, blue: 0.980), // #60A5FA DualSense Blue
                cyan:        Color(red: 0.231, green: 0.510, blue: 0.965), // #3B82F6
                yellow:      Color(red: 0.576, green: 0.773, blue: 0.992), // #93C5FD Ice DualSense
                green:       Color(red: 0.220, green: 0.741, blue: 0.973), // #38BDF8
                orange:      Color(red: 0.376, green: 0.647, blue: 0.980), // #60A5FA
                red:         Color(red: 0.973, green: 0.443, blue: 0.443), // #F87171
                muted:       Color(red: 0.560, green: 0.675, blue: 0.870),
                softText:    Color(red: 0.910, green: 0.950, blue: 1.000),
                textPrimary: .white,
                headerInk:   .white
            )
        case .pipboy:
            // Monochrome Phosphor Green CRT (#39FF14 & #22C55E)
            return ThemePalette(
                bg:          Color(red: 0.012, green: 0.043, blue: 0.020), // #030B05
                cardBg:      Color(red: 0.024, green: 0.086, blue: 0.039), // #06160A
                cardAlt:     Color(red: 0.039, green: 0.125, blue: 0.059),
                panelFill:   Color(red: 0.035, green: 0.155, blue: 0.065),
                cardBorder:  Color(red: 0.133, green: 0.773, blue: 0.369).opacity(0.45),
                magenta:     Color(red: 0.133, green: 0.773, blue: 0.369), // #22C55E
                cyan:        Color(red: 0.224, green: 1.000, blue: 0.078), // #39FF14
                yellow:      Color(red: 0.525, green: 0.937, blue: 0.675), // #86EFAC
                green:       Color(red: 0.224, green: 1.000, blue: 0.078), // #39FF14
                orange:      Color(red: 0.133, green: 0.773, blue: 0.369), // #22C55E
                red:         Color(red: 0.980, green: 0.749, blue: 0.141), // CRT Amber Warning
                muted:       Color(red: 0.220, green: 0.640, blue: 0.280),
                softText:    Color(red: 0.720, green: 1.000, blue: 0.740),
                textPrimary: Color(red: 0.720, green: 1.000, blue: 0.740),
                headerInk:   Color(red: 0.450, green: 1.000, blue: 0.380)
            )
        case .luxuryGold:
            // Velvet Noir + Champagne Gold (#D4AF37), Luminous Gold (#F5D061) & Bronze (#C59B27)
            return ThemePalette(
                bg:          Color(red: 0.039, green: 0.035, blue: 0.031), // #0A0908
                cardBg:      Color(red: 0.082, green: 0.075, blue: 0.063), // #151310
                cardAlt:     Color(red: 0.118, green: 0.106, blue: 0.086),
                panelFill:   Color(red: 0.145, green: 0.122, blue: 0.075),
                cardBorder:  Color(red: 0.831, green: 0.686, blue: 0.216).opacity(0.35),
                magenta:     Color(red: 0.831, green: 0.686, blue: 0.216), // #D4AF37 Champagne Gold
                cyan:        Color(red: 0.961, green: 0.816, blue: 0.380), // #F5D061 Luminous Gold
                yellow:      Color(red: 0.992, green: 0.902, blue: 0.541), // #FDE68A
                green:       Color(red: 0.831, green: 0.686, blue: 0.216), // #D4AF37
                orange:      Color(red: 0.773, green: 0.608, blue: 0.153), // #C59B27 Burnished Bronze
                red:         Color(red: 0.860, green: 0.280, blue: 0.320), // Ruby Red
                muted:       Color(red: 0.660, green: 0.610, blue: 0.520),
                softText:    Color(red: 0.960, green: 0.930, blue: 0.860),
                textPrimary: Color(red: 0.988, green: 0.955, blue: 0.875),
                headerInk:   Color(red: 0.988, green: 0.910, blue: 0.660)
            )
        }
    }
}

struct ThemePalette {
    let bg: Color
    let cardBg: Color
    let cardAlt: Color
    let panelFill: Color
    let cardBorder: Color
    let magenta: Color
    let cyan: Color
    let yellow: Color
    let green: Color
    let orange: Color
    let red: Color
    let muted: Color
    let softText: Color
    let textPrimary: Color
    let headerInk: Color
}

enum AppThemeManager {
    static var current: AppTheme = {
        let saved = UserDefaults.standard.string(forKey: "nh_hub_theme") ?? AppTheme.cyberpunk.rawValue
        return AppTheme(rawValue: saved) ?? .cyberpunk
    }()
}

// MARK: - Dynamic Design System (all views react automatically when AppTheme changes)
enum CyberTheme {
    static var bg: Color          { AppThemeManager.current.palette.bg }
    static var cardBg: Color      { AppThemeManager.current.palette.cardBg }
    static var cardAlt: Color     { AppThemeManager.current.palette.cardAlt }
    static var panelFill: Color   { AppThemeManager.current.palette.panelFill }
    static var cardBorder: Color  { AppThemeManager.current.palette.cardBorder }
    static var magenta: Color     { AppThemeManager.current.palette.magenta }
    static var cyan: Color        { AppThemeManager.current.palette.cyan }
    static var yellow: Color      { AppThemeManager.current.palette.yellow }
    static var green: Color       { AppThemeManager.current.palette.green }
    static var orange: Color      { AppThemeManager.current.palette.orange }
    static var red: Color         { AppThemeManager.current.palette.red }
    static var muted: Color       { AppThemeManager.current.palette.muted }
    static var softText: Color    { AppThemeManager.current.palette.softText }
    static var textPrimary: Color { AppThemeManager.current.palette.textPrimary }
    static var headerInk: Color   { AppThemeManager.current.palette.headerInk }
}

// MARK: - CRT Scanlines Overlay (active on Cyberpunk & Pip-Boy, clean off on others)
struct CyberScanlines: View {
    var opacity: Double = 0.14

    var body: some View {
        let strength = AppThemeManager.current.scanlineStrength
        if strength > 0 {
            Canvas { ctx, size in
                var y: CGFloat = 0
                while y < size.height {
                    ctx.fill(
                        Path(CGRect(x: 0, y: y, width: size.width, height: 1)),
                        with: .color(.black.opacity(min(0.4, opacity * strength)))
                    )
                    y += 3
                }
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
        }
    }
}

// MARK: - Adaptive Hero Header (RGB Glitch on Cyberpunk, Clean/CRT/Luxury on other themes)
struct CyberGlitchHeader: View {
    let nodeTag: String
    let statusText: String
    let statusColor: Color
    let title: String
    let subtitle: String
    var subtitleColor: Color = CyberTheme.yellow

    var body: some View {
        let theme = AppThemeManager.current
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(nodeTag)
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .tracking(1.1)
                    .foregroundStyle(theme.isLightBackdrop ? CyberTheme.headerInk.opacity(0.65) : CyberTheme.cyan)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text(statusText)
                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                    .tracking(0.8)
                    .foregroundStyle(statusColor)
                    .lineLimit(1)
            }

            ZStack(alignment: .leading) {
                if theme.hasGlitchHeader {
                    Text(title)
                        .font(.system(size: 30, weight: .black, design: .rounded))
                        .tracking(0.8)
                        .foregroundStyle(CyberTheme.magenta.opacity(0.85))
                        .offset(x: 1.8, y: 0)
                    Text(title)
                        .font(.system(size: 30, weight: .black, design: .rounded))
                        .tracking(0.8)
                        .foregroundStyle(CyberTheme.cyan.opacity(0.85))
                        .offset(x: -1.8, y: 0)
                }
                Text(title)
                    .font(.system(size: 30, weight: .black, design: theme == .pipboy || theme == .nothing ? .monospaced : .rounded))
                    .tracking(theme == .nothing ? 2.2 : 0.8)
                    .foregroundStyle(CyberTheme.headerInk)
                    .shadow(color: theme.hasGlitchHeader ? CyberTheme.magenta.opacity(0.55) : (theme == .pipboy ? CyberTheme.green.opacity(0.5) : .clear), radius: 10)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.72)

            Text(subtitle)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .tracking(0.8)
                .foregroundStyle(theme.isLightBackdrop ? CyberTheme.headerInk.opacity(0.75) : subtitleColor)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }
}

// MARK: - Neon Accent Section Header
struct CyberSectionHeader: View {
    let title: String
    var trailing: String? = nil
    var accent: Color = CyberTheme.cyan

    var body: some View {
        let isLight = AppThemeManager.current.isLightBackdrop
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 1.5)
                .fill(accent)
                .frame(width: 3, height: 13)
                .shadow(color: isLight ? .clear : accent.opacity(0.8), radius: 4)
            Text(title)
                .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                .tracking(1.0)
                .foregroundStyle(isLight ? CyberTheme.headerInk.opacity(0.85) : accent)
                .textCase(.uppercase)
            Spacer()
            if let trailing {
                Text(trailing)
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced).monospacedDigit())
                    .foregroundStyle(isLight ? CyberTheme.headerInk.opacity(0.55) : CyberTheme.muted)
            }
        }
        .padding(.horizontal, 2)
    }
}

// MARK: - Adaptive Card Container (Chamfered / Liquid Glass / Tesla / Nothing / Daylight / Luxury)
struct CyberPanelCard<Content: View>: View {
    var accent: Color = CyberTheme.cyan
    var cut: CGFloat = 14
    var glow: Bool = false
    var paddingH: CGFloat = 14
    var paddingV: CGFloat = 14
    @ViewBuilder let content: () -> Content

    var body: some View {
        let theme = AppThemeManager.current
        let strokeColor: Color = (theme == .cyberpunk || glow)
            ? accent.opacity(glow ? 0.85 : 0.45)
            : CyberTheme.cardBorder
        let cardOpacity: Double = theme == .liquidGlass ? 0.72 : (theme == .daylight ? 0.98 : 0.94)

        content()
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, paddingH)
            .padding(.vertical, paddingV)
            .background(
                ZStack {
                    CyberChamferShape(cut: cut)
                        .fill(CyberTheme.cardBg.opacity(cardOpacity))
                    if theme == .liquidGlass {
                        CyberChamferShape(cut: cut)
                            .fill(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.10), .clear, accent.opacity(0.08)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                    } else if theme != .nothing && theme != .daylight {
                        CyberChamferShape(cut: cut)
                            .fill(
                                RadialGradient(
                                    colors: [accent.opacity(glow ? 0.14 : 0.08), .clear],
                                    center: .topTrailing,
                                    startRadius: 4,
                                    endRadius: 160
                                )
                            )
                    }
                }
            )
            .overlay(
                CyberChamferShape(cut: cut)
                    .stroke(strokeColor, lineWidth: glow ? 1.4 : 1.0)
            )
            .clipShape(CyberChamferShape(cut: cut))
            .shadow(
                color: theme == .daylight ? Color.black.opacity(0.08) : accent.opacity(glow ? 0.28 : 0.08),
                radius: theme == .daylight ? 8 : (glow ? 10 : 5),
                y: theme == .daylight ? 4 : 0
            )
    }
}

// MARK: - Neon Chamfered Segmented Bar
struct CyberSegmentedBar<T: Hashable>: View {
    let options: [(T, String)]
    @Binding var selection: T
    var accent: Color = CyberTheme.cyan

    var body: some View {
        HStack(spacing: 6) {
            ForEach(Array(options.enumerated()), id: \.offset) { _, item in
                let isSelected = selection == item.0
                Button {
                    withAnimation(.snappy(duration: 0.18)) {
                        selection = item.0
                    }
                } label: {
                    Text(item.1)
                        .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .padding(.horizontal, 6)
                        .background(
                            CyberChamferShape(cut: 8)
                                .fill(isSelected ? accent.opacity(0.24) : CyberTheme.bg.opacity(0.82))
                        )
                        .overlay(
                            CyberChamferShape(cut: 8)
                                .stroke(isSelected ? accent : CyberTheme.muted.opacity(0.28), lineWidth: isSelected ? 1.4 : 0.9)
                        )
                        .foregroundStyle(isSelected ? accent : CyberTheme.muted)
                        .shadow(color: isSelected ? accent.opacity(0.32) : .clear, radius: 6)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(CyberChamferShape(cut: 11).fill(CyberTheme.cardBg.opacity(0.92)))
        .overlay(CyberChamferShape(cut: 11).stroke(AppThemeManager.current == .cyberpunk ? accent.opacity(0.28) : CyberTheme.cardBorder, lineWidth: 1))
    }
}

// MARK: - Cyberpunk SideStore Update Banner
struct CyberUpdateBanner: View {
    let version: String
    let build: Int
    let notes: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            CyberPanelCard(accent: CyberTheme.yellow, cut: 13, glow: true, paddingH: 13, paddingV: 11) {
                HStack(spacing: 11) {
                    ZStack {
                        CyberChamferShape(cut: 7)
                            .fill(CyberTheme.yellow.opacity(0.18))
                            .frame(width: 34, height: 34)
                        Image(systemName: "arrow.down.circle.fill")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(CyberTheme.yellow)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("OTA UPDATE // v\(version) (BUILD \(build))")
                            .font(.system(size: 11.5, weight: .black, design: .monospaced))
                            .foregroundStyle(CyberTheme.yellow)
                        if let notes, !notes.isEmpty {
                            Text(notes)
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(CyberTheme.softText.opacity(0.85))
                                .lineLimit(1)
                        } else {
                            Text("Bấm để cập nhật HUNG NEXUS qua SideStore")
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(CyberTheme.softText.opacity(0.85))
                        }
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.bold())
                        .foregroundStyle(CyberTheme.yellow)
                }
            }
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Cyberpunk Input Box Modifier
struct CyberInputModifier: ViewModifier {
    var accent: Color = CyberTheme.cyan

    func body(content: Content) -> some View {
        content
            .font(.system(size: 13, weight: .medium, design: .monospaced))
            .foregroundStyle(CyberTheme.textPrimary)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(CyberChamferShape(cut: 9).fill(CyberTheme.bg.opacity(0.92)))
            .overlay(CyberChamferShape(cut: 9).stroke(AppThemeManager.current == .cyberpunk ? accent.opacity(0.48) : CyberTheme.cardBorder, lineWidth: 1))
    }
}

extension View {
    func cyberInput(accent: Color = CyberTheme.cyan) -> some View {
        modifier(CyberInputModifier(accent: accent))
    }
}

// MARK: - Shared Labels & Placeholders (Cyberpunk)
struct SectionLabel: View {
    let title: String
    var trailing: String? = nil
    var accent: Color = CyberTheme.cyan

    var body: some View {
        CyberSectionHeader(title: "// \(title)", trailing: trailing, accent: accent)
    }
}

struct PlaceholderCard: View {
    let text: String

    var body: some View {
        CyberPanelCard(accent: CyberTheme.cyan, cut: 12, paddingH: 14, paddingV: 14) {
            HStack(spacing: 10) {
                ProgressView()
                    .controlSize(.small)
                    .tint(CyberTheme.cyan)
                Text(text)
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(CyberTheme.cyan)
                Spacer()
            }
        }
    }
}

// MARK: - Cyberpunk Inline Dropdown Selector
struct CyberDropdown<T: Hashable>: View {
    let title: String
    let options: [(value: T, label: String)]
    @Binding var selection: T
    var accent: Color = CyberTheme.cyan

    @State private var isExpanded = false

    private var selectedLabel: String {
        options.first(where: { $0.value == selection })?.label ?? ""
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(CyberTheme.muted)
                    .lineLimit(1)

                Spacer(minLength: 6)

                Button {
                    triggerHaptic()
                    withAnimation(.snappy(duration: 0.22)) {
                        isExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text(selectedLabel)
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .foregroundStyle(isExpanded ? accent : CyberTheme.textPrimary)
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10, weight: .black))
                            .foregroundStyle(accent)
                            .rotationEffect(.degrees(isExpanded ? 180 : 0))
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 7)
                    .background(
                        CyberChamferShape(cut: 7)
                            .fill(isExpanded ? accent.opacity(0.16) : CyberTheme.bg.opacity(0.92))
                    )
                    .overlay(
                        CyberChamferShape(cut: 7)
                            .stroke(accent.opacity(isExpanded ? 0.9 : 0.5), lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
            }

            if isExpanded {
                VStack(spacing: 3) {
                    ForEach(Array(options.enumerated()), id: \.offset) { _, opt in
                        let active = opt.value == selection
                        Button {
                            triggerHaptic()
                            selection = opt.value
                            withAnimation(.snappy(duration: 0.2)) {
                                isExpanded = false
                            }
                        } label: {
                            HStack(spacing: 9) {
                                Circle()
                                    .fill(active ? accent : CyberTheme.muted.opacity(0.28))
                                    .frame(width: 6, height: 6)
                                    .shadow(color: active ? accent : .clear, radius: 4)

                                Text(opt.label)
                                    .font(.system(size: 12.5, weight: active ? .bold : .medium, design: .monospaced))
                                    .foregroundStyle(active ? accent : CyberTheme.softText.opacity(0.9))
                                    .lineLimit(1)

                                Spacer()

                                if active {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 10.5, weight: .black))
                                        .foregroundStyle(accent)
                                }
                            }
                            .padding(.horizontal, 11)
                            .padding(.vertical, 8)
                            .background(
                                CyberChamferShape(cut: 6)
                                    .fill(active ? accent.opacity(0.14) : Color.clear)
                            )
                            .overlay(
                                CyberChamferShape(cut: 6)
                                    .stroke(active ? accent.opacity(0.5) : Color.clear, lineWidth: 1)
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(6)
                .background(CyberChamferShape(cut: 9).fill(CyberTheme.bg.opacity(0.97)))
                .overlay(CyberChamferShape(cut: 9).stroke(AppThemeManager.current == .cyberpunk ? accent.opacity(0.65) : CyberTheme.cardBorder, lineWidth: 1))
                .shadow(color: accent.opacity(0.18), radius: 8, y: 3)
                .transition(.opacity.combined(with: .scale(scale: 0.97, anchor: .top)))
            }
        }
    }

    private func triggerHaptic() {
        #if canImport(UIKit)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        #endif
    }
}

// MARK: - Cyberpunk Angular Toggle Switch Row
struct CyberToggleRow: View {
    let title: String
    var subtitle: String? = nil
    @Binding var isOn: Bool
    var accent: Color = CyberTheme.cyan

    var body: some View {
        Button {
            #if canImport(UIKit)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            #endif
            withAnimation(.snappy(duration: 0.2)) {
                isOn.toggle()
            }
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.system(size: 11.5, weight: .black, design: .monospaced))
                        .foregroundStyle(CyberTheme.textPrimary)
                        .lineLimit(1)
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.system(size: 9.8, weight: .semibold, design: .monospaced))
                            .foregroundStyle(isOn ? accent : CyberTheme.muted)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                }

                Spacer(minLength: 6)

                ZStack {
                    CyberChamferShape(cut: 7)
                        .fill(CyberTheme.bg)
                    CyberChamferShape(cut: 7)
                        .stroke(isOn ? accent : CyberTheme.muted.opacity(0.45), lineWidth: 1.2)

                    if isOn {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(accent)
                                .frame(width: 5, height: 5)
                                .shadow(color: accent, radius: 4)
                            Text("ON")
                                .font(.system(size: 10, weight: .black, design: .monospaced))
                                .foregroundStyle(CyberTheme.bg)
                                .frame(width: 34, height: 20)
                                .background(CyberChamferShape(cut: 5).fill(accent))
                                .shadow(color: accent.opacity(0.55), radius: 5)
                        }
                        .padding(.horizontal, 4)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                    } else {
                        Text("OFF")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(CyberTheme.muted)
                            .frame(width: 34, height: 20)
                            .background(CyberChamferShape(cut: 5).fill(CyberTheme.cardAlt))
                            .padding(.horizontal, 4)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .frame(width: 66, height: 28)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(
                CyberChamferShape(cut: 9)
                    .fill(isOn ? accent.opacity(0.10) : CyberTheme.bg.opacity(0.88))
            )
            .overlay(
                CyberChamferShape(cut: 9)
                    .stroke((isOn || AppThemeManager.current == .cyberpunk) ? (isOn ? accent.opacity(0.68) : CyberTheme.muted.opacity(0.28)) : CyberTheme.cardBorder, lineWidth: isOn ? 1.2 : 1.0)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Cyberpunk Angular Slider
struct CyberSliderBar: View {
    @Binding var value: Float
    var range: ClosedRange<Float> = 0...1
    var accent: Color = CyberTheme.cyan

    var body: some View {
        GeometryReader { geo in
            let span = max(0.0001, range.upperBound - range.lowerBound)
            let norm = CGFloat(max(0, min(1, (value - range.lowerBound) / span)))
            let trackW = max(1, geo.size.width)
            let thumbW: CGFloat = 14
            let fillW = max(6, trackW * norm)
            let thumbX = max(thumbW * 0.5, min(trackW - thumbW * 0.5, trackW * norm))

            ZStack(alignment: .leading) {
                CyberChamferShape(cut: 4)
                    .fill(CyberTheme.bg.opacity(0.95))
                    .frame(height: 10)
                    .overlay(
                        CyberChamferShape(cut: 4)
                            .stroke(accent.opacity(0.38), lineWidth: 1)
                    )

                LinearGradient(
                    colors: [accent.opacity(0.75), CyberTheme.magenta],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .frame(width: fillW, height: 10)
                .clipShape(CyberChamferShape(cut: 4))
                .shadow(color: accent.opacity(0.45), radius: 5)

                CyberChamferShape(cut: 4)
                    .fill(Color.white)
                    .frame(width: thumbW, height: 22)
                    .overlay(
                        CyberChamferShape(cut: 4)
                            .stroke(accent, lineWidth: 1.6)
                    )
                    .shadow(color: accent.opacity(0.75), radius: 6)
                    .position(x: thumbX, y: 14)
            }
            .frame(height: 28)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .onChanged { g in
                        let pct = max(0, min(1, Float(g.location.x / trackW)))
                        value = range.lowerBound + pct * span
                    }
            )
        }
        .frame(height: 28)
    }
}
