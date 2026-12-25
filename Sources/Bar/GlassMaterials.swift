import AppKit
import SwiftUI

/// Ink that answers to what is behind it. Whatever `content` draws becomes its shape, and each
/// point of it turns white where the glass beneath is dark and black where it is light, so the
/// text holds on any page, in either appearance, with nothing laid under it and no halo round it.
///
/// The window server does the work, a blend at a time against the live picture under the text:
/// take its brightness, turn it over, and stretch the middle until only black and white are left.
struct Ink<Content: View>: View {
    let style: LumenStyle
    /// Whether any of it is one of Luma's own marks (see Pass.mark), which take a step more on 日出.
    var marked = true
    /// The text, as a solid shape (`.ink`) and by its faintness (`.dim`).
    @ViewBuilder let content: (Pass) -> Content

    var body: some View {
        let _ = FrameProbe.count("ink")
        let pivot = style.inkPivot, gain = style.inkGain
        ZStack {
            // (On 日出 it only made the strokes thicker: its pictures are plainly light or dark as they are.)
            if !style.harbour {
                Rectangle().fill(Color(white: style.inkShadow))
                    .mask { content(.ink).blur(radius: style.inkShadowBlur).offset(y: 0.75) }
                    .blendMode(.colorBurn)
            }
            if style.liquid {
                // Liquid glass keeps the page's detail, so what is right under a stroke can be light
                // at one end and dark at the other. The ink goes by a light meter instead: the
                // system's deepest blur, seen only through the letters, which averages the page
                // around them, so a word is one colour or the other. The steps below turn it to ink.
                LightMeter().mask { content(.ink) }
            }
            Rectangle().fill(Color(white: 0.5)).mask { content(.neutral) }.blendMode(.saturation)
            layer(.white, .difference)
            if style.harbour {
                // The pictures leave a wide gap between light and dark, so the middle can be stretched gently, by the two
                // steps that keep a stroke's edge truest on both: half covered, half ink. (Others made the same letters a
                // size bolder on a light sky than on a dark one, and those below look bitten on any.)
                layer(Color(white: 0.42), .colorDodge)
                layer(Color(white: 0.58), .colorBurn)
                // No painter's darkest dark is black: the ink is the picture's own deep colour, or its palest.
                let light = HarbourLight.of(style.hour)
                HarbourTint(deep: light.ink.color, pale: light.foam.color) { content(.ink) }
                Rectangle().fill(light.faint.color).mask { content(.dim) }
                if marked { HarbourTint(deep: style.tintDeep, pale: style.tintPale) { content(.tint) } }
            } else {
                layer(Color(white: pivot + 0.5 / gain), .plusDarker)
                layer(Color(white: 1 - 1 / gain), .colorDodge)
                Rectangle().fill(Color(white: pivot)).mask { content(.dim) }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func layer(_ color: Color, _ mode: BlendMode) -> some View {
        Rectangle().fill(color).mask { content(.ink) }.blendMode(mode)
    }
}

/// Colour for text whose ink has already turned black or white: what is white goes `pale` and what is
/// black `deep`, each in one step that leaves the other alone.
struct HarbourTint<Content: View>: View {
    let deep, pale: Color
    @ViewBuilder let content: () -> Content

    var body: some View {
        Rectangle().fill(pale).mask { content() }.blendMode(.darken)
        Rectangle().fill(deep).mask { content() }.blendMode(.lighten)
    }
}

/// The lens that marks the current choice: a soft light behind the frosted glass where the chosen
/// word is. With 柔光 it uses dual-optics blending (silvery-blue `.screen` moonlight + goose-yellow
/// `.multiply` sunlight) so dark pages automatically glow with moonlight and light pages automatically
/// glow with warm sunlight—regardless of the Mac's system appearance.
struct Lens: View {
    let size: CGSize
    let radius: CGFloat
    let style: LumenStyle
    let motion: FlowMotion
    /// Smooth glow envelope (0...1): stays full while appearing so the lens never flashes as a
    /// plain white `.off` pill first, and drops off quickly on dismiss so WindowServer's offscreen
    /// fade-out never pops the colour.
    var glowLevel: Double = 1

    var body: some View {
        switch style.effect {
        case .off:
            lens(mode: .off)
        case .soft:
            lens(mode: .soft)
        case .flow:
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: motion.paused)) { context in
                let hue = Spectrum.color(at: motion.time(context.date) / Spectrum.period, lightness: 0.74, chroma: 0.19)
                lens(mode: .flow(hue))
            }
        }
    }

    private enum LensMode {
        case off, soft, flow(Color)

        var isFlow: Bool { if case .flow = self { true } else { false } }
    }

    private func lens(mode: LensMode) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let g = min(max(glowLevel, 0), 1)
        // How light it makes light glass, and the grey it raises dark glass to.
        let lift = style.border ? 0.21 : 0.15
        let floor: Double = {
            if style.border { return 0.49 }
            if case .flow = mode { return 0.32 }
            return 0.40
        }()
        return ZStack {
            if style.liquid, case .off = mode {
                // On liquid glass, a thin fill that's part of it: a shade on light glass and a
                // light on dark, with an edge of its own.
                shape.fill(Color(white: style.border ? 0.80 : 0.89)).blendMode(.multiply)
                shape.fill(Color(white: style.border ? 0.26 : 0.17)).blendMode(.screen)
            } else {
                // A breath of shade under the light, which lifts it off pale glass, where white on
                // near-white wouldn't show much by itself; on dark glass it all but disappears.
                shape.fill(Color(white: 0.93))
                    .blur(radius: 5)
                    .offset(y: 1.5)
                    .blendMode(.multiply)
            }
            if case .soft = mode {
                // Dual-optics soft glow aligned with v0.8.1 on BOTH light and dark pages:
                // 1) Low-RGB `.colorDodge` lifts light glass (`0.92`) to radiant cream while barely
                //    moving dark glass (`0.30 → 0.34`);
                // 2) Soft goose-yellow halo (`.multiply`) warms it and adds the airy outer edge;
                // 3) Moonlight (`.lighten`) sets dark glass to serene silvery-blue `(0.36, 0.40, 0.47)`
                //    (safely below `inkPivot = 0.58`) while having literally zero effect on light glass.
                shape.fill(style.sunLensDodge.opacity(g))
                    .padding(.horizontal, 1)
                    .blur(radius: 6)
                    .blendMode(.colorDodge)
                shape.fill(style.sunTint.opacity(0.22 * g))
                    .blur(radius: 9)
                    .blendMode(.multiply)
                shape.fill(style.moonLens.opacity(0.95 * g))
                    .padding(.horizontal, 2)
                    .blur(radius: 7)
                    .blendMode(.lighten)
            } else if !style.liquid || mode.isFlow {
                // Light on light glass, by a dodge that hardly touches dark; and on dark glass a grey it
                // is raised to and never past, so the light can't carry dark glass over the ink's pivot
                // and turn part of a word black.
                shape.fill(Color(white: lift))
                    .padding(.horizontal, 2)
                    .blur(radius: 6)
                    .blendMode(.colorDodge)
                shape.fill(Color(white: floor))
                    .padding(.horizontal, 2)
                    .blur(radius: 6)
                    .blendMode(.lighten)
                if case .flow(let glow) = mode {
                    shape.fill(glow.opacity(0.28 * g))
                        .blur(radius: 7)
                        .blendMode(.screen)
                }
            }
            if style.border {
                shape.strokeBorder(Color.white.opacity(0.6), lineWidth: 1).blendMode(.difference)
            }
        }
        .frame(width: size.width, height: size.height)
    }
}

