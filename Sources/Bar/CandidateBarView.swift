import AppKit
import SwiftUI

// MARK: - Root

struct PanelRoot: View {
    let model: PanelModel
    /// The window's canvas, top left at zero.
    static let space = "luma.panel"

    var body: some View {
        let _ = FrameProbe.count("root")
        let live = model.live
        ZStack(alignment: model.flipped ? .bottomLeading : .topLeading) {
            Color.clear
            Group {
                switch model.mode {
                case .candidates: CandidateBar(model: model)
                case .toast: ToastView(model: model)
                case .status: StatusToastView(model: model)
                }
            }
            .onGeometryChange(for: CGSize.self) { $0.size } action: { model.contentSize = $0 }
            // Rises toward the caret's side and settles as it fades in; sinks back as it fades out.
            .scaleEffect(0.965 + 0.035 * model.entry, anchor: model.flipped ? .bottomLeading : .topLeading)
            .offset(y: (1 - model.entry) * (model.flipped ? 6 : -6))
            // The fade, applied to each layer on its own (no group), so each keeps blending with
            // the page as it comes and goes (see PanelModel.reveal).
            .opacity(model.reveal)
            .padding(CandidatePanel.margin)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .coordinateSpace(.named(Self.space))
        // Showing and hiding is the window's fade (CandidatePanel.present); nothing here animates
        // until the window has settled on screen.
        .transaction { transaction in
            if !live {
                transaction.animation = nil
                transaction.disablesAnimations = true
            }
        }
        .modifier(AccessibilityReader())
    }
}

extension PanelModel {
    /// The settings it carries, and the Mac's own, as one style. (`effect` for a glass without its 光效.)
    func style(_ scheme: ColorScheme, _ access: PanelAccessibility, effect: LumaGlow? = nil) -> LumenStyle {
        LumenStyle(dark: scheme == .dark, access: access, effect: effect ?? glow, size: textSize, glass: glass, hour: hour)
    }

    /// Whether anything on the bar is one of Luma's own marks (see Pass.mark).
    var marked: Bool {
        aiPending || candidates.contains { $0.ai || $0.seconded || $0.corrected != nil } || header.lead.contains(where: \.corrected)
    }
}

// MARK: - Candidate bar (horizontal & vertical)

private struct CellFrameKey: PreferenceKey {
    static let defaultValue: [Int: Anchor<CGRect>] = [:]
    static func reduce(value: inout [Int: Anchor<CGRect>], nextValue: () -> [Int: Anchor<CGRect>]) {
        value.merge(nextValue()) { $1 }
    }
}

struct CandidateBar: View {
    let model: PanelModel
    @Environment(\.colorScheme) private var scheme
    @Environment(\.panelAccessibility) private var access

    private var glide: Animation? {
        animated ? Pace.ease() : nil
    }

    private var animated: Bool { model.live && !model.reduceMotion }
    /// The light inside the glass fades with the panel itself (see PanelModel.reveal). (While the
    /// whole window faded, it had to be full from the first frame, against a white pill flash,
    /// and off at once on the way out, against a pop of colour: both artefacts of that fade.)
    private var glowLevel: Double { 1 }
    /// The aura outside the glass comes in late and goes early, as it always has, but smoothly:
    /// no longer cut on the way out.
    private var outerGlowLevel: Double { pow(Double(model.reveal), 3) }
    /// The drop shadow follows the glass in and goes before it (see GlassPlate.shadowLevel).
    private var shadowLevel: Double { pow(Double(model.reveal), 2) }

