import AppKit
import SwiftUI

/// 日出: the bar as a slab of glass with a harbour in haze inside it. One place in four lights, after
/// Monet's habit of painting the same view through the day; the chosen word has the sun beside it.
///
/// Every colour is given by OKLCH, how light it looks, how strong it is and its hue, because the
/// pictures live on that: the haze is nearly grey and of one family of hues in each, and only the sun is
/// a colour. (On "Impression, Sunrise" the haze measures a chroma of .02 to .05, and the sun is no
/// lighter than the sky round it, only warmer.)
enum LumaHour: String, CaseIterable, Identifiable {
    case auto, dawn, day, dusk, night

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: return L10n.t("hour.auto", fallback: "跟着时间")
        case .dawn: return L10n.t("hour.dawn", fallback: "清晨")
        case .day: return L10n.t("hour.day", fallback: "白天")
        case .dusk: return L10n.t("hour.dusk", fallback: "黄昏")
        case .night: return L10n.t("hour.night", fallback: "夜里")
        }
    }

    /// The light it is at `date` by the clock Luma keeps, for `auto`; otherwise the one chosen.
    func light(at date: Date = Date(), in zone: TimeZone = LumaClock.zone) -> LumaHour {
        self == .auto ? Self.at(hour: LumaClock.hour(at: date, in: zone)) : self
    }

    static func at(hour: Int) -> LumaHour {
        switch hour {
        case 5..<9: .dawn
        case 9..<16: .day
        case 16..<20: .dusk
        default: .night
        }
    }
}

/// A colour by OKLCH, mixed as thin coats of paint do, through grey and not round the rainbow.
struct Pigment {
    /// Lightness, and the two axes of colour.
    var lab: SIMD3<Double>

    init(_ lightness: Double, _ chroma: Double, _ hue: Double) {
        lab = [lightness, chroma * cos(hue * .pi / 180), chroma * sin(hue * .pi / 180)]
    }

    private init(lab: SIMD3<Double>) { self.lab = lab }

    var lightness: Double { lab.x }
    var chroma: Double { (lab.y * lab.y + lab.z * lab.z).squareRoot() }
    var hue: Double { atan2(lab.z, lab.y) * 180 / .pi }

    func mixed(_ other: Pigment, _ share: Double) -> Pigment { Pigment(lab: lab + (other.lab - lab) * share) }
    /// Lighter by `light`, its strength times `strength`, its hue turned by `turn` degrees.
    func shifted(_ light: Double, strength: Double = 1, turn: Double = 0) -> Pigment { Pigment(lightness + light, chroma * strength, hue + turn) }

    /// Red, green and blue in sRGB, 0 to 1.
    var rgb: SIMD3<Double> { Self.encode(Self.linear(lab)) }

    static func linear(_ c: SIMD3<Double>) -> SIMD3<Double> {
        let l = c.x + 0.3963377774 * c.y + 0.2158037573 * c.z, m = c.x - 0.1055613458 * c.y - 0.0638541728 * c.z, s = c.x - 0.0894841775 * c.y - 1.291485548 * c.z
        let l3 = l * l * l, m3 = m * m * m, s3 = s * s * s
        let r = 4.0767416621 * l3 - 3.3077115913 * m3 + 0.2309699292 * s3
        let g = -1.2684380046 * l3 + 2.6097574011 * m3 - 0.3413193965 * s3
        let b = -0.0041960863 * l3 - 0.7034186147 * m3 + 1.707614701 * s3
        return SIMD3(r, g, b).clamped(lowerBound: .zero, upperBound: .one)
    }

    private static func encode(_ c: SIMD3<Double>) -> SIMD3<Double> {
        func f(_ v: Double) -> Double { v <= 0.0031308 ? 12.92 * v : 1.055 * pow(v, 1 / 2.4) - 0.055 }
        return [f(c.x), f(c.y), f(c.z)]
    }