/// Subtle hover highlight under an unselected candidate when pointed at with the mouse.
struct HoverHighlight: View {
    let size: CGSize
    let radius: CGFloat
    let style: LumenStyle

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        ZStack {
            if style.harbour {
                // A patch of the haze clears; a plate with edges has no place in a sky.
                Capsule().fill(Color.white.opacity(0.13)).padding(.trailing, style.cellPadding.trailing).blur(radius: 7 * style.brush).blendMode(.plusLighter)
            } else {
                shape.fill(Color.white.opacity(0.08)).blendMode(.plusLighter)
                shape.fill(Color(white: 0.96)).blendMode(.multiply)
            }
        }
        .frame(width: size.width, height: size.height)
        .allowsHitTesting(false)
    }
}

/// The glass, lit by its 光效 from within. The lens is the light's source: light pools in the glass
/// around it, the rim catches it only where it falls, and a little escapes past the edge nearby.
struct GlassPlate: View {
    let style: LumenStyle
    let radius: CGFloat
    let motion: FlowMotion
    /// The lens, in the plate's coordinates.
    var light: CGRect?
    /// Inside-glass glow strength (1 while showing, drops rapidly on dismiss).
    var glowLevel: Double = 1
    /// Outside-glass aura strength (zeroed on dismiss and ramped softly on appear so offscreen
    /// window fading never flashes additive halos against transparent pixels).
    var outerGlowLevel: Double = 1
    /// The drop shadow's strength. It needs nothing from the page, so a window just shown would
    /// draw it before the glass; brought in after the glass instead, it never leads.
    var shadowLevel: Double = 1
    /// For 日出: what the plate is for, where its sun stands, and what the sun travels by.
    var kind: Harbour.Kind = .chip
    var sun: CGPoint?
    var moveToken = 0
    var glide: Animation?