    var body: some View {
        let _ = FrameProbe.count("bar")
        let s = model.style(scheme, access)
        let motion = FlowMotion(style: s, reduceMotion: model.reduceMotion, shown: model.live)
        content(s, motion, .frame)
            .onGeometryChange(for: CGSize.self) { $0.size } action: { newSize in
                // (withAnimation here stalls rendering; the background animates itself below.)
                model.barGrowing = model.vertical
                    ? newSize.height > model.barSize.height || newSize.width > model.barSize.width
                    : newSize.width > model.barSize.width
                model.barSize = newSize
            }
            // Read the lens's place at the bar's level, so the glass knows where its light comes from.
            .backgroundPreferenceValue(CellFrameKey.self) { anchors in
                GeometryReader { proxy in
                    // Use `proxy.size` immediately on first frame / growth so the glass plate never
                    // lags behind the text at `0×0` (which would briefly expose a white pill).
                    let plateSize = (model.live && !model.barGrowing && model.barSize != .zero) ? model.barSize : proxy.size
                    let chosen = anchors[model.highlighted].map { proxy[$0] }
                    GlassPlate(style: s, radius: s.radius, motion: motion, light: chosen,
                               glowLevel: glowLevel, outerGlowLevel: outerGlowLevel, shadowLevel: shadowLevel,
                               kind: model.vertical ? .card : .row, sun: chosen.map { s.sun(in: $0, vertical: model.vertical) },
                               moveToken: model.moveToken, glide: glide)
                        .frame(width: plateSize.width, height: plateSize.height)
                        // The cat rides the glass, not the words: when the bar grows or shrinks
                        // it moves with the glass's own edge, on the same spring, so it never
                        // jumps ahead of it with each key or stands outside it.
                        .overlay { CatCorner(model: model, style: s, motion: motion, animated: animated) }
                        // Room is taken at once, with the words that need it, so nothing spills past
                        // the edge and the cat arrives with it; it is given back gently.
                        // (日出's card isn't: each height is a picture of its own.)
                        .animation(animated && !model.barGrowing && !(s.harbour && model.vertical) ? Pace.ease() : nil,
                                   value: model.barSize)
                        .frame(width: proxy.size.width, height: proxy.size.height,
                               alignment: model.flipped ? .bottomLeading : .topLeading)
                }
            }
            // The text itself, last, so it reads everything beneath it: glass, light and lens.
            .overlay { Ink(style: s, marked: model.marked) { content(s, motion, $0) } }
            // Over the ink, only while a correction plays: its light (see RevisedWord).
            .overlay {
                if !model.revised.isEmpty {
                    content(s, motion, .light)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
    }

    private func content(_ s: LumenStyle, _ motion: FlowMotion, _ pass: Pass) -> some View {
        Group {
            if model.vertical {
                verticalContent(s, motion, pass)
            } else {
                horizontalContent(s, motion, pass)
            }
        }
        .fixedSize()
    }

    private func horizontalContent(_ s: LumenStyle, _ motion: FlowMotion, _ pass: Pass) -> some View {
        VStack(alignment: .leading, spacing: s.headerSpacing) {
            if model.showPinyin {
                HeaderLine(model: model, style: s, pass: pass)
                    .padding(.horizontal, s.headerInset)
            }
            HStack(alignment: .center, spacing: 0) {
                horizontalCells(s, motion, pass)
                PageMark(model: model, style: s, pass: pass)
                if model.cat == .always {
                    // Room for the cat, in every pass so they all lay out alike. The cat itself
                    // sits on the glass (see body), not here.
                    Color.clear.frame(width: s.pt(CatView.size.width + 6), height: 1)
                }
            }
        }
        .padding(model.showPinyin ? s.outerPadding : s.barePadding)
    }

    private var hasFoot: Bool { model.hasPrev || model.hasNext || model.cat == .always || model.thinkingMark != .none }

    private func verticalContent(_ s: LumenStyle, _ motion: FlowMotion, _ pass: Pass) -> some View {
        VStack(alignment: .leading, spacing: s.pt(4)) {
            if model.showPinyin {
                HeaderLine(model: model, style: s, pass: pass)
                    .padding(.horizontal, s.headerInset)
            }
            verticalCells(s, motion, pass)
            // The foot of the card: arrows at one end, and the cat's corner at the other, which it
            // always has to itself.
            if hasFoot {
                HStack(spacing: s.pt(6)) {
                    // (On 日出 the arrows stand to the right: the left is where the sun's road lies on the water.)
                    if s.harbour { Spacer(minLength: s.pt(8)) }
                    PageMark(model: model, style: s, pass: pass, horizontal: true)
                    if !s.harbour { Spacer(minLength: s.pt(8)) }
                    Color.clear.frame(width: s.harbour ? s.pt(2) : s.pt(CatView.size.width + 6), height: s.pt(18))
                }
                .padding(.top, s.pt(2))
            }
        }
        .frame(minWidth: s.pt(168))
        .padding(s.cardPadding(header: model.showPinyin, foot: hasFoot))
    }

    /// A correction's light takes the colour the lens has: 流光's hue of the moment, 柔光's tint, or
    /// the accent with no 光效. A fixed blue over a pink or gold lens muddied both.
    private func correctionLight(_ s: LumenStyle, _ motion: FlowMotion) -> Color {
        switch s.effect {
        case .off: s.harbour ? HarbourLight.of(s.hour).glow.color : s.accent
        case .soft: s.lensTint
        case .flow: Spectrum.color(at: motion.time(Date()) / Spectrum.period)
        }
    }

    private func cell(_ index: Int, _ item: RimeCandidateItem, _ s: LumenStyle, _ motion: FlowMotion, _ pass: Pass) -> some View {
        // The first word of the first page: the one a further key may set right (see RevisedWord).
        let hero = index == 0 && model.pageNo == 0
        let revising = hero && !model.revised.isEmpty
        return CandidateCell(item: item, selected: index == model.highlighted, index: index,
                             lens: Double(model.highlighted),
                             vertical: model.vertical, glide: glide, moveToken: model.moveToken,
                             revised: hero ? model.revised : [:], reviseProgress: model.reviseProgress,
                             correctionLight: revising && pass == .light ? correctionLight(s, motion) : .clear,
                             style: s, pass: pass)
            .modifier(CellHit(index: index, model: model, pass: pass))
    }

    private func horizontalCells(_ s: LumenStyle, _ motion: FlowMotion, _ pass: Pass) -> some View {
        ZStack(alignment: .leading) {
            HStack(spacing: 0) {
                let split = model.laneStart ?? model.candidates.count
                ForEach(Array(model.candidates.prefix(split).enumerated()), id: \.offset) { index, item in
                    cell(index, item, s, motion, pass)
                }
                if split < model.candidates.count {
                    HStack(spacing: 0) {
                        Capsule()
                            .fill(pass == .frame ? s.accent.opacity(0.45) : .clear)
                            .frame(width: 1, height: s.pt(16))
                            .padding(.horizontal, s.pt(3))
                        if model.laneCompact {
                            LaneFold(label: model.candidates[split].label, style: s, pass: pass)
                                .modifier(CellHit(index: split, model: model, pass: pass))
                        } else {
                            ForEach(Array(model.candidates.enumerated().dropFirst(split)), id: \.offset) { index, item in
                                cell(index, item, s, motion, pass)
                            }
                        }
                    }
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { model.laneWidth = $0 }
                    .transition(.opacity)
                }
            }
            .id(model.pageNo)
            .transition(.asymmetric(
                insertion: .offset(x: 14 * model.pageDirection).combined(with: .opacity),
                removal: .offset(x: -14 * model.pageDirection).combined(with: .opacity)))
        }
        .animation(animated ? Pace.ease(0.2) : nil, value: model.pageNo)
        .backgroundPreferenceValue(CellFrameKey.self) { anchors in
            selectionOverlay(anchors: anchors, s: s, motion: motion, pass: pass, vertical: false)
        }
    }

    private func verticalCells(_ s: LumenStyle, _ motion: FlowMotion, _ pass: Pass) -> some View {
        ZStack(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 1) {
                let split = model.laneStart ?? model.candidates.count
                ForEach(Array(model.candidates.prefix(split).enumerated()), id: \.offset) { index, item in
                    cell(index, item, s, motion, pass)
                }
                if split < model.candidates.count {
                    Capsule()
                        .fill(pass == .frame ? s.accent.opacity(0.4) : .clear)
                        .frame(height: 1)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                    ForEach(Array(model.candidates.enumerated().dropFirst(split)), id: \.offset) { index, item in
                        cell(index, item, s, motion, pass)
                    }
                }
            }
            .id(model.pageNo)
            .transition(.asymmetric(
                insertion: .offset(y: 10 * model.pageDirection).combined(with: .opacity),
                removal: .offset(y: -10 * model.pageDirection).combined(with: .opacity)))
        }
        .animation(animated ? Pace.ease(0.2) : nil, value: model.pageNo)
        .backgroundPreferenceValue(CellFrameKey.self) { anchors in
            selectionOverlay(anchors: anchors, s: s, motion: motion, pass: pass, vertical: true)
        }
    }

    private func selectionOverlay(anchors: [Int: Anchor<CGRect>], s: LumenStyle, motion: FlowMotion,
                                  pass: Pass, vertical: Bool) -> some View {
        GeometryReader { proxy in
            if pass == .frame {
                let corner = s.radius - s.outerPadding.bottom
                if let hovered = model.hovered, hovered != model.highlighted, let hAnchor = anchors[hovered] {
                    let hRect = proxy[hAnchor]
                    HoverHighlight(size: hRect.size, radius: corner, style: s)
                        .offset(x: hRect.minX, y: hRect.minY)
                        .animation(animated ? .easeOut(duration: 0.12) : nil, value: model.hovered)
                }
                if !s.harbour, let anchor = anchors[model.highlighted] {  // (日出's sun is in its plate)
                    let rect = proxy[anchor]
                    let anchorPoint: UnitPoint = vertical
                        ? (model.moveDirection > 0 ? .bottom : .top)
                        : (model.moveDirection > 0 ? .trailing : .leading)
                    let stretches = animated
                    Lens(size: rect.size, radius: corner, style: s, motion: motion, glowLevel: glowLevel)
                        // Drawn out along its way as the selection moves, by SwiftUI's own clock in the
                        // same frame as the glide (see LensStretch).
                        .keyframeAnimator(initialValue: 1.0, trigger: model.moveToken) { lens, stretch in
                            lens.scaleEffect(x: vertical ? 1 - (stretch - 1) * 0.45 : stretch,
                                             y: vertical ? stretch : 1 - (stretch - 1) * 0.6, anchor: anchorPoint)
                        } keyframes: { _ in
                            KeyframeTrack {
                                if stretches {
                                    for value in LensStretch.keyframes { CubicKeyframe(value, duration: LensStretch.step) }
                                } else {
                                    MoveKeyframe(1.0)
                                }
                            }
                        }
                        .offset(x: rect.minX, y: rect.minY)
                        .animation(glide, value: model.moveToken)
                }
            }
        }
    }
}

// MARK: - Subviews

/// The lens magnifies what is under it, as a lens would, the word and its number alike, so the space
/// between them grows too instead of closing up: by a tenth where it rests, less and less over one
/// word's distance, so as the lens glides the word it leaves settles back while the one it reaches
/// swells, on the lens's own spring. Only how it's drawn changes, never the layout: nothing beside
/// it moves. It grows into the cell's own padding and never past it, about its middle across the
/// bar and to the right down the card.
struct Magnify: ViewModifier, Animatable {
    var lens: Double
    let index: Int
    let vertical: Bool
    /// How much wider it may get, in points (see LensMagnification).
    let room: CGFloat
    /// Down the card, where the word begins: it grows from there, so the words' edges stay in line.
    var pivot: CGFloat = 0