    var color: Color { let c = rgb; return Color(.sRGB, red: c.x, green: c.y, blue: c.z) }
    func cg(_ alpha: Double = 1) -> CGColor { let c = rgb; return CGColor(srgbRed: c.x, green: c.y, blue: c.z, alpha: alpha) }
}

/// The colours of one light.
struct HarbourLight {
    /// The sky from its top to the horizon, and the water from there to the front.
    struct Tones { let up, mid, low, near, deep: Pigment }

    /// For a light page and for a dark one.
    let light, dark: Tones
    /// The sun; at night, the moon.
    let disc: Pigment
    /// The number on it.
    let figure: Pigment
    /// What the words are written in: the picture's own deepest colour on the light one, and the palest on the dark.
    let ink, foam: Pigment
    /// What fainter text leans towards: a haze halfway between the two.
    var faint: Pigment { Pigment(0.60, 0.035, ink.hue) }

    /// What the disc lends the edge of the glass beside it, and the word's light on its way into the text.
    var glow: Pigment { Pigment(min(0.96, disc.lightness + 0.13), disc.chroma * 0.95, disc.hue + 10) }
    /// The shade coloured glass throws.
    var cast: Pigment {
        let through = light.deep.mixed(light.low, 0.35)
        return Pigment(light.deep.lightness - 0.16, min(0.11, through.chroma * 1.7), through.hue)
    }

    static func of(_ hour: LumaHour) -> HarbourLight {
        switch hour.light() {
        case .dawn, .auto: dawn
        case .day: day
        case .dusk: dusk
        case .night: night
        }
    }

    private static func tones(_ up: Pigment, _ mid: Pigment, _ low: Pigment, _ near: Pigment, _ deep: Pigment) -> Tones {
        Tones(up: up, mid: mid, low: low, near: near, deep: deep)
    }

    static let dawn = HarbourLight(
        light: tones(Pigment(0.812, 0.042, 268), Pigment(0.858, 0.034, 325), Pigment(0.905, 0.056, 55), Pigment(0.862, 0.027, 245), Pigment(0.775, 0.044, 242)),
        dark: tones(Pigment(0.245, 0.038, 266), Pigment(0.295, 0.038, 290), Pigment(0.425, 0.070, 46), Pigment(0.305, 0.029, 262), Pigment(0.215, 0.035, 252)),
        disc: Pigment(0.668, 0.176, 37), figure: Pigment(0.99, 0.01, 80),
        ink: Pigment(0.345, 0.075, 285), foam: Pigment(0.935, 0.022, 70))
    static let day = HarbourLight(
        light: tones(Pigment(0.832, 0.054, 240), Pigment(0.885, 0.034, 230), Pigment(0.935, 0.030, 95), Pigment(0.878, 0.032, 222), Pigment(0.792, 0.050, 230)),
        dark: tones(Pigment(0.285, 0.042, 244), Pigment(0.340, 0.035, 234), Pigment(0.440, 0.029, 196), Pigment(0.335, 0.032, 226), Pigment(0.240, 0.038, 232)),
        disc: Pigment(0.845, 0.128, 84), figure: Pigment(0.28, 0.04, 60),
        ink: Pigment(0.350, 0.062, 240), foam: Pigment(0.945, 0.016, 200))
    static let dusk = HarbourLight(
        light: tones(Pigment(0.778, 0.054, 305), Pigment(0.832, 0.056, 355), Pigment(0.892, 0.084, 64), Pigment(0.835, 0.052, 25), Pigment(0.740, 0.050, 310)),
        dark: tones(Pigment(0.260, 0.048, 292), Pigment(0.325, 0.058, 338), Pigment(0.465, 0.102, 46), Pigment(0.320, 0.048, 338), Pigment(0.225, 0.042, 282)),
        disc: Pigment(0.642, 0.192, 35), figure: Pigment(0.99, 0.01, 80),
        ink: Pigment(0.330, 0.085, 325), foam: Pigment(0.935, 0.026, 60))
    static let night = HarbourLight(
        light: tones(Pigment(0.772, 0.070, 273), Pigment(0.808, 0.058, 266), Pigment(0.890, 0.032, 245), Pigment(0.815, 0.048, 256), Pigment(0.715, 0.070, 264)),
        dark: tones(Pigment(0.190, 0.042, 270), Pigment(0.235, 0.038, 263), Pigment(0.335, 0.032, 246), Pigment(0.240, 0.032, 256), Pigment(0.165, 0.035, 264)),
        disc: Pigment(0.972, 0.030, 95), figure: Pigment(0.30, 0.035, 265),
        ink: Pigment(0.340, 0.085, 268), foam: Pigment(0.930, 0.018, 250))
}