    var body: some View {
        let _ = FrameProbe.count("plate")
        if style.harbour {
            HarbourPlate(style: style, radius: radius, kind: kind, sun: sun, moveToken: moveToken, glide: glide, shadowLevel: shadowLevel)
        } else if style.effect == .flow {
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: motion.paused)) { context in
                plate(time: motion.time(context.date))
            }
        } else {
            plate(time: 0)
        }
    }

    private func plate(time: TimeInterval) -> some View {
        let s = style
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let g = min(max(glowLevel, 0), 1)
        let og = min(max(outerGlowLevel, 0), 1)
        let anim: Animation? = motion.reduceMotion || !motion.shown ? nil : .spring(response: 0.55, dampingFraction: 0.9)
        let flowOrMoon = LightPool(style: s, light: light, time: time, kind: s.effect == .flow ? .flow : .moon)
            .animation(anim, value: light)
        let sun = LightPool(style: s, light: light, time: time, kind: .sun)
            .animation(anim, value: light)
        return ZStack {
            GlassBackground(style: s, radius: radius, shadowLevel: shadowLevel)
            if s.effect != .off && s.bloom && og > 0.005 {
                if s.effect == .soft {
                    // Outer moonlight aura via `.lighten`: blooms onto dark pages while staying
                    // strictly invisible on both pure white and light-grey pages.
                    LightPool(style: s, light: light, time: time, kind: .moon, rimOverride: s.moonAura)
                        .animation(anim, value: light)
                        .mask { shape.stroke(lineWidth: 10).blur(radius: 6) }
                        .blur(radius: 8)
                        .offset(y: 3)
                        .mask { Outside(shape: shape) }
                        .opacity(1.15 * s.glowAmount * og)
                        .blendMode(.lighten)
                    // Multiplicative goose-yellow sun-halo: visible on light pages, invisible on dark pages.
                    sun.mask { shape.stroke(lineWidth: 12).blur(radius: 7) }
                        .blur(radius: 10)
                        .offset(y: 2)
                        .mask { Outside(shape: shape) }
                        .opacity(0.28 * s.glowAmount * og)
                        .blendMode(.multiply)
                } else {
                    flowOrMoon.mask { shape.stroke(lineWidth: 10).blur(radius: 6) }
                        .blur(radius: 8)
                        .offset(y: 3)
                        .mask { Outside(shape: shape) }
                        .opacity(1.05 * s.glowAmount * og)
                        .blendMode(.plusLighter)
                }
            }
            if s.effect != .off && g > 0.005 {
                if s.effect == .soft {
                    let sunDodge = LightPool(style: s, light: light, time: time, kind: .sun, rimOverride: s.sunPoolDodge)
                        .animation(anim, value: light)
                    let moonPool = LightPool(style: s, light: light, time: time, kind: .moon, rimOverride: s.moonPool)
                        .animation(anim, value: light)
                    let moonBevel = LightPool(style: s, light: light, time: time, kind: .moon, rimOverride: s.moonBevel)
                        .animation(anim, value: light)
                    Group {
                        // 1) Light-surface goose-yellow sunlight (runs first while dark glass is still dark):
                        //    low-RGB `.colorDodge` lifts light glass to radiant cream-yellow without darkening,
                        //    then `.multiply` adds delicate pale-yellow saturation.
                        if s.bloom {
                            sunDodge.clipShape(shape)
                                .opacity(0.65 * g)
                                .blendMode(.colorDodge)
                            sun.clipShape(shape)
                                .opacity(0.18 * s.glowAmount * g)
                                .blendMode(.multiply)
                            sunDodge.mask { shape.strokeBorder(lineWidth: 6).blur(radius: 4) }
                                .clipShape(shape)
                                .opacity(0.75 * g)
                                .blendMode(.colorDodge)
                            sun.mask { shape.strokeBorder(lineWidth: 6).blur(radius: 4) }
                                .clipShape(shape)
                                .opacity(0.32 * s.glowAmount * g)
                                .blendMode(.multiply)
                        }
                        LightPool(style: s, light: light, time: time, kind: .sun, rimOverride: s.sunRimDodge)
                            .animation(anim, value: light)
                            .mask { shape.strokeBorder(lineWidth: 1.4) }
                            .opacity(0.85 * g)
                            .blendMode(.colorDodge)
                        LightPool(style: s, light: light, time: time, kind: .sun, rimOverride: s.sunRim)
                            .animation(anim, value: light)
                            .mask { shape.strokeBorder(lineWidth: 1.4) }
                            .opacity(0.48 * g)
                            .blendMode(.multiply)

                        // 2) Dark-surface silvery-blue moonlight via `.lighten`:
                        //    lights dark glass cleanly and leaves sunlit glass completely untouched.
                        if s.bloom {
                            moonPool.clipShape(shape)
                                .opacity(0.60 * g)
                                .blendMode(.lighten)
                            moonBevel.mask { shape.strokeBorder(lineWidth: 7).blur(radius: 4) }
                                .clipShape(shape)
                                .opacity(0.78 * g)
                                .blendMode(.lighten)
                        }
                        LightPool(style: s, light: light, time: time, kind: .moon, rimOverride: s.moonRim)
                            .animation(anim, value: light)
                            .mask { shape.strokeBorder(lineWidth: 1.5) }
                            .opacity(0.88 * g)
                            .blendMode(.lighten)
                    }
                } else {
                    Group {
                        if s.bloom {
                            flowOrMoon.clipShape(shape)
                                .opacity(0.36 * s.glowAmount * g)
                                .blendMode(.screen)
                            flowOrMoon.mask { shape.strokeBorder(lineWidth: 7).blur(radius: 4) }
                                .clipShape(shape)
                                .opacity(1.0 * s.glowAmount * g)
                                .blendMode(.screen)
                        }
                        flowOrMoon.mask { shape.strokeBorder(lineWidth: 1.5) }
                            .opacity(0.95 * g)
                            .blendMode(.screen)
                    }
                }
            }
        }
    }
}