    var animatableData: Double {
        get { lens }
        set { lens = newValue }
    }

    func body(content: Content) -> some View {
        let lens = self.lens, index = self.index, vertical = self.vertical, room = self.room, pivot = self.pivot
        return content.visualEffect { effect, proxy in
            effect.scaleEffect(LensMagnification.scale(lens: lens, index: index, width: proxy.size.width, room: room),
                               anchor: vertical ? UnitPoint(x: pivot / max(proxy.size.width, 1), y: 0.5) : .center)
        }
    }
}

/// How much the lens magnifies an entry (see Magnify).
enum LensMagnification {
    nonisolated static let power = 0.1

    /// The scale of entry `index`, `width` points wide with its number, with the lens at `lens` (a
    /// panel index, fractional while it glides), when it may grow wider by no more than `room`.
    nonisolated static func scale(lens: Double, index: Int, width: CGFloat, room: CGFloat) -> CGFloat {
        let near = max(0, 1 - abs(lens - Double(index)))
        let under = near * near * (3 - 2 * near)
        return CGFloat(1 + min(power, Double(room) / max(Double(width), 1)) * under)
    }
}

/// The lens's stretch as it sets off for a new word: drawn out behind it over 0.04 s, then drawn
/// back in once, easing, over 0.14 s, a little longer than it glides (see Pace). It never pulls in past its own size or comes
/// back: its trailing edge leaves the word behind in one sweep. (It used to settle with a damped
/// wobble, which swept that edge back over the word it left, twice, and the word's ink, which
/// answers to the light behind it, flickered as it shrank.) Sampled every 7.5 ms for cubic
/// keyframes.
enum LensStretch {
    static let step = 0.0075
    static let rise = 0.04, settle = 0.14, most = 0.1
    static let keyframes: [Double] = (1...24).map { i in value(at: Double(i) * step) }