/// Smooth noise from a table, the same every time for a seed.
struct Grain {
    private let table: [Float]

    init(seed: Int) {
        var dice = Dice(seed)
        table = (0..<4096).map { _ in Float(dice.roll()) }
    }

    /// 0 to 1 at a point, over `octaves` finer and fainter layers.
    func at(_ x: Double, _ y: Double, octaves: Int = 1) -> Double {
        table.withUnsafeBufferPointer { t in
            var (x, y, sum, weight, total) = (x, y, 0.0, 1.0, 0.0)
            for k in 0..<octaves {
                let u = x + Double(k) * 17.3, v = y + Double(k) * 29.7
                let i = Int(u.rounded(.down)), j = Int(v.rounded(.down))
                var fx = u - Double(i), fy = v - Double(j)
                fx = fx * fx * (3 - 2 * fx)
                fy = fy * fy * (3 - 2 * fy)
                let a = Double(t[(i & 63) + (j & 63) * 64]), b = Double(t[((i + 1) & 63) + (j & 63) * 64])
                let c = Double(t[(i & 63) + ((j + 1) & 63) * 64]), d = Double(t[((i + 1) & 63) + ((j + 1) & 63) * 64])
                sum += weight * ((a + (b - a) * fx) * (1 - fy) + (c + (d - c) * fx) * fy)
                total += weight
                weight /= 2
                x *= 2.1
                y *= 2.1
            }
            return sum / total
        }
    }
}

/// Chance that comes out the same each time.
struct Dice {
    private var state: Int
    init(_ seed: Int) { state = seed }
    mutating func roll() -> Double {
        state = state * 48271 % 2147483647
        return Double(state) / 2147483647
    }
}

/// Paints the harbour and pours the glass over it. Measures here are the design's own: points with words
/// of 19 points (`LumenStyle.brush` turns them into the panel's).
///
/// A picture is painted once, much wider than any bar, and a bar is a window onto it, so the view stands
/// still while the bar grows and shrinks with its words.
enum Harbour {
    /// What the picture is for, which says how much of it there has to be.
    enum Kind: Int { case row = 1660, card = 700, chip = 240 }

    struct Canvas: Hashable {
        let hour: LumaHour
        let dark: Bool
        let kind: Kind
        /// The height, and how far down the horizon is, in pixels.
        let height, horizon: Int
        /// Pixels to a point of the design.
        let density: Double
        /// The corner's radius, in points of the design.
        let radius: Double
    }

    /// Pixels, red green blue and how solid, row by row from the top.
    final class Picture {
        let width, height: Int
        var pixels: [UInt8]
        init(width: Int, height: Int) {
            (self.width, self.height) = (width, height)
            pixels = [UInt8](repeating: 255, count: width * height * 4)
        }
    }

    // MARK: - The view

