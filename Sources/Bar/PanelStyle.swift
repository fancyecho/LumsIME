import AppKit
import SwiftUI

/// Candidate bar orientation: horizontal row or vertical card.
enum LumaLayout: String, CaseIterable, Identifiable {
    case horizontal, vertical

    var id: String { rawValue }

    var title: String {
        switch self {
        case .horizontal: return L10n.t("layout.horizontal", fallback: "横排")
        case .vertical: return L10n.t("layout.vertical", fallback: "竖排")
        }
    }
}

/// What the panel is made of.
enum LumaGlass: String, CaseIterable, Identifiable {
    /// Frosted is the one it comes with: its edge and its words hold on any page. Liquid, on a flat
    /// dark one, has nothing to bend but its own rim, which comes out as two bright rules.
    /// Sunrise has a picture in it (see Harbour).
    case frosted, sunrise, liquid

    var id: String { rawValue }

    var title: String {
        switch self {
        case .liquid: return L10n.t("glass.liquid", fallback: "液态")
        case .frosted: return L10n.t("glass.frosted", fallback: "磨砂")
        case .sunrise: return L10n.t("glass.sunrise", fallback: "日出")
        }
    }

    /// Those to be had on this system.
    static let offered = allCases.filter { $0 != .liquid || liquidWorks }

    /// Whether this system has the glass that liquid needs (see SystemGlass).
    static let liquidWorks: Bool = {
        if #available(macOS 26.0, *) { return SystemGlass.works }
        return false
    }()
}

/// 候选字号: the size of the candidates, which the whole panel grows and shrinks with.
enum LumaTextSize: String, CaseIterable, Identifiable {
    case small, regular, large, huge

    var id: String { rawValue }

    /// The words' size, in points. Reading Chinese at full speed takes about 20 at arm's length (15,
    /// which was the standard, has to be peered at), so the standard is as near that as the bar can go
    /// without crowding the page.
    var points: CGFloat {
        switch self {
        case .small: return 15
        case .regular: return 18
        case .large: return 21
        case .huge: return 24
        }
    }

    /// Against words of 15 points, which every measure in LumenStyle is given for.
    var scale: CGFloat { points / 15 }

    var title: String {
        switch self {
        case .small: return L10n.t("size.small", fallback: "小")
        case .regular: return L10n.t("size.regular", fallback: "标准")
        case .large: return L10n.t("size.large", fallback: "大")
        case .huge: return L10n.t("size.huge", fallback: "特大")
        }
    }
}

/// The system accessibility settings the panel answers to.
struct PanelAccessibility {
    var increaseContrast = false
    var showBorders = false
    var reduceBrightEffects = false
    var reduceTransparency = false
}

extension EnvironmentValues {
    @Entry var panelAccessibility = PanelAccessibility()
}

/// Gathers the settings into one environment value, so each view builds its style from a single read.
struct AccessibilityReader: ViewModifier {
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityShowBorders) private var showBorders
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @ViewBuilder
    func body(content: Content) -> some View {
        let access = PanelAccessibility(increaseContrast: contrast == .increased, showBorders: showBorders,
                                        reduceTransparency: reduceTransparency)
        if #available(macOS 26.4, *) {
            content.modifier(BrightEffectsReader(access: access))
        } else {
            content.environment(\.panelAccessibility, access)
        }
    }
}

@available(macOS 26.4, *)
private struct BrightEffectsReader: ViewModifier {
    @Environment(\.accessibilityReduceHighlightingEffects) private var reduceBrightEffects
    let access: PanelAccessibility

    func body(content: Content) -> some View {
        var access = access
        access.reduceBrightEffects = reduceBrightEffects
        return content.environment(\.panelAccessibility, access)
    }
}