    static func value(at t: Double) -> Double {
        if t < rise { return 1 + most * (1 - pow(1 - t / rise, 2)) }
        let u = min(1, (t - rise) / settle)
        return 1 + most * (1 - u * u * (3 - 2 * u))
    }
}

private struct HeaderLine: View {
    let model: PanelModel
    let style: LumenStyle
    let pass: Pass

    var body: some View {
        let s = style
        let h = model.header
        let joint = h.lead.isEmpty || h.rest.isEmpty ? "" : "\u{2002}"
        // Corrected syllables keep the accent's colour, so a fixed typo reads at a glance; the rest is ink.
        let lead = h.lead.enumerated().reduce(Text("")) { line, item in
            let (i, syllable) = item
            let color = syllable.corrected ? pass.mark(s) : pass.ink(s.headerLead, s)
            return line + Text(i == 0 ? "" : " ") + Text(syllable.text).foregroundStyle(color)
        }
        HStack(spacing: s.pt(5)) {
            (lead + Text(joint + h.rest).foregroundStyle(pass.ink(s.headerRest, s)))
                .font(s.headerFont)
                .tracking(s.headerTracking)
                .lineLimit(1)
            if model.aiPending && model.cat == .off {  // else the cat says so
                Waiting(size: 8 * s.scale, color: pass.mark(s), moving: model.live && !model.reduceMotion)
                    .transition(.opacity)
            }
        }
        .animation(model.live ? .easeOut(duration: 0.2) : nil, value: model.aiPending)
    }
}

private struct CandidateCell: View {
    let item: RimeCandidateItem
    let selected: Bool
    /// Its place on the panel, and where the lens is (see Magnify).
    var index = 0
    var lens = 0.0
    var vertical = false
    /// When the selection moves within the same list, the words' ink changes on the lens's own
    /// spring, so the new word brightens as the light reaches it instead of before.
    var glide: Animation? = nil
    var moveToken = 0
    var revised: [Int: Character] = [:]
    var reviseProgress: CGFloat = 1
    /// The colour of a correction's light: the 光效's own (see CandidateBar.correctionLight).
    var correctionLight: Color = .clear
    let style: LumenStyle
    let pass: Pass