    static func paint(_ canvas: Canvas) -> Picture {
        let D = canvas.density, W = Int(Double(canvas.kind.rawValue) * D), H = canvas.height, sea = canvas.horizon
        let light = HarbourLight.of(canvas.hour), T = canvas.dark ? light.dark : light.light
        let picture = Picture(width: W, height: H)
        let steps = 160
        func ramp(_ stops: [(Double, Pigment)], _ t: Double) -> Pigment {
            for i in 1..<stops.count where t <= stops[i].0 {
                let k = max(0, (t - stops[i - 1].0) / (stops[i].0 - stops[i - 1].0))
                return stops[i - 1].1.mixed(stops[i].1, k * k * (3 - 2 * k))
            }
            return stops[stops.count - 1].1
        }
        let sky = (0...steps).map { ramp([(0, T.up), (0.5, T.mid), (1, T.low)], Double($0) / Double(steps)).lab }
        let water = (0...steps).map { ramp([(0, T.low.mixed(T.near, 0.18)), (0.42, T.near), (1, T.deep)], Double($0) / Double(steps)).lab }
        let bank = Grain(seed: 21), brush = Grain(seed: 33), swell = Grain(seed: 9)
        // A far shore, hardly there: how high it stands over the horizon, and its colour.
        let shore = (0..<W).map { max(0, swell.at(Double($0) / D / 150, 5, octaves: 3) - 0.46) * 24 * D }
        let land = T.mid.mixed(T.deep, 0.75).rgb * 255
        let clamp = { (v: Double) in min(1, max(0, v)) }

        picture.pixels.withUnsafeMutableBufferPointer { buffer in
            let out = buffer.baseAddress!, shades = Self.shades
            DispatchQueue.concurrentPerform(iterations: H) { y in
                var dice = Dice(1000 + y * 77), p = out + y * W * 4
                let v = Double(y) / D, above = y < sea, a = above ? Double(y) / Double(max(1, sea)) : Double(y - sea) / Double(max(1, H - sea))
                for x in 0..<W {
                    let u = Double(x) / D
                    // Broad banks of haze carry the sky up and down; the bristles of a wide brush run through it all.
                    let drift = bank.at(u / 260, v / 23, octaves: 3) - 0.5, bristle = (brush.at(u / 130, v / 0.85, octaves: 2) - 0.5) * 0.022
                    let speck = (dice.roll() - 0.5) * 0.011
                    var c: SIMD3<Double>
                    if above {
                        c = sky[Int(clamp(a + drift * 0.62) * Double(steps) + 0.5)]
                        c.x += bristle + speck + drift * 0.03
                    } else {
                        c = water[Int(clamp(a + drift * 0.22) * Double(steps) + 0.5)]
                        c.x += bristle * (0.6 + a) + speck
                            + (swell.at(u / (30 + a * 80), v / (1.1 + a * 2.5), octaves: 2) - 0.5) * (0.03 + a * 0.045)
                    }
                    let rgb = Pigment.linear(c) * Double(shades.count - 1)
                    var r = Double(shades[Int(rgb.x)]), g = Double(shades[Int(rgb.y)]), b = Double(shades[Int(rgb.z)])
                    let up = shore[x], over = Double(sea) - Double(y) - 0.5
                    if up > 0.3, over > -0.8 * D, over < up {
                        let haze = min(1, (up - over) / (0.9 * D)) * (0.16 + 0.14 * clamp(over / up))
                        r += (land.x - r) * haze
                        g += (land.y - g) * haze
                        b += (land.z - b) * haze
                    }
                    p[0] = UInt8(r); p[1] = UInt8(g); p[2] = UInt8(b)
                    p += 4
                }
            }
            // Light on the water: fine and close together far off, longer and looser in front.
            guard H > sea, let c = CGContext(data: out, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4, space: Self.space,
                                             bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return }
            c.translateBy(x: 0, y: CGFloat(H))
            c.scaleBy(x: D, y: -D)
            c.setLineCap(.round)
            var dice = Dice(4711)
            let depth = Double(H - sea) / D, from = Double(sea) / D, across = Double(W) / D
            for _ in 0..<Int(0.0985 * across * depth) {
                let a = pow(dice.roll(), 1.25), y = from + 0.8 + a * depth, l = 3 + a * 46 * dice.roll() + dice.roll() * 6, x = dice.roll() * across
                let lit = dice.roll() < 0.55
                c.setStrokeColor((lit ? T.low.mixed(T.near, a * 0.5) : T.deep.mixed(T.up, 0.25)).cg((0.07 + dice.roll() * 0.16) * (lit ? 1 : 0.9)))
                c.setLineWidth(0.3 + a * 0.75)
                c.move(to: CGPoint(x: x, y: y))
                c.addQuadCurve(to: CGPoint(x: x + l, y: y + (dice.roll() - 0.5) * 0.4), control: CGPoint(x: x + l / 2, y: y + (dice.roll() - 0.5) * a))
                c.strokePath()
            }
        }
        return picture
    }