/// Everything around `shape`, out to `reach` beyond it (by default the panel's whole margin): a
/// mask for what must fall only outside.
struct Outside: View {
    let shape: RoundedRectangle
    var reach = CandidatePanel.margin

    var body: some View {
        ZStack {
            Rectangle().padding(-reach)
            shape.blendMode(.destinationOut)
        }
        .compositingGroup()
    }
}

/// Soft pools of light in the glass: one around the lens, and for 流光 two more in the hues to
/// come, drifting slowly through the glass like an aurora.
struct LightPool: View {
    enum Kind { case flow, moon, sun }

    let style: LumenStyle
    let light: CGRect?
    let time: TimeInterval
    var kind: Kind = .flow
    var rimOverride: Color? = nil

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let isTall = size.height > size.width * 1.1
            let lens = light ?? CGRect(x: size.width * 0.15, y: 0, width: min(80, size.width * 0.3), height: min(36, size.height))
            let source = CGPoint(x: lens.midX, y: lens.midY + (isTall ? 0 : lens.height * 0.15))
            let turn = time / Spectrum.period
            let minor = min(size.width, size.height)
            let reach = max(min(lens.width, 110) * 0.85, min(60, minor * 0.95))
            ZStack {
                switch kind {
                case .flow:
                    ForEach(max(size.width, size.height) > 120 ? 1..<3 : 1..<1, id: \.self) { k in
                        let drift = time * 2 * .pi
                        let at = CGPoint(x: size.width * (0.5 + 0.42 * sin(drift / (17 + 5 * Double(k)) + 2.4 * Double(k))),
                                         y: size.height * (0.5 + 0.34 * cos(drift / (13 + 4 * Double(k)) + Double(k))))
                        glow(Spectrum.color(at: turn + Double(k) / 3, lightness: 0.74, chroma: 0.19), at: at,
                             radius: minor * 1.15, strength: 0.72, tall: isTall)
                    }
                    glow(Spectrum.color(at: turn, lightness: 0.74, chroma: 0.19), at: source, radius: reach, strength: 1, tall: isTall)
                case .moon:
                    glow(rimOverride ?? style.moonTint, at: source, radius: reach * 1.15, strength: 1, tall: isTall)
                    if rimOverride == nil {
                        glow(style.moonAura, at: source, radius: reach * 1.6, strength: 0.28, tall: isTall)
                    }
                case .sun:
                    glow(rimOverride ?? style.sunTint, at: source, radius: reach * 1.15, strength: 1, tall: isTall)
                    if rimOverride == nil {
                        glow(style.sunAura, at: source, radius: reach * 1.6, strength: 0.48, tall: isTall)
                    }
                }
            }
        }
    }

    private func glow(_ color: Color, at point: CGPoint, radius: CGFloat, strength: Double, tall: Bool) -> some View {
        Circle()
            .fill(RadialGradient(stops: [.init(color: color.opacity(strength), location: 0),
                                         .init(color: color.opacity(strength * 0.4), location: 0.45),
                                         .init(color: color.opacity(0), location: 1)],
                                 center: .center, startRadius: 0, endRadius: radius))
            .frame(width: radius * 2, height: radius * 2)
            .scaleEffect(x: tall ? 1.15 : 1.6, y: tall ? 1.45 : 1)
            .position(point)
    }
}