    var body: some View {
        let s = style
        let font = s.wordFont(chosen: selected)
        // Emoji keep their own colours: drawn as they are, not turned into ink. So does what the model
        // wrote, in an ink of its own, number and all: that says whose it is, with no sign beside it. Of a
        // word of Rime's that the model came to as well, the number alone.
        let ink = item.isEmoji ? (pass == .frame ? .primary : .clear) : item.ai ? pass.mark(s) : pass.inkColor(s)
        let strength = item.isEmoji || item.ai ? 1 : pass.inkOpacity(selected ? 1 : s.word)
        // On 日出 the sun takes the place of the chosen word's number: Space takes the word, and with a figure on
        // it the sun was a badge. (Shown after all where the settings ask for plain edges.)
        let onSun = s.harbour && selected, marked = item.ai || item.seconded
        let number = onSun && s.border ? (pass == .frame ? HarbourLight.of(s.hour).figure.color : .clear) : marked ? pass.mark(s) : pass.inkColor(s)
        let numberStrength = onSun ? (s.border ? 1 : 0) : marked ? 1 : pass.inkOpacity(selected ? s.labelSelected : s.label)
        // The word the light leaves dims as the light's soft edge goes, not before: dimmed at once
        // with the light still behind it, it first faded and then, the light gone, stood out
        // again, a flicker as it shrank.
        let inkGlide = selected || glide == nil ? glide : .easeOut(duration: Pace.step * 1.2).delay(0.02)
        HStack(spacing: 0) {
            HStack(alignment: s.harbour ? .center : .firstTextBaseline, spacing: s.labelGap) {
                Text(item.label)
                    .font(s.labelFont)
                    .monospacedDigit()
                    .frame(minWidth: s.harbour ? s.numberWidth : vertical ? s.pt(10) : nil, alignment: s.harbour ? .center : .trailing)
                    .foregroundStyle(number)
                    .opacity(numberStrength)
                    .animation(inkGlide, value: moveToken)
                Group {
                    if revised.isEmpty {
                        Text(item.text).font(font)
                            // (日出's chosen word is set heavier: at once, or SwiftUI draws every weight between, in
                            // every pass, on every frame the sun is on its way.)
                            .contentTransition(.identity)
                            .foregroundStyle(ink)
                            .opacity(strength)
                            .animation(inkGlide, value: moveToken)
                    } else {
                        RevisedWord(text: item.text, revised: revised, progress: reviseProgress, font: font, ink: ink.opacity(strength),
                                    light: correctionLight, pass: pass)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if !item.ai, item.corrected != nil {
                        Circle()
                            .fill(pass.mark(s))
                            .frame(width: s.pt(4), height: s.pt(4))
                            .opacity(selected ? 1 : 0.75)
                            .offset(x: s.pt(5), y: s.pt(2))
                    }
                }
                if !item.comment.isEmpty {
                    Text(item.comment)
                        .font(s.commentFont)
                        .foregroundStyle(pass.ink(selected ? s.labelSelected : s.label, s))
                }
            }
            .modifier(Magnify(lens: lens, index: index, vertical: vertical, room: s.harbour ? 0 : s.pt(vertical ? 12 : 6),
                              pivot: s.pt(10) + s.labelGap))
            if vertical {
                Spacer(minLength: 4)
            }
        }
        .lineLimit(1)
        .padding(vertical ? s.verticalCellPadding : s.cellPadding)
        .frame(maxWidth: vertical ? .infinity : nil, maxHeight: vertical ? nil : .infinity, alignment: .leading)
        .animation(glide, value: moveToken)
    }
}

/// The lead word with some of its characters just set right (focus-pull transition).
private struct RevisedWord: View {
    let text: String
    let revised: [Int: Character]
    let progress: CGFloat
    let font: Font
    let ink: Color
    let light: Color
    let pass: Pass