    private static let space = CGColorSpace(name: CGColorSpace.sRGB)!
    /// From light as it adds up to light as it's stored, for 16384 steps between none and full.
    private static let shades: [UInt8] = (0..<16384).map { i in
        let v = Double(i) / 16383
        return UInt8((255 * (v <= 0.0031308 ? 12.92 * v : 1.055 * pow(v, 1 / 2.4) - 0.055)).rounded())
    }

    // MARK: - The glass

    /// The slab: flat in the middle, where the picture is as it is; towards the edge its surface curves
    /// away, so the edge shows what lies further in, and the light of the horizon ends up along the rim.
    /// Light from the upper left catches there in one hairline, and a little leaves at the lower right.
    private struct Glass {
        static let band = 13.0, bend = 30.0, clear = 0.88
        let picture: Picture
        let dark: Bool
        let density: Double, radius: Double

        /// How solid the slab's middle is. Over a dark page the picture replaces what is there, and nothing of
        /// it is let through.
        var clear: Double { dark ? 1 : Self.clear }
        /// A little light on its upper half, `y` pixels down.
        func sheen(_ y: Int) -> Double { max(0, 1 - Double(y) / (Double(picture.height) * 0.6)) * (dark ? 0.03 : 0.07) }

        /// One pixel of the edge, `depth` in from it, whose way out is (nx, ny), taken from the picture at (x, y).
        func edge(_ x: Int, _ y: Int, _ depth: Double, _ nx: Double, _ ny: Double, _ from: UnsafePointer<UInt8>, _ to: UnsafeMutablePointer<UInt8>) {
            let band = min(Self.band * density, Double(picture.height) * 0.3), bend = min(Self.bend * density, Double(picture.height) * 0.55)
            let t = min(1, max(0, 1 - max(0, depth) / band))
            let slope = t * t * (3 - 2 * t), push = bend * pow(t, 3.2)
            let sx = min(picture.width - 1, max(0, Int((Double(x) - nx * push).rounded())))
            let sy = min(picture.height - 1, max(0, Int((Double(y) - ny * push).rounded())))
            let face = nx * -0.42 + ny * -0.91, lit = max(0, face) * slope, back = max(0, -face) * slope
            let rim = max(0, 1 - abs(depth - 0.55 * density) / (0.75 * density)), glint = rim * (0.22 + 0.78 * pow(abs(face), 2.2))
            let up = min(0.92, (dark ? 0.13 : 0.26) * pow(lit, 1.6) + (dark ? 0.07 : 0.16) * pow(back, 2.4) + (dark ? 0.42 : 0.80) * glint)
            let down = 1 - (dark ? 0.10 : 0.05) * back * (1 - t)
            let solid = min(1, max(0, depth + 0.5)) * min(1, clear + (1 - clear) * t)
            let k = (sy * picture.width + sx) * 4, sheen = sheen(y)
            for q in 0..<3 {
                let c = Double(from[k + q]), v = (c + (255 - c) * sheen) * down
                to[q] = UInt8(min(255, (v + (255 - v) * up) * solid))
            }
            to[3] = UInt8(255 * solid)
        }