/// The bar's text is drawn more than once. `.frame` lays it out, takes clicks and shows the marks
/// that keep their own colour; its text is clear. `.ink` draws the same text as a solid shape for
/// `Ink` to fill, and `.dim` draws it again by how far each piece falls short of full strength.
/// `.neutral` is `.ink` for the step that takes the colour out of the glass under the text, where a
/// fading glyph counts as more solid than it looks (see RevisedWord). `.light` lies over the
/// finished ink, for light that must not change what colour the ink takes. `.tint` draws only the text
/// that 日出 colours after the ink has settled between black and white (see HarbourTint).
enum Pass { case frame, ink, neutral, dim, light, tint }

extension Pass {
    /// Text that takes the ink at `strength`, 0 to 1.
    func ink(_ strength: Double, _ style: LumenStyle) -> Color {
        switch self {
        case .frame, .light, .tint: .clear
        case .ink, .neutral: style.mould
        case .dim: style.mould.opacity(1 - strength)
        }
    }

    /// The same, as a colour that never changes with `strength` and an opacity that does: for
    /// text whose ink animates, so each frame only changes a layer's opacity rather than drawing
    /// the glyphs again.
    func inkColor(_ style: LumenStyle) -> Color { self == .dim ? style.mould : ink(1, style) }
    func inkOpacity(_ strength: Double) -> Double { self == .dim ? 1 - strength : 1 }

    /// Luma's own marks, in a colour that says so: what the model wrote or came to, a corrected syllable, a
    /// wait. On plain glass the accent, laid down as it is; on 日出 ink like the rest, tinted after (see HarbourTint).
    func mark(_ style: LumenStyle) -> Color {
        if style.harbour { return self == .tint ? style.mould : ink(1, style) }
        return self == .frame ? style.accent : .clear
    }
}

/// Whether 流光 is moving: only while the panel is up and settled on screen, and never under Reduce Motion or Reduce
/// Bright Effects (then the light holds still).
struct FlowMotion {
    let moving: Bool
    let shown: Bool
    let reduceMotion: Bool

    init(style: LumenStyle, reduceMotion: Bool, shown: Bool) {
        moving = style.effect == .flow && style.bloom && !reduceMotion
        self.shown = shown
        self.reduceMotion = reduceMotion
    }

    var paused: Bool { !moving || !shown }

    /// `--flow-at <seconds>` holds the clock there, so screenshots can be compared.
    private static let held = LumaSettings.argument("--flow-at").flatMap(TimeInterval.init)

    /// The flow's clock, in seconds; held at zero while it isn't moving.
    func time(_ date: Date) -> TimeInterval { moving ? Self.held ?? date.timeIntervalSinceReferenceDate : 0 }
}

/// 流光's colours: the whole colour wheel at one perceived lightness (OKLCH), a full turn every
/// few seconds. Equal lightness keeps the glow steady: yellow and green no longer flare brighter
/// than blue and violet as the hues go round.
enum Spectrum {
    static let period: TimeInterval = 12

    /// The colour `turn` of the way round the wheel (any number; only the fraction counts).
    static func color(at turn: Double, lightness: Double = 0.78, chroma: Double = 0.15) -> Color {
        let hue = turn * 2 * .pi
        let a = chroma * cos(hue), b = chroma * sin(hue)
        let l = pow(lightness + 0.3963377774 * a + 0.2158037573 * b, 3)
        let m = pow(lightness - 0.1055613458 * a - 0.0638541728 * b, 3)
        let s = pow(lightness - 0.0894841775 * a - 1.2914855480 * b, 3)
        func clamp(_ v: Double) -> Double { min(max(v, 0), 1) }
        return Color(.sRGBLinear,
                     red: clamp(4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s),
                     green: clamp(-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s),
                     blue: clamp(-0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s))
    }
}

/// How things move in the panel. A step taken many times a minute has to be over before the next: it
/// goes nearly all the way at once and lands softly, without passing its place. (Springs of 0.3 s,
/// which these were, were still on their way when the next key came.)
enum Pace {
    static let step = 0.15
    static func ease(_ duration: Double = step) -> Animation { .timingCurve(0.19, 1, 0.22, 1, duration: duration) }
}