    private func solidity(_ shown: CGFloat) -> CGFloat { pass == .neutral ? min(1, shown * 4) : shown }

    private struct Run: Identifiable {
        let id: Int
        let text: String
        let before: String?
    }

    private var runs: [Run] {
        var runs: [Run] = []
        for (i, ch) in text.enumerated() {
            let was = revised[i]
            if let last = runs.last, (last.before != nil) == (was != nil) {
                runs[runs.count - 1] = Run(id: last.id, text: last.text + String(ch),
                                           before: last.before.map { $0 + String(was ?? ch) })
            } else {
                runs.append(Run(id: i, text: String(ch), before: was.map(String.init)))
            }
        }
        return runs
    }

    var body: some View {
        let p = Double(min(max(progress, 0), 1))
        let k = CGFloat(1 - pow(1 - min(1, p / 0.55), 3))
        let going = max(0, 1 - k / 0.5)
        let coming = min(1, max(0, (k - 0.08) / 0.62))
        let glow = sin(min(1, p / 0.85) * .pi) * pow(1 - p, 0.5)
        let blurGoing = 2 * min(1, k / 0.5)
        let blurComing = 2 * max(0, 1 - k / 0.7)
        HStack(spacing: 0) {
            ForEach(runs) { run in
                let word = Text(run.text).font(font).foregroundStyle(ink)
                if let before = run.before {
                    ZStack {
                        Text(before).font(font).foregroundStyle(ink)
                            .blur(radius: blurGoing)
                            .offset(y: -3.5 * k)
                            .opacity(Double(solidity(going)))
                        word
                            .blur(radius: blurComing)
                            .offset(y: 3.5 * (1 - k))
                            .opacity(Double(solidity(coming)))
                    }
                    .background {
                        if pass == .light {
                            Ellipse()
                                .fill(light)
                                .padding(.horizontal, -2)
                                .padding(.vertical, 2)
                                .blur(radius: 6)
                                .opacity(0.38 * glow)
                                .mask {
                                    ZStack {
                                        Rectangle().padding(-16)
                                        Text(before).font(font)
                                            .blur(radius: blurGoing)
                                            .offset(y: -3.5 * k)
                                            .opacity(Double(going))
                                            .blendMode(.destinationOut)
                                        Text(run.text).font(font)
                                            .blur(radius: blurComing)
                                            .offset(y: 3.5 * (1 - k))
                                            .opacity(Double(coming))
                                            .blendMode(.destinationOut)
                                    }
                                    .compositingGroup()
                                }
                                .blendMode(.plusLighter)
                        }
                    }
                } else {
                    word
                }
            }
        }
    }
}

/// Where a cell is, for the lens, hover and landing, and what a click on it picks.
private struct CellHit: ViewModifier {
    let index: Int
    let model: PanelModel
    let pass: Pass

    func body(content: Content) -> some View {
        if pass == .frame {
            content.anchorPreference(key: CellFrameKey.self, value: .bounds) { [index: $0] }
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(PanelRoot.space)) } action: { model.cellFrames[index] = $0 }
                .contentShape(Rectangle())
                .onHover { inside in
                    if inside {
                        // (Not when the words moved under a pointer that hasn't; see pointerAtUpdate.)
                        let pointer = NSEvent.mouseLocation, still = model.pointerAtUpdate
                        guard hypot(pointer.x - still.x, pointer.y - still.y) > 1 else { return }
                        model.hovered = index
                    } else if model.hovered == index {
                        model.hovered = nil
                    }
                }
                .onTapGesture { if model.visible { model.onSelect?(index) } }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(model.spoken(index))
                .accessibilityAddTraits(index == model.highlighted ? [.isButton, .isSelected] : .isButton)
                .accessibilityAction { if model.visible { model.onSelect?(index) } }
        } else {
            content
        }
    }
}

/// Three dots, one after another: the model has been asked.
struct Waiting: View {
    let size: CGFloat
    let color: Color
    let moving: Bool

    var body: some View {
        Image(systemName: "ellipsis")
            .font(.system(size: size, weight: .bold))
            .foregroundStyle(color)
            .symbolEffect(.variableColor.iterative, options: .repeating, isActive: moving && color != .clear)
    }
}

/// The AI lane folded down at the screen's edge: just its first number (which still takes it, as Tab does).
private struct LaneFold: View {
    let label: String
    let style: LumenStyle
    let pass: Pass

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: style.labelGap) {
            Text(label).font(style.labelFont).monospacedDigit()
            Text(verbatim: "⋯").font(style.wordFont(chosen: false))
        }
        .foregroundStyle(pass.mark(style))
        .fixedSize()
        .padding(style.cellPadding)
    }
}