        /// The picture behind glass with an edge above and below and no ends: what every bar this high has
        /// in common.
        func strip() -> Picture {
            let W = picture.width, H = picture.height, out = Picture(width: W, height: H), band = Int((Self.band * density).rounded(.up))
            picture.pixels.withUnsafeBufferPointer { from in
                out.pixels.withUnsafeMutableBufferPointer { to in
                    let from = from.baseAddress!, to = to.baseAddress!
                    DispatchQueue.concurrentPerform(iterations: H) { y in
                        let light = sheen(y), solid = clear, i = y * W * 4
                        for x in stride(from: i, to: i + W * 4, by: 4) {
                            for q in 0..<3 { let v = Double(from[x + q]); to[x + q] = UInt8((v + (255 - v) * light) * solid) }
                            to[x + 3] = UInt8(255 * solid)
                        }
                        let top = y < H / 2, depth = Double(top ? y : H - 1 - y) + 0.5
                        guard Int(depth) < min(band, H / 3) else { return }
                        for x in 0..<W { edge(x, y, depth, 0, top ? -1 : 1, from, to + i + x * 4) }
                    }
                }
            }
            return out
        }

        /// A slab `width` pixels wide, cut from the strip and given its two ends.
        func cut(_ strip: Picture, width: Int, from offset: Int) -> CGImage? {
            let H = strip.height, out = Picture(width: width, height: H), offset = min(offset, max(0, strip.width - width))
            let r = min(radius * density, Double(min(width, H)) / 2), band = min(Glass.band * density, Double(H) * 0.3), reach = min(width / 2, Int(max(r, band).rounded(.up)))
            let halfW = Double(width) / 2, halfH = Double(H) / 2
            strip.pixels.withUnsafeBufferPointer { strip in
                picture.pixels.withUnsafeBufferPointer { from in
                    out.pixels.withUnsafeMutableBufferPointer { to in
                        for y in 0..<H {
                            let row = to.baseAddress! + y * width * 4
                            // (A bar wider than the picture, which no screen has room for, begins it again.)
                            var done = 0
                            while done < width {
                                let start = done == 0 ? offset : 0, some = min(width - done, picture.width - start)
                                memcpy(row + done * 4, strip.baseAddress! + (y * picture.width + start) * 4, some * 4)
                                done += some
                            }
                            for x in 0..<(reach * 2) {
                                let x = x < reach ? x : width - 1 - (x - reach), dx = Double(x) + 0.5 - halfW, dy = Double(y) + 0.5 - halfH
                                let qx = abs(dx) - (halfW - r), qy = abs(dy) - (halfH - r)
                                if qx > 0, qy > 0 {
                                    let l = max(0.001, (qx * qx + qy * qy).squareRoot()), depth = r - l
                                    if depth < band { edge(x + offset, y, depth, qx / l * (dx < 0 ? -1 : 1), qy / l * (dy < 0 ? -1 : 1), from.baseAddress!, row + x * 4) }
                                } else if qx > qy, r - qx < band {
                                    edge(x + offset, y, r - qx, dx < 0 ? -1 : 1, 0, from.baseAddress!, row + x * 4)
                                }
                            }
                        }
                    }
                }
            }
            return out.image
        }
    }

    // MARK: - Kept

    /// What has been painted, the last few of each. A bar asks for its slab in the middle of a key, so all
    /// but the slab's own ends is there already.
    private static let lock = NSLock()
    private static var strips: [(canvas: Canvas, picture: Picture, strip: Picture)] = []
    /// As much of it as is kept, in bytes: the pictures of a bar take 6 MB, those of a card up to 10.
    private static let most = 40 << 20
    private static var slabs: [(Canvas, Int, CGImage)] = []

