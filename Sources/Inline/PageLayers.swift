import AppKit
import QuartzCore

/// Layers that work on the page behind Luma's window: they tint its ink, clear a strip of it, or
/// let something show only where it is light or dark. The window server does it all; Luma never
/// gets to see the page, so there is nothing to ask permission for and nothing to leak.
///
/// The system uses these layers for its own materials but doesn't offer them, so they are taken
/// only on the macOS they have been seen to work on. Elsewhere 描红 isn't offered and the candidate
/// bar is used.
@MainActor
enum PageLayers {
    static let works: Bool = {
        guard ProcessInfo.processInfo.operatingSystemVersion.majorVersion == 27,
              NSClassFromString("CABackdropLayer") is CALayer.Type,
              let filters = NSClassFromString("CAFilter") as? NSObject.Type,
              let types = filters.perform(NSSelectorFromString("filterTypes"))?.takeUnretainedValue() as? [String] else { return false }
        return ["gaussianBlur", "colorMatrix", "alphaThreshold"].allSatisfy(types.contains)
            && ["lightenBlendMode", "darkenBlendMode"].allSatisfy { filters.perform(NSSelectorFromString("filterWithType:"), with: $0) != nil }
    }()

    private static func filter(_ type: String, _ values: [String: Any] = [:]) -> NSObject {
        let made = (NSClassFromString("CAFilter") as? NSObject.Type)?
            .perform(NSSelectorFromString("filterWithType:"), with: type)?.takeUnretainedValue() as? NSObject
        for (key, value) in values { made?.setValue(value, forKey: key) }
        return made ?? NSObject()
    }

    static func blur(_ radius: Double) -> NSObject {
        filter("gaussianBlur", ["inputRadius": radius, "inputNormalizeEdges": true])
    }

    /// Carries a reading of the page in the layer's opacity: `r`, `g` and `b` of its colour, plus `base`.
    static func reading(_ r: Float, _ g: Float, _ b: Float, base: Float = 0) -> NSObject {
        var m = [Float](repeating: 0, count: 20)
        (m[15], m[16], m[17], m[19]) = (r, g, b, base)
        let value = m.withUnsafeBytes { NSValue(bytes: $0.baseAddress!, objCType: "{CAColorMatrix=ffffffffffffffffffff}") }
        return filter("colorMatrix", ["inputColorMatrix": value])
    }

    /// One flat colour where the reading is at least `least`, nothing elsewhere.
    static func gate(_ least: Double, _ color: CGColor = .white) -> NSObject {
        filter("alphaThreshold", ["inputAmount": least, "inputColor": color])
    }

    /// The page behind `frame`, through `filters`, laid back over itself by `blend`.
    static func backdrop(_ frame: CGRect, _ filters: [NSObject], blend: String? = nil, margin: CGFloat = 40) -> CALayer {
        let layer = (NSClassFromString("CABackdropLayer") as? CALayer.Type)?.init() ?? CALayer()
        layer.frame = CGRect(origin: .zero, size: frame.size)
        for (key, value) in ["windowServerAware": true, "scale": 1, "marginWidth": margin] as [String: Any] { layer.setValue(value, forKey: key) }
        layer.filters = filters
        let group = CALayer()
        group.frame = frame
        group.masksToBounds = true  // it draws its margin too
        group.addSublayer(layer)
        if let blend { group.compositingFilter = filter(blend) }
        return group
    }

    /// Which way round the page is, told from the light around a word: a deep blur, which hardly
    /// notices the word itself.
    enum Side: CaseIterable { case light, dark }

    /// Shows only where the page is light (or dark): for ink that must stand on it.
    static func side(_ side: Side, _ frame: CGRect) -> CALayer {
        let measure = side == .light ? reading(0.2126, 0.7152, 0.0722) : reading(-0.2126, -0.7152, -0.0722, base: 1)
        return backdrop(frame, [blur(24), measure, gate(side == .light ? 0.58 : 0.42)])
    }

    // MARK: - Tint