/// The cat at the glass's bottom right corner, kept inside its outline: bathed in a whisper of the
/// glass's current light (rim light) so it belongs to the same optical world as the panel.
private struct CatCorner: View {
    let model: PanelModel
    let style: LumenStyle
    let motion: FlowMotion
    let animated: Bool

    var body: some View {
        let s = style
        if model.cat == .always || (model.cat == .thinking && model.catRise > 0) {
            Group {
                if s.effect == .flow {
                    TimelineView(.animation(minimumInterval: 1.0 / 15, paused: motion.paused)) { context in
                        cat(rim: Spectrum.color(at: motion.time(context.date) / Spectrum.period, lightness: 0.80, chroma: 0.18), 0.55)
                    }
                } else {
                    cat(rim: s.effect == .soft ? s.softTint : .white, s.effect == .soft ? 0.55 : 0.22)
                }
            }
            .scaleEffect(s.scale, anchor: .bottomTrailing)
            .frame(width: CatView.size.width * s.scale, height: CatView.size.height * s.scale, alignment: .bottomTrailing)
            // While it thinks the cat stands right where the page arrows were.
            .padding(.trailing, s.pt(model.cat == .thinking && !model.vertical ? 5.5 : 10))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            .clipShape(RoundedRectangle(cornerRadius: s.radius, style: .continuous).inset(by: 0.75))
            .allowsHitTesting(false)
        }
    }

    private func cat(rim: Color, _ strength: Double) -> some View {
        CatView(look: look, face: face, thinking: model.thinking, rise: model.catRise,
                moving: animated, accent: style.accent, rimColor: rim, rimStrength: strength)
            .animation(animated ? .spring(response: 0.35, dampingFraction: 0.75) : nil, value: look)
    }

    /// The cat's view of the bar: where the chosen word is (-1 far to its left), and its face.
    private var look: CGFloat {
        let count = model.laneStart ?? model.candidates.count
        guard count > 1 else { return -0.3 }
        return -1 + 0.85 * CGFloat(min(model.highlighted, count - 1)) / CGFloat(count - 1)
    }

    private var face: CatFace {
        model.candidates.indices.contains(model.highlighted) ? CatFace.of(model.candidates[model.highlighted].text) : .calm
    }
}

/// Clickable page indicator chevrons. While AI assist thinks, what says so (the cat, or a spark)
/// takes their place across the bar, so nothing beside them moves for it; down the card there's
/// room for both.
private struct PageMark: View {
    let model: PanelModel
    let style: LumenStyle
    let pass: Pass
    var horizontal = false

    @State private var hoverPrev = false
    @State private var hoverNext = false

    var body: some View {
        let s = style
        let pages = model.hasPrev || model.hasNext
        if horizontal {
            HStack(spacing: s.pt(6)) {
                if pages {
                    arrow("chevron.left", enabled: model.hasPrev, hovered: $hoverPrev, delta: -1)
                    arrow("chevron.right", enabled: model.hasNext, hovered: $hoverNext, delta: 1)
                }
                if model.thinkingMark == .spark { spark }
            }
            .font(.system(size: 7.5 * s.scale, weight: .bold))
            .padding(.leading, s.pt(8))
        } else if pages || model.thinkingMark != .none {
            VStack(spacing: s.pt(1)) {
                arrow("chevron.up", enabled: model.hasPrev, hovered: $hoverPrev, delta: -1)
                arrow("chevron.down", enabled: model.hasNext, hovered: $hoverNext, delta: 1)
            }
            .font(.system(size: 7.5 * s.scale, weight: .bold))
            .opacity(arrowsShown)
            .overlay { if model.thinkingMark == .spark { spark } }
            .padding(.leading, s.pt(2))
            .padding(.trailing, s.pt(7))
        }
    }

    /// The arrows make way as the cat comes up, and come back as it goes.
    private var arrowsShown: Double {
        if model.thinkingMark == .spark { return 0 }
        return model.cat == .thinking ? 1 - min(1, Double(model.catRise) * 1.6) : 1
    }

    private var spark: some View {
        Waiting(size: 9 * style.scale, color: pass.mark(style), moving: model.live && !model.reduceMotion)
    }