    /// The slab for a canvas, `width` pixels wide.
    static func slab(_ canvas: Canvas, width: Int) -> CGImage? {
        lock.withLock {
            if let known = slabs.first(where: { $0.0 == canvas && $0.1 == width }) { return known.2 }
            let (picture, strip) = prepared(canvas)
            let glass = Glass(picture: picture, dark: canvas.dark, density: canvas.density, radius: canvas.radius)
            guard let image = glass.cut(strip, width: max(2, width), from: Int(30 * canvas.density)) else { return nil }
            slabs.append((canvas, width, image))
            if slabs.count > 24 { slabs.removeFirst(8) }
            return image
        }
    }

    private static func prepared(_ canvas: Canvas) -> (Picture, Picture) {
        if let i = strips.firstIndex(where: { $0.canvas == canvas }) {
            let known = strips.remove(at: i)
            strips.append(known)
            return (known.picture, known.strip)
        }
        let picture = paint(canvas), strip = Glass(picture: picture, dark: canvas.dark, density: canvas.density, radius: canvas.radius).strip()
        strips.append((canvas, picture, strip))
        while strips.count > 2, strips.reduce(0, { $0 + $1.picture.pixels.count * 2 }) > most { strips.removeFirst() }
        return (picture, strip)
    }

    // MARK: - The sun

    /// The disc in its haze, 100 by 60 points of the design with the disc in the middle: one flat dab of colour
    /// whose edge is lost in the air, and a wisp of haze drawn across its foot. With `horizon`, its light ends
    /// so far below the middle. (With a glint and an outline it was a glass button.)
    static func sun(_ hour: LumaHour, horizon: Double?, density: Double) -> CGImage? {
        kept("sun \(hour) \(horizon ?? 0) \(density)") {
            draw(100, 60, density) { c in
                let light = HarbourLight.of(hour), o = light.disc, pale = o.lightness > 0.9, mid = CGPoint(x: 50, y: 30)
                let halo = Pigment(min(0.97, o.lightness + 0.15), o.chroma * 0.62, o.hue + 16)
                c.saveGState()
                if let horizon { c.clip(to: CGRect(x: 0, y: 0, width: 100, height: 30 + horizon)) }
                // Its light spreads further along the haze than up through it.
                c.translateBy(x: mid.x, y: mid.y)
                c.scaleBy(x: 1.65, y: 1)
                // (The moon's is fainter, or on a pale sky it would be lost in it.)
                let k = pale ? 0.62 : 1
                radial(c, [(halo.cg(0.46 * k), 0), (halo.cg(0.40 * k), 0.28), (halo.cg(0.17 * k), 0.55), (halo.cg(0.05 * k), 0.8), (halo.cg(0), 1)], .zero, 0, .zero, 29)
                c.restoreGState()
                // The dab, a little paler towards its foot, where there is more air in front of it.
                let foot = pale ? o.shifted(-0.035, strength: 1.5) : o.mixed(halo, 0.42)
                for (r, a) in [(9.9, 0.16), (9.5, 0.35), (9.1, 0.65), (8.7, 1.0)] {
                    c.saveGState()
                    c.addEllipse(in: CGRect(x: mid.x - r, y: mid.y - r, width: r * 2, height: r * 2))
                    c.clip()
                    linear(c, [(o.cg(a), 0), (o.cg(a), 0.42), (foot.cg(a), 1)], CGPoint(x: 0, y: mid.y - 9.9), CGPoint(x: 0, y: mid.y + 9.9))
                    c.restoreGState()
                }
                // The brush's own marks in it.
                c.saveGState()
                c.addEllipse(in: CGRect(x: mid.x - 9.3, y: mid.y - 9.3, width: 18.6, height: 18.6))
                c.clip()
                var dice = Dice(77)
                for _ in 0..<26 {
                    let y = mid.y - 9 + dice.roll() * 18, x = mid.x - 11 + dice.roll() * 10, l = 6 + dice.roll() * 12
                    dab(c, dice.roll() < 0.5 ? o.shifted(0.05, turn: 8) : o.shifted(-0.03, turn: -4), 0.05 + dice.roll() * 0.10, CGRect(x: x, y: y, width: l, height: 0.7 + dice.roll() * 0.9))
                }
                c.restoreGState()
                // The wisp.
                let haze = light.light.low.mixed(halo, 0.35)
                dab(c, haze, 0.34, CGRect(x: mid.x - 15, y: mid.y + 4.6, width: 25, height: 1.5))
                dab(c, haze, 0.26, CGRect(x: mid.x - 7, y: mid.y + 6.9, width: 22, height: 1.2))
            }
        }
    }