/// The plate: frosted glass that takes its tone from the page, not from the system's appearance.
struct GlassBackground: View {
    let style: LumenStyle
    let radius: CGFloat
    var shadowLevel: Double = 1

    var body: some View {
        let s = style
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        ZStack {
            if s.solid {
                shape.fill(s.dark ? Color(white: 0.13) : Color(white: 0.97))
            } else if s.liquid, #available(macOS 26.0, *) {
                LiquidGlass(style: s, radius: radius)
            } else if #available(macOS 26.0, *) {
                // The system's darkest, deepest blur, whatever the appearance: text on the page is
                // smoothed away to an even tone, and dark pages and light ones stay far apart, for the
                // tone's curve to part them. (The clear glass it replaces hardly blurred, and over a
                // page of text it came up blotched, with ink to match.)
                FrostedBackdrop(material: .hudWindow, dark: true).clipShape(shape)
                ForEach(Array(s.tone.enumerated()), id: \.offset) { _, step in
                    shape.fill(Color(white: step.level).opacity(step.share)).blendMode(step.mode)
                }
            } else {
                FrostedBackdrop(material: .popover).clipShape(shape)
            }
            // Two shadows: a close one that draws the edge, which pale glass on a white page needs,
            // and a wide one that lifts it. (Liquid glass draws its own edge, and is lighter.)
            shape.fill(Color.black.opacity(s.liquid ? 0.05 : 0.06))
                .blur(radius: 2.5)
                .offset(y: 1)
                .mask { Outside(shape: shape) }
                .opacity(min(max(shadowLevel, 0), 1))
            shape.fill(Color.black.opacity(s.liquid ? 0.11 : 0.16))
                .blur(radius: 14)
                .offset(y: 7)
                .mask { Outside(shape: shape) }
                .opacity(min(max(shadowLevel, 0), 1))
            if s.border {
                shape.strokeBorder(Color.white.opacity(0.7), lineWidth: 1).blendMode(.difference)
            } else if !s.liquid {  // liquid glass has the light on its edge already, bent and moving
                shape.fill(LinearGradient(stops: [.init(color: .white.opacity(0.09 * s.shine), location: 0),
                                                  .init(color: .white.opacity(0), location: 0.45)],
                                          startPoint: .top, endPoint: .bottom))
                    .blendMode(.plusLighter)
                shape.strokeBorder(LinearGradient(stops: [.init(color: .white.opacity(0.5 * s.shine), location: 0),
                                                          .init(color: .white.opacity(0.08 * s.shine), location: 0.4),
                                                          .init(color: .white.opacity(0.05 * s.shine), location: 0.62),
                                                          .init(color: .white.opacity(0.2 * s.shine), location: 1)],
                                                  startPoint: .top, endPoint: .bottom), lineWidth: 0.75)
                    .blendMode(.plusLighter)
                shape.strokeBorder(Color.white.opacity(0.13), lineWidth: 0.5).blendMode(.difference)
            }
        }
    }
}