/// 光 Lumen: clear glass, a lens of light under the chosen word, and ink that follows the page.
struct LumenStyle {
    /// The Mac's appearance. The glass and the ink take their tone from the page instead; this
    /// only decides the plain plate used when transparency is off.
    let dark: Bool

    /// How large the panel is drawn, 1 with words of 15 points (see LumaTextSize).
    let scale: CGFloat

    /// A measure given for words of 15 points, at this size, on the half point.
    func pt(_ value: CGFloat) -> CGFloat { (value * scale * 2).rounded() / 2 }

    private func insets(_ top: CGFloat, _ leading: CGFloat, _ bottom: CGFloat, _ trailing: CGFloat) -> EdgeInsets {
        EdgeInsets(top: pt(top), leading: pt(leading), bottom: pt(bottom), trailing: pt(trailing))
    }

    var radius: CGFloat { harbour ? 16 * brush : pt(15) }
    /// (Under 日出's words lies the water.)
    var outerPadding: EdgeInsets { harbour ? insets(8, 10.5, 17.5, 6) : insets(10, 6, 6, 6) }
    /// Without the pinyin line the candidates sit evenly in the glass.
    var barePadding: EdgeInsets { harbour ? insets(6.5, 10.5, 17.5, 6) : insets(6, 6, 6, 6) }
    /// The card's, with a foot (its arrows, the cat) or without.
    func cardPadding(header: Bool, foot: Bool) -> EdgeInsets {
        insets(header ? 10 : 7, 6, harbour ? (foot ? 4 : 27) : 7, 6)
    }
    var headerInset: CGFloat { harbour ? pt(4) : pt(9) }
    var headerSpacing: CGFloat { pt(3) }
    var cellPadding: EdgeInsets { harbour ? insets(2, 0, 2, 10) : insets(5, 9, 6, 9) }
    var verticalCellPadding: EdgeInsets { harbour ? insets(5, 6, 5, 14) : insets(5, 10, 5, 14) }
    var labelGap: CGFloat { harbour ? pt(4) : pt(5) }
    /// 日出's numbers all take the room the sun needs behind one of them.
    var numberWidth: CGFloat { pt(16) }
    /// Every word's size: the one under the lens, the one Space takes, is magnified (see Magnify). In 日出
    /// it's set heavier instead, in the same room: every Chinese character is as wide at any weight. (Both are
    /// a step lighter than elsewhere: heavy strokes sat on the picture like a lid.)
    func wordFont(chosen: Bool) -> Font { .system(size: 15 * scale, weight: harbour ? (chosen ? .regular : .light) : liquid ? .medium : .regular) }
    var labelFont: Font { harbour ? .system(size: 8.6 * scale) : .system(size: 9 * scale, weight: .medium) }
    var commentFont: Font { .system(size: 11 * scale) }
    var headerFont: Font { .system(size: 10 * scale, weight: harbour ? .regular : .medium) }
    /// What the ink's letters are cut out in. Only their shape counts, but the system draws white letters
    /// thicker than black ones, and 日出 wants them thin.
    var mould: Color { harbour ? .black : .white }
    let headerTracking: CGFloat = 0.8

    /// How strongly each kind of text takes the ink, 0 to 1 (the chosen word takes it in full).
    let word: Double
    let label: Double
    let labelSelected: Double
    let headerLead: Double
    let headerRest: Double
    /// Marks that keep their own colour (AI, corrections, the light a word lands with): one that
    /// holds on light and dark alike, wherever Luma draws them.
    static let accent = Color(hex: 0x5B7BFF)
    var accent: Color { Self.accent }
    /// The model's words on 日出, whose pictures are too full of colour for one that holds on all of them: a
    /// deep one over the light pictures and a pale one over the dark (see HarbourTint).
    let tintDeep = Color(hex: 0x2540C4), tintPale = Color(hex: 0xB9C8FF)