    /// 朱 or 蓝, the two inks the proofs of woodblock books were pulled in, before the black.
    /// On a light page the ink is lightened up to `light`, on a dark one darkened down to `dark`.
    struct Hue: Equatable {
        let light: SIMD3<Double>, dark: SIMD3<Double>
        static let red = Hue(light: [226, 61, 32], dark: [255, 122, 96])
        static let blue = Hue(light: [38, 92, 178], dark: [128, 178, 255])
        /// The one that isn't in use, for notes that aren't Luma's own.
        var other: Hue { self == .red ? .blue : .red }

        /// `sure` below 1 is paler: toward white paper, or toward a dark page.
        func color(_ side: Side, sure: Double) -> CGColor {
            let ink = side == .light ? light : dark, paper = side == .light ? SIMD3<Double>(repeating: 255) : [34, 34, 36]
            let c = (paper + (ink - paper) * sure) / 255
            return CGColor(srgbRed: c.x, green: c.y, blue: c.z, alpha: 1)
        }
    }

    private static let lightPaper = 0.74, darkPaper = 0.40

    /// Colours the writing inside `frame` and leaves its paper alone.
    ///
    /// Lightening ink up to red can't change paper whose red is higher still, and darkening it down
    /// to coral can't change paper darker than that: so each is let through only where the page is
    /// such a paper. On anything else (a mid grey, a green bubble) either would leave a patch of
    /// colour, so neither is used: a thin line under the word says instead that it isn't written yet.
    ///
    /// `line`: whether to draw that line (not where nothing is written yet).
    static func tint(_ frame: CGRect, hue: Hue, sure: Double, line: Bool = true) -> [CALayer] {
        let inside = CGRect(origin: .zero, size: frame.size), reach = max(18, frame.height * 1.2), round = blur(reach), warm = hue.light.x > 128
        // On white, a page's own black letters pull the reading down to about 0.8 (large, heavy ones
        // more, so it's taken from further round them).
        let (lr, lg): (Float, Float) = warm ? (1, 0) : (0.5, 0.5), paperIsLight = lightPaper
        let inkOver = darkPaper, redOver = warm ? 0.62 : 0.46  // past these, coral (or pale blue) would darken the paper itself
        let light = backdrop(frame, [round, reading(lr, lg, 0), gate(paperIsLight, hue.color(.light, sure: sure))], blend: "lightenBlendMode", margin: reach * 2)
        let dark = backdrop(frame, [round, reading(0, -0.5, -0.5, base: 1), gate(1 - inkOver, hue.color(.dark, sure: sure))], blend: "darkenBlendMode", margin: reach * 2)
        dark.mask = backdrop(inside, [round, reading(-1, 0, 0, base: 1), gate(1 - redOver)], margin: reach * 2)
        guard line else { return [light, dark] }
        let lines = [(reading(0, 0.5, 0.5), inkOver), (reading(1, 0, 0), redOver)].map { over, least in
            let line = CALayer(), height = max(1.5, (frame.height / 14).rounded())
            line.frame = CGRect(x: frame.minX, y: frame.minY, width: frame.width, height: height)
            line.backgroundColor = hue.color(.dark, sure: 1)
            let notLight = backdrop(CGRect(origin: .zero, size: line.frame.size), [round, reading(-lr, -lg, 0, base: 1), gate(1 - paperIsLight)], margin: reach * 2)
            notLight.mask = backdrop(notLight.bounds, [round, over, gate(least)], margin: reach * 2)
            line.mask = notLight
            return line
        }
        return [light, dark] + lines
    }

    /// The word's last point, where the caret may already lie over the character: only what is as good as
    /// black (or, on a dark page, white) takes the colour there, so a stroke that runs to the very end of
    /// its place keeps no black tip and the caret keeps its own colour, whichever it is.
    static func tip(_ frame: CGRect, hue: Hue, sure: Double) -> [CALayer] {
        let inside = CGRect(origin: .zero, size: frame.size), reach = max(18, frame.height * 1.2), warm = hue.light.x > 128, third: Float = 1 / 3
        // (0.57: the darkest accent colour a caret can have, green, comes to 0.556.)
        let light = backdrop(frame, [reading(-third, -third, -third, base: 1), gate(0.57, hue.color(.light, sure: sure))])
        light.mask = backdrop(inside, [blur(reach), warm ? reading(1, 0, 0) : reading(0.5, 0.5, 0), gate(lightPaper)], margin: reach * 2)
        let dark = backdrop(frame, [reading(third, third, third), gate(0.72, hue.color(.dark, sure: sure))])
        dark.mask = backdrop(inside, [blur(reach), reading(-third, -third, -third, base: 1), gate(1 - darkPaper)], margin: reach * 2)
        return [light, dark]
    }