/// Liquid glass, as the system's own: clear at its edge, where it bends the page behind it and
/// catches the light, and softened only under the words.
///
/// It's made the way a thick lozenge of glass looks. The whole shape is the system's lens glass, with
/// no blur and no fill of its own, so the page comes through it in its own colours, bent round the
/// edge. Over that, inside the edge and fading out into it, lies the system's most diffuse glass,
/// which keeps the page's colour but melts its letters, and a gentle curve that parts light from
/// dark, so the ink always has one or the other behind it. Nothing opaque is laid on it anywhere.
@available(macOS 26.0, *)
struct LiquidGlass: View {
    let style: LumenStyle
    let radius: CGFloat
    @Environment(\.glassInWindow) private var inWindow
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let inset = style.pt(5)
        let core = RoundedRectangle(cornerRadius: max(radius - inset, 2), style: .continuous)
            .inset(by: inset).fill(.black).blur(radius: style.pt(4))
        ZStack {
            SystemGlass(kind: .lens, radius: radius)
            if inWindow {
                // In Settings the page is in the same window, where the system's glass reads the glass
                // under it too and comes out dark on white. The page there is known, and plain.
                Rectangle().fill(Color(white: scheme == .dark ? style.liquidFloor : 0.985)).mask { core }
            } else {
                SystemGlass(kind: .diffuse, radius: radius).mask { core }
                ForEach(Array(style.liquidTone.enumerated()), id: \.offset) { _, step in
                    Rectangle().fill(Color(white: step.level).opacity(step.share)).mask { core }.blendMode(step.mode)
                }
                // The ink's light meter (see Ink) has a say in the glass as well: where the page around is
                // light on the whole it's lifted, clear of the grey its letters melt into, and where it's
                // dark, lowered. Print melted on white paper and a blue sky are just as bright by
                // themselves; only what is round them tells them apart.
                LightMeter().mask { core }.blendMode(.colorDodge)
                LightMeter().mask { core }.blendMode(.overlay)
                Rectangle().fill(Color(white: 0.5).opacity(style.liquidCalm)).mask { core }.blendMode(.saturation)
                // Deepening takes dark colours, red rock or a green wood, down to black. The page's own
                // light, where it's lighter than that, gives them back.
                LightMeter().mask { core }.opacity(style.liquidGlow).blendMode(.lighten)
            }
            // To the very edge: the lens shades its ends to black, which on a dark page read as a pipe.
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(Color(white: style.liquidFloor)).blendMode(.lighten)
        }
    }
}

/// How light the page is round about, as a grey: the system's deepest blur, which hardly tells a word
/// from the paper it's on. In Settings the page is in the same window, where the blur would read the
/// glass under it as well; there the page's brightness is known, and used as it is.
struct LightMeter: View {
    @Environment(\.glassInWindow) private var inWindow
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if inWindow {
            Rectangle().fill(Color(white: scheme == .dark ? 0.25 : 0.6))
        } else {
            FrostedBackdrop(material: .hudWindow, dark: true)
        }
    }
}

/// One of the system's own kinds of glass. AppKit offers two, regular and clear, and at this size
/// both come out frosted: they carry a blur and a pale fill that hide the bending underneath. The
/// kinds the system draws its bubbles and sidebars with aren't offered, so they're asked for by
/// number, only where that has been seen to work, and Luma's frosted glass stands in elsewhere.
@available(macOS 26.0, *)
struct SystemGlass: NSViewRepresentable {
    enum Kind: Int {
        /// Clear through, bending hard at the edge, with a bright rim.
        case lens = 11
        /// Deeply diffuse, keeping the colour of what's behind it. The dark one, whatever the
        /// appearance, for `liquidTone` to work from.
        case diffuse = 16
    }

    let kind: Kind
    let radius: CGFloat

    private static let key = "_variant"

    func makeNSView(context: Context) -> NSGlassEffectView {
        let view = NSGlassEffectView()
        view.setValue(kind.rawValue, forKey: Self.key)
        if kind == .diffuse { view.appearance = NSAppearance(named: .darkAqua) }
        view.cornerRadius = radius
        return view
    }

    func updateNSView(_ view: NSGlassEffectView, context: Context) {
        if view.cornerRadius != radius { view.cornerRadius = radius }
    }

    static let works = ProcessInfo.processInfo.operatingSystemVersion.majorVersion == 27
        && NSGlassEffectView.instancesRespond(to: NSSelectorFromString("set" + key + ":"))
}

/// A system material, blurring what's behind the window, or, in Settings, what's behind it in the
/// window itself (see `glassInWindow`).
struct FrostedBackdrop: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    /// Always the dark one, not the appearance's.
    var dark = false
    @Environment(\.glassInWindow) private var inWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.state = .active
        if dark { view.appearance = NSAppearance(named: .darkAqua) }
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.blendingMode = inWindow ? .withinWindow : .behindWindow
    }
}

extension EnvironmentValues {
    /// The glass lies on something in its own window, not on the page behind it.
    @Entry var glassInWindow = false
}
