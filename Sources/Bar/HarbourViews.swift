import SwiftUI

/// 日出's plate: the harbour behind glass, the sun beside the chosen word, and the shade it all throws.
///
/// Like Luma's other glass it goes by the page and not by the system's appearance. Both pictures are always
/// there. Under them the page, blurred and pushed until it is either white or black, decides: multiplied
/// into white the light picture shows and into black it is gone, and then the dark one, taken only where it
/// is the lighter of the two, shows on the black.
struct HarbourPlate: View {
    let style: LumenStyle
    let radius: CGFloat
    let kind: Harbour.Kind
    /// The middle of the sun, in the plate's coordinates.
    let sun: CGPoint?
    /// Bumped when the selection moves by hand: only then does the sun travel (`glide`).
    var moveToken = 0
    var glide: Animation?
    var shadowLevel: Double = 1

    var body: some View {
        GeometryReader { proxy in
            let s = style, size = proxy.size, unit = s.brush
            // (Round corners, not the system's squarish ones: the light along the edge is worked out for these.)
            let shape = RoundedRectangle(cornerRadius: min(radius, size.height / 2), style: .circular)
            let light = HarbourLight.of(s.hour), horizon = size.height - s.water(kind, height: size.height)
            ZStack(alignment: .topLeading) {
                shade(shape, light)
                if s.solid {
                    shape.fill(s.dark ? .black : .white)
                    slab(size, dark: s.dark)
                } else {
                    Group {
                        if #available(macOS 26.0, *) {
                            FrostedBackdrop(material: .hudWindow, dark: true).clipShape(shape)
                        } else {
                            FrostedBackdrop(material: .popover).clipShape(shape)
                        }
                        ForEach(Array(s.harbourTone.enumerated()), id: \.offset) { _, step in
                            shape.fill(Color(white: step.level).opacity(step.share)).blendMode(step.mode)
                        }
                    }
                    slab(size, dark: false).blendMode(.multiply)
                    slab(size, dark: true).blendMode(.lighten)
                }
                if let sun {
                    Group {
                        // Where the sun stands, the edge of the glass takes its colour.
                        rim(shape, light, sun, unit)
                        if let road = Harbour.road(s.hour, density: Double(unit) * 2) {
                            Image(decorative: road, scale: 2).resizable()
                                .frame(width: 36 * unit, height: 18 * unit)
                                .position(x: sun.x, y: horizon + 9 * unit)
                                .mask { shape }
                        }
                        SunInHaze(style: s, horizon: kind == .row ? Double((horizon - sun.y) / unit) : nil)
                            .scaleEffect(kind == .chip ? 1.24 : 1)
                            .position(sun)
                            .mask { shape }
                    }
                    .animation(glide, value: moveToken)
                }
                if s.border { shape.strokeBorder(Color.white.opacity(0.7), lineWidth: 1).blendMode(.difference) }
            }
        }
    }

    @ViewBuilder private func slab(_ size: CGSize, dark: Bool) -> some View {
        let canvas = style.canvas(kind, dark: dark, height: size.height, radius: min(radius, size.height / 2))
        if let image = Harbour.slab(canvas, width: Int((size.width * 2).rounded())) {
            Image(decorative: image, scale: 2)
        }
    }

    private func rim(_ shape: RoundedRectangle, _ light: HarbourLight, _ sun: CGPoint, _ unit: CGFloat) -> some View {
        let glow = light.glow.color, reach = 62 * unit
        return Color.clear
            .overlay {
                Rectangle()
                    .fill(RadialGradient(stops: [.init(color: glow, location: 0), .init(color: glow.opacity(0.55), location: 0.5), .init(color: glow.opacity(0), location: 1)],
                                         center: .center, startRadius: 0, endRadius: reach))
                    .frame(width: reach * 2, height: reach * 2)
                    .position(sun)
            }
            .mask { shape.strokeBorder(lineWidth: 1) }
            .opacity(0.85)
    }

    /// Coloured glass throws coloured shade: on a light page a tint of its water, on a dark one just dark.
    /// (Each is masked and faded by itself: grouped, the coloured one couldn't multiply with the page, and
    /// lit up a dark one instead.)
    @ViewBuilder private func shade(_ shape: RoundedRectangle, _ light: HarbourLight) -> some View {
        let unit = style.brush, level = min(max(shadowLevel, 0), 1)
        shape.fill(Color.black.opacity(0.10)).blur(radius: 1.5).offset(y: 1).mask { Outside(shape: shape) }.opacity(level)
        shape.fill(Color.black.opacity(0.07)).blur(radius: 14).offset(y: 7).mask { Outside(shape: shape) }.opacity(level)
        shape.inset(by: 9 * unit).fill(light.cast.color.opacity(0.62)).blur(radius: 12 * unit).offset(y: 14 * unit)
            .mask { Outside(shape: shape) }.opacity(level).blendMode(.multiply)
    }
}

/// The sun, or at night the moon, in its haze: 100 by 60 points of the design.
struct SunInHaze: View {
    let style: LumenStyle
    /// How far below its middle the haze ends, in points of the design; nil where it ends nowhere.
    var horizon: Double?

    var body: some View {
        if let image = Harbour.sun(style.hour, horizon: horizon.map { ($0 * 2).rounded() / 2 }, density: Double(style.brush) * 2) {
            Image(decorative: image, scale: 2).resizable().frame(width: 100 * style.brush, height: 60 * style.brush)
        }
    }
}

extension LumenStyle {
    /// A point of 日出's design, which is given for words of 19 points, in the panel's.
    var brush: CGFloat { 15 * scale / 19 }

    /// How much of the plate, from its foot, is water. On the card the words all stand in the sky, so ↓ brings
    /// the sun down towards the sea and ↑ takes it up again.
    func water(_ kind: Harbour.Kind, height: CGFloat) -> CGFloat {
        switch kind {
        case .row: 23 * brush
        case .card: 32 * brush
        case .chip: height * 0.24
        }
    }

    /// What Harbour paints for a plate this high.
    func canvas(_ kind: Harbour.Kind, dark: Bool, height: CGFloat, radius: CGFloat) -> Harbour.Canvas {
        let water = water(kind, height: height)
        return Harbour.Canvas(hour: hour, dark: dark, kind: kind, height: max(2, Int((height * 2).rounded())),
                              horizon: max(1, Int(((height - water) * 2).rounded())), density: Double(brush) * 2, radius: Double(radius / brush))
    }

    /// How far in from the plate's edge its first word starts.
    static func firstWord(_ vertical: Bool, size: LumaTextSize) -> CGFloat {
        let s = LumenStyle(dark: false, size: size, glass: .sunrise)
        return (vertical ? s.cardPadding(header: false, foot: false).leading + s.verticalCellPadding.leading : s.barePadding.leading + s.cellPadding.leading)
            + s.numberWidth + s.labelGap
    }

    /// Where the sun stands in a candidate's cell: behind its number.
    func sun(in cell: CGRect, vertical: Bool) -> CGPoint {
        CGPoint(x: cell.minX + (vertical ? verticalCellPadding.leading : cellPadding.leading) + numberWidth / 2, y: cell.midY)
    }
}