    @ViewBuilder
    private func arrow(_ systemName: String, enabled: Bool, hovered: Binding<Bool>, delta: Int) -> some View {
        let strength = enabled ? (hovered.wrappedValue ? 0.95 : 0.6) : 0.2
        // A target a few points wider than the glyph, taken back out of the layout, so it's
        // easier to hit and lays out (and looks) exactly as before.
        let icon = Image(systemName: systemName)
            .foregroundStyle(pass.ink(strength, style))
            .padding(style.pt(2))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .contentShape(Rectangle())
            .padding(.horizontal, -6)
            .padding(.vertical, -2)
        if pass == .frame && enabled {
            icon
                .onHover { hovered.wrappedValue = $0 }
                .onTapGesture { if model.visible { model.onPage?(delta) } }
        } else {
            icon
        }
    }
}

// MARK: - Toast & Status

/// The 中 / A switch: both modes on a small glass capsule, the lens resting on the active one.
struct ToastView: View {
    let model: PanelModel
    @Environment(\.colorScheme) private var scheme
    @Environment(\.panelAccessibility) private var access

    var body: some View {
        let s = model.style(scheme, access)
        let motion = FlowMotion(style: s, reduceMotion: model.reduceMotion, shown: model.live)
        let glowLevel: Double = 1
        let outerGlowLevel = pow(Double(model.reveal), 3)
        let segment = Self.segment(s), inset = s.pt(3)
        let lensX = model.toastChinese ? 0 : segment.width
        glyphs(.frame, s)
            .background(alignment: .leading) {
                if !s.harbour {
                    Lens(size: segment, radius: segment.height / 2, style: s, motion: motion, glowLevel: glowLevel)
                        .offset(x: lensX)
                }
            }
            .padding(inset)
            .background {
                GlassPlate(style: s, radius: segment.height / 2 + inset, motion: motion,
                           light: CGRect(origin: CGPoint(x: inset + lensX, y: inset), size: segment),
                           glowLevel: glowLevel, outerGlowLevel: outerGlowLevel, shadowLevel: pow(Double(model.reveal), 2),
                           sun: CGPoint(x: inset + lensX + segment.width / 2, y: inset + segment.height / 2))
            }
            .overlay { Ink(style: s, marked: false) { glyphs($0, s).padding(inset) } }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(model.toastChinese
                                ? L10n.t("toast.chinese", fallback: "中文")
                                : L10n.t("toast.english", fallback: "英文"))
    }

    private static func segment(_ s: LumenStyle) -> CGSize { CGSize(width: s.pt(26), height: s.pt(22)) }

    private func glyphs(_ pass: Pass, _ s: LumenStyle) -> some View {
        HStack(spacing: 0) {
            glyph("中", font: .system(size: 12.5 * s.scale, weight: s.harbour ? .regular : .medium), on: model.toastChinese, pass, s)
            glyph("A", font: .system(size: 12 * s.scale, weight: s.harbour ? .medium : .semibold, design: .rounded), on: !model.toastChinese, pass, s)
        }
    }

    private func glyph(_ text: String, font: Font, on: Bool, _ pass: Pass, _ s: LumenStyle) -> some View {
        let segment = Self.segment(s)
        return Text(text)
            .font(font)
            .foregroundStyle(s.harbour && on ? (pass == .frame ? HarbourLight.of(s.hour).figure.color : .clear) : pass.ink(on ? 1 : s.label, s))
            .frame(width: segment.width, height: segment.height)
    }
}

/// A calm frosted-glass status pill shown when the engine is deploying dictionaries.
struct StatusToastView: View {
    let model: PanelModel
    @Environment(\.colorScheme) private var scheme
    @Environment(\.panelAccessibility) private var access

    var body: some View {
        let s = model.style(scheme, access, effect: .off)
        let motion = FlowMotion(style: s, reduceMotion: model.reduceMotion, shown: model.live)
        let inset = EdgeInsets(top: s.pt(6), leading: s.pt(11), bottom: s.pt(6), trailing: s.pt(12))
        label(.frame, s)
            .padding(inset)
            .background { GlassPlate(style: s, radius: s.pt(13), motion: motion, shadowLevel: pow(Double(model.reveal), 2)) }
            .overlay { Ink(style: s) { label($0, s).padding(inset) } }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(model.statusText)
    }

    private func label(_ pass: Pass, _ s: LumenStyle) -> some View {
        HStack(spacing: s.pt(6)) {
            Circle()
                .fill(pass.mark(s))
                .frame(width: s.pt(5.5), height: s.pt(5.5))
            Text(model.statusText)
                .font(.system(size: 12.5 * s.scale, weight: s.harbour ? .regular : .medium))
                .foregroundStyle(pass.ink(0.9, s))
                .lineLimit(1)
        }
        .fixedSize()
    }
}