    /// The brightness of the glass at which the ink turns from white to black, and how sharply.
    /// (Liquid glass's ink reads a light meter instead of the glass, on a scale of its own: a dark page
    /// full of text comes to 0.31 on it and a white one to 0.51. See Ink.)
    /// (日出's ink has steps of its own: where its words stand, its light pictures are nowhere darker than 0.67
    /// and its dark ones nowhere lighter than 0.47, and it turns between the two.)
    var inkPivot: Double { liquid ? 0.42 : 0.58 }
    var inkGain: Double { liquid ? 40 : 12 }
    /// How strongly the shadow under the ink burns (lower burns more).
    var inkShadow: Double { liquid ? 0.72 : 0.8 }
    /// How far it spreads: wider on liquid glass, whose colours come closer to the ink's.
    var inkShadowBlur: CGFloat { liquid ? 1.8 : 0.7 }
    /// How bright the highlights on the glass are: a hint, not a gleam.
    let shine: Double = 0.28
    /// How much of the 光效's light shows, 1 in full.
    let glowAmount: Double = 0.5
    /// The blends that shape the glass's tone, in order, each with how much of it is applied. They
    /// bend the page's brightness into an S: a dark page, even one full of bright text, settles into a
    /// quiet deep grey, and a light one, even full of black text, comes up to one clear off-white, just
    /// far enough from full white for the lens to shine on it. The steep part lies between the two,
    /// where few pages are, so the ink (which turns at `inkPivot`) has a plate that's plainly one or
    /// the other behind it. First most of the colour goes: stretched this far, a trace of it would
    /// come up as stains.
    let tone: [(mode: BlendMode, level: Double, share: Double)] = [
        (.saturation, 0.5, 0.75), (.colorBurn, 0.68, 0.85), (.colorDodge, 0.62, 1), (.plusLighter, 0.185, 1), (.darken, 0.92, 1),
    ]
    /// The same for liquid glass (see LiquidGlass), under the words only: it deepens the middle, where
    /// blue skies and red rocks are, enough for white ink, and leaves white paper white.
    let liquidTone: [(mode: BlendMode, level: Double, share: Double)] = [
        (.colorBurn, 0.55, 0.87), (.colorDodge, 0.22, 1), (.plusLighter, 0.04, 1),
    ]
    /// How much of the colour that deepening adds is taken out again, so the sea seen through the
    /// glass is the sea's own blue and not a neon one.
    let liquidCalm: Double = 0.55
    /// How much of the page's own light is given back to colours that deepening took too far down.
    let liquidGlow: Double = 0.7
    /// The darkest liquid glass gets: on a dark page, still glass and not a hole in it.
    let liquidFloor: Double = 0.17
    /// For 日出, the first of these carried on until a light page is white and a dark one black, for its
    /// pictures to go by (see HarbourPlate): even a white one crowded with black print, which the blur makes 0.42
    /// where a dark one full of light print is 0.31.
    let harbourTone: [(mode: BlendMode, level: Double, share: Double)] = [
        (.saturation, 0.5, 1), (.colorBurn, 0.68, 0.85), (.colorDodge, 0.62, 1), (.colorBurn, 0.84, 1), (.colorDodge, 0.61, 1),
    ]
    /// Liquid glass, not frosted: chosen, and there to be had.
    let liquid: Bool
    /// 日出, and in which light.
    let harbour: Bool
    let hour: LumaHour
    /// A plain opaque plate instead of glass (Reduce Transparency, Increase Contrast).
    let solid: Bool
    /// A clearly visible edge on the panel and the selection (Increase Contrast, Show Borders).
    let border: Bool
    /// Light that blooms past a shape's edge; off under Reduce Bright Effects.
    let bloom: Bool
    /// 光效: 柔光 adapts per-pixel to the live page behind the glass (goose-yellow sunlight on
    /// light surfaces via RGB-encoded `.colorDodge` + `.multiply`, silvery-blue moonlight on dark
    /// surfaces via `.lighten` + outer `.plusLighter`), independent of the Mac's system appearance.
    let effect: LumaGlow
    let sunTint = Color(hex: 0xFFE590)
    /// Low-RGB `.colorDodge` lift: pushes bright frosted glass (`0.92`) straight to luminous
    /// cream while leaving dark glass as good as it was (`0.30 → 0.34`: any more, and it glowed
    /// orange there over text); `sunTint` then warms it. (The tint leans to gold: a lemon one turned
    /// greenish on the glass.)
    let sunLensDodge = Color(.sRGB, red: 0.12, green: 0.09, blue: 0.02)
    let sunPoolDodge = Color(.sRGB, red: 0.10, green: 0.07, blue: 0.01)
    let sunRimDodge = Color(.sRGB, red: 0.14, green: 0.10, blue: 0.00)
    let sunRim = Color(hex: 0xF5D67A)
    let sunAura = Color(hex: 0xFFE5A3)
    /// Silvery-blue moonlight targets for `.lighten`: cleanly lights dark glass while leaving
    /// sunlit glass (`> 0.9`) completely untouched, and stays safely below `inkPivot` (`0.58`).
    let moonLens = Color(.sRGB, red: 0.36, green: 0.40, blue: 0.47)
    let moonPool = Color(.sRGB, red: 0.32, green: 0.38, blue: 0.48)
    let moonBevel = Color(.sRGB, red: 0.46, green: 0.56, blue: 0.70)
    let moonRim = Color(.sRGB, red: 0.62, green: 0.72, blue: 0.84)
    let moonTint = Color(hex: 0x9EC2FA)
    let moonAura = Color(.sRGB, red: 0.36, green: 0.50, blue: 0.72)
    /// For correction light / cat rim light.
    var softTint: Color { dark ? moonTint : sunTint }
    var lensTint: Color { dark ? Color(hex: 0xC4DCFF) : Color(hex: 0xF5BE38) }