    /// Shows only what lies right of `front` in one of `tint`'s layers, fading in over `soft`: the ink
    /// has passed the rest.
    static func wipe(_ layer: CALayer, to front: CGFloat, soft: CGFloat) {
        let width = max(layer.bounds.width, 1)
        let mask: CAGradientLayer
        if let made = layer.value(forKey: "luma.wipe") as? CAGradientLayer {
            mask = made
        } else {
            mask = CAGradientLayer()
            mask.frame = layer.bounds
            (mask.startPoint, mask.endPoint) = (CGPoint(x: 0, y: 0.5), CGPoint(x: 1, y: 0.5))
            mask.colors = [CGColor.clear, CGColor.black]
            // Inside whatever already says where the layer may show.
            var last = layer
            while let inner = last.mask { last = inner }
            last.mask = mask
            layer.setValue(mask, forKey: "luma.wipe")
        }
        mask.locations = [NSNumber(value: front / width), NSNumber(value: (front + soft) / width)]
    }

    // MARK: - Paper

    /// Clears a strip of the page, whatever its colour, for notes to stand on: blur what's there,
    /// keep the lighter of the two (the darker on a dark page), and again, wider each time. The
    /// letters wash out and the paper stays exactly as it was. `fade` softens its near end; the far one is always soft.
    /// `soft` fades its top and bottom too, so it cuts nothing it lies over in a straight line.
    static func paper(_ frame: CGRect, fade: CGFloat, soft: CGFloat = 0, radii: [Double] = [3, 4, 6, 8, 10, 12]) -> [CALayer] {
        Side.allCases.flatMap { way in
            radii.map { radius in
                let pass = backdrop(frame, [blur(radius)], blend: way == .light ? "lightenBlendMode" : "darkenBlendMode")
                let shown = side(way, CGRect(origin: .zero, size: frame.size))
                let within = ends(CGRect(origin: .zero, size: frame.size), fade, far: min(24, max(fade, soft > 0 ? 0 : 8)))
                if soft > 0 {
                    let rows = CAGradientLayer(), k = min(0.5, soft / max(frame.height, 1))
                    rows.frame = CGRect(origin: .zero, size: frame.size)
                    rows.colors = [CGColor.clear, CGColor.black, CGColor.black, CGColor.clear]
                    rows.locations = [0, NSNumber(value: k), NSNumber(value: 1 - k), 1]
                    within.mask = rows
                }
                shown.mask = within
                pass.mask = shown
                return pass
            }
        }
    }

    /// Takes a thin line off the page along `frame`: the one Chromium draws under text being composed,
    /// whatever it's asked for, at the very bottom of the characters' own place and clear of them.
    /// (A narrow blur many times over: a wide one brings down the tail of a g or a j just above.)
    static func unlined(_ frame: CGRect) -> [CALayer] { paper(frame, fade: 0.25, soft: 0.1, radii: Array(repeating: 0.8, count: 8)) }

    static func ends(_ frame: CGRect, _ fade: CGFloat, far beyond: CGFloat = 24) -> CAGradientLayer {
        let g = CAGradientLayer()
        g.frame = frame
        (g.startPoint, g.endPoint) = (CGPoint(x: 0, y: 0.5), CGPoint(x: 1, y: 0.5))
        let k = min(0.5, fade / max(frame.width, 1)), far = min(0.5, beyond / max(frame.width, 1))
        g.colors = [CGColor.clear, CGColor.black, CGColor.black, CGColor.clear]
        g.locations = [0, NSNumber(value: k), NSNumber(value: 1 - far), 1]
        return g
    }
}