    /// Its road on the water, 36 by 18 from the horizon down: short dabs, no two alike, that lose themselves.
    static func road(_ hour: LumaHour, density: Double) -> CGImage? {
        kept("road \(hour) \(density)") {
            draw(36, 18, density) { c in
                let o = HarbourLight.of(hour).disc.shifted(0.04, strength: 0.92, turn: 4)
                for (dx, y, l, t, a) in [(-9.5, -0.6, 19.0, 2.2, 0.52), (-5.0, 1.8, 11.5, 2.0, 0.62), (-9.0, 4.0, 11.0, 1.8, 0.40), (-0.5, 5.2, 9.0, 1.7, 0.42),
                                         (-6.0, 7.4, 10.5, 2.0, 0.34), (-2.0, 10.0, 8.0, 1.8, 0.24), (-5.0, 12.6, 8.0, 2.0, 0.14)] {
                    dab(c, o, a, CGRect(x: 18 + dx, y: y, width: l, height: t))
                }
            }
        }
    }

    /// One touch of the brush: pointed at both ends, and thinner there.
    private static func dab(_ c: CGContext, _ colour: Pigment, _ alpha: Double, _ box: CGRect) {
        c.saveGState()
        c.translateBy(x: box.midX, y: box.midY)
        c.scaleBy(x: box.width / 2, y: box.height / 2)
        radial(c, [(colour.cg(alpha), 0), (colour.cg(alpha * 0.92), 0.5), (colour.cg(0), 1)], .zero, 0, .zero, 1)
        c.restoreGState()
    }

    private static var marks: [String: CGImage] = [:]
    private static func kept(_ name: String, _ make: () -> CGImage?) -> CGImage? {
        lock.withLock {
            if let known = marks[name] { return known }
            let image = make()
            if marks.count > 24 { marks.removeAll() }
            marks[name] = image
            return image
        }
    }

    /// Draws in points of the design, from the top left.
    private static func draw(_ width: Double, _ height: Double, _ density: Double, _ work: (CGContext) -> Void) -> CGImage? {
        let w = Int((width * density).rounded()), h = Int((height * density).rounded())
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        c.translateBy(x: 0, y: CGFloat(h))
        c.scaleBy(x: CGFloat(w) / width, y: -CGFloat(h) / height)
        work(c)
        return c.makeImage()
    }

    private static func gradient(_ stops: [(CGColor, Double)]) -> CGGradient? {
        CGGradient(colorsSpace: space, colors: stops.map(\.0) as CFArray, locations: stops.map { CGFloat($0.1) })
    }

    private static func radial(_ c: CGContext, _ stops: [(CGColor, Double)], _ a: CGPoint, _ ra: Double, _ b: CGPoint, _ rb: Double) {
        guard let g = gradient(stops) else { return }
        c.drawRadialGradient(g, startCenter: a, startRadius: ra, endCenter: b, endRadius: rb, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    private static func linear(_ c: CGContext, _ stops: [(CGColor, Double)], _ a: CGPoint, _ b: CGPoint) {
        guard let g = gradient(stops) else { return }
        c.drawLinearGradient(g, start: a, end: b, options: [])
    }
}

extension Harbour.Picture {
    var image: CGImage? {
        guard let data = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: data, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
}