    init(dark: Bool, access: PanelAccessibility = .init(), effect: LumaGlow = .off, size: LumaTextSize = .regular, glass: LumaGlass = .frosted,
         hour: LumaHour = .auto) {
        self.dark = dark
        scale = size.scale
        harbour = glass == .sunrise
        self.hour = hour.light()
        // (日出 has a light of its own.)
        self.effect = harbour ? .off : effect
        border = access.increaseContrast || access.showBorders
        bloom = !access.reduceBrightEffects
        solid = access.increaseContrast || access.reduceTransparency
        liquid = glass == .liquid && LumaGlass.liquidWorks && !solid
        // Only a soft light marks the chosen word, so the others step back a little to let it lead.
        let firm = access.increaseContrast
        // On liquid glass faint ink is lost in what comes through; there size and weight tell them apart.
        // So it is over a picture.
        word = firm ? 0.95 : harbour ? 0.88 : liquid ? 0.94 : 0.74
        label = firm ? 0.8 : harbour ? 0.66 : liquid ? 0.78 : 0.55
        labelSelected = firm ? 0.9 : liquid ? 0.9 : 0.72
        headerLead = firm ? 1 : 0.9
        headerRest = firm ? 0.8 : harbour ? 0.72 : 0.5
    }
}

extension Character {
    /// A Chinese character (the unified ideographs and their first extension).
    var isHan: Bool {
        guard let v = unicodeScalars.first?.value else { return false }
        return (0x4E00...0x9FFF).contains(v) || (0x3400...0x4DBF).contains(v)
    }
}

extension RimeCandidateItem {
    /// A candidate drawn in colour (an emoji), which ink would flatten to a silhouette.
    var isEmoji: Bool {
        text.unicodeScalars.contains { $0.properties.isEmojiPresentation || ($0.properties.isEmoji && $0.value > 0x2000) }
    }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xff) / 255,
                  green: Double((hex >> 8) & 0xff) / 255,
                  blue: Double(hex & 0xff) / 255,
                  opacity: opacity)
    }
}
