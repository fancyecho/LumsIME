import AppKit
import SwiftUI

/// `--bar-sheet <folder>`: the bar over real pages, light and dark, photographed off the screen, so its look
/// can be checked without anybody's desktop being disturbed. Each picture holds one glass in one light:
/// `--only <name>` for some of them. The page is in the bar's own window, as in Settings:
/// off the screen the system has nothing to show for what is behind one.
@MainActor
final class BarSheet {
    private struct Shot {
        let name: String
        var glass = LumaGlass.sunrise
        var hour = LumaHour.day
        var dark = false
        /// The Mac's appearance, when it isn't the page's.
        var system: Bool?
        var vertical = false
        var size = LumaTextSize.regular
        var chosen = 1
        var words = ["新一", "心意", "新意", "心仪", "信义", "新衣", "新颖"]
        /// Under Increase Contrast.
        var firm = false
        /// Whatever else is particular about it.
        var set: (PanelModel) -> Void = { _ in }
    }

    private static let shots: [Shot] = {
        var list: [Shot] = []
        for hour in [LumaHour.dawn, .day, .dusk, .night] {
            for dark in [false, true] {
                let name = "\(hour)-\(dark ? "dark" : "light")"
                list.append(Shot(name: name, hour: hour, dark: dark, chosen: hour == .day ? 2 : 0))
                list.append(Shot(name: "card-" + name, hour: hour, dark: dark, vertical: true, chosen: hour == .dusk ? 5 : 1))
                // In the small size, where strokes run together first.
                list.append(Shot(name: "small-" + name, hour: hour, dark: dark, size: .small, chosen: hour == .day ? 2 : 0,
                                 words: ["感觉", "肝厥", "柑橘", "甘菊", "甘居", "赣剧", "感"]))
            }
        }
        // A dark page on a light Mac, and the other way about: the picture goes by the page.
        list.append(Shot(name: "page-dark-mac-light", hour: .dusk, dark: true, system: false))
        list.append(Shot(name: "page-light-mac-dark", hour: .dusk, dark: false, system: true))
        for size in LumaTextSize.allCases { list.append(Shot(name: "size-\(size)", hour: .dawn, size: size)) }
        list.append(Shot(name: "long", chosen: 0, words: ["今天天气真好我们出去玩吧", "今天天气", "今天", "进", "今", "金", "紧"]))
        list.append(Shot(name: "short", hour: .dawn, chosen: 0, words: ["好"]))
        // All that can turn up on a bar, on a light page and a dark one.
        for dark in [false, true] {
            let page = dark ? "dark" : "light", hour = dark ? LumaHour.night : .dawn
            list.append(Shot(name: "pinyin-" + page, hour: hour, dark: dark) { $0.showPinyin = true })
            list.append(Shot(name: "ai-" + page, hour: .dusk, dark: dark, chosen: dark ? 4 : 0, words: ["新一", "心意", "新意", "心仪", "新颖别致"]) {
                $0.candidates[4] = RimeCandidateItem(text: "新颖别致", comment: "", label: "8", ai: true)
                $0.candidates[1].seconded = true
                $0.laneStart = 4
            })
            list.append(Shot(name: "marks-" + page, hour: hour, dark: dark, chosen: 0, words: ["没有时间", "没有", "笑死", "😂", "新意"]) {
                $0.candidates[0].corrected = "mei you shi jian"
                $0.candidates[1] = RimeCandidateItem(text: "没有", comment: "méi yǒu", label: "2")
                $0.hovered = 4
            })
            list.append(Shot(name: "thinking-" + page, hour: .dusk, dark: dark) { $0.aiPending = true })
            list.append(Shot(name: "firm-" + page, hour: hour, dark: dark, firm: true))
            list.append(Shot(name: "toast-" + page, hour: hour, dark: dark) { $0.mode = .toast })
            list.append(Shot(name: "status-" + page, hour: hour, dark: dark) { ($0.mode, $0.statusText) = (.status, "正在部署词库…") })
            list.append(Shot(name: "frosted-" + page, glass: .frosted, dark: dark))
        }
        return list
    }()

    private let folder: String
    private let list: [Shot]
    private var windows: [NSWindow] = []

    init(folder: String, only: String?) {
        self.folder = folder
        let names = only?.split(separator: ",").map(String.init)
        list = Self.shots.filter { shot in names?.contains { shot.name.hasPrefix($0) } ?? true }
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
    }

    func run() {
        // Side by side, so they can all settle together.
        for (i, shot) in list.enumerated() { put(shot, at: NSPoint(x: -9000 - 900 * (i % 6), y: 200 + 420 * (i / 6))) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { [self] in
            for (shot, window) in zip(list, windows) { photograph(shot.name, window) }
            print("\(list.count) pictures in \(folder)")
            exit(0)
        }
    }

    private func put(_ shot: Shot, at corner: NSPoint) {
        let size = shot.vertical ? NSSize(width: 420, height: 400) : NSSize(width: 860, height: 190), rect = NSRect(origin: corner, size: size)
        let window = window(rect, dark: shot.system ?? shot.dark)
        let model = PanelModel()
        (model.visible, model.live, model.reduceMotion) = (true, true, true)
        (model.glass, model.glow, model.hour, model.catChoice) = (shot.glass, .off, shot.hour, .off)
        (model.vertical, model.textSize, model.showPinyin) = (shot.vertical, shot.size, false)
        model.candidates = shot.words.enumerated().map { RimeCandidateItem(text: $1, comment: "", label: "\($0 + 1)") }
        (model.highlighted, model.hasNext) = (min(shot.chosen, shot.words.count - 1), shot.words.count > 1)
        model.header = PinyinHeader.make(preedit: "xin yi", candidate: shot.words[model.highlighted])
        shot.set(model)
        window.contentView = NSHostingView(rootView: ZStack(alignment: .topLeading) {
            SheetPage(dark: shot.dark)
            if shot.firm {
                CandidateBar(model: model).environment(\.panelAccessibility, PanelAccessibility(increaseContrast: true)).padding(CandidatePanel.margin)
            } else {
                PanelRoot(model: model)
            }
        }.environment(\.glassInWindow, true))
        window.orderFrontRegardless()
        windows.append(window)
    }

    private func window(_ rect: NSRect, dark: Bool) -> NSWindow {
        let w = NSWindow(contentRect: rect, styleMask: .borderless, backing: .buffered, defer: false)
        w.isOpaque = false
        w.backgroundColor = .clear
        w.hasShadow = false
        w.isReleasedWhenClosed = false
        w.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        w.setFrameOrigin(rect.origin)
        return w
    }

    private func photograph(_ name: String, _ window: NSWindow) {
        guard let image = CGWindowListCreateImage(.null, .optionIncludingWindow, CGWindowID(window.windowNumber), [.boundsIgnoreFraming, .bestResolution]) else {
            return print("no picture of \(name)")
        }
        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(folder)/\(name).png"))
    }
}

/// A page of writing for the bar to lie on.
private struct SheetPage: View {
    let dark: Bool

    var body: some View {
        Text(PanelPreview.passage + PanelPreview.passage)
            .font(.system(size: 15))
            .lineSpacing(9)
            .foregroundStyle(dark ? Color(white: 0.86) : Color(white: 0.12))
            .padding(.horizontal, 24)
            .padding(.top, 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(dark ? Color(.sRGB, red: 0.106, green: 0.110, blue: 0.122) : .white)
            .clipped()
    }
}

/// `--harbour-times`: how long 日出's pictures take, first and then with each key.
@MainActor
func timeHarbour() {
    func time(_ name: String, _ work: () -> Void) {
        let start = CACurrentMediaTime()
        work()
        print(String(format: "%@: %.1f ms", name, (CACurrentMediaTime() - start) * 1000))
    }
    let s = LumenStyle(dark: false, glass: .sunrise, hour: .dusk)
    let row = [false, true].map { s.canvas(.row, dark: $0, height: 55, radius: s.radius) }, card = [false, true].map { s.canvas(.card, dark: $0, height: 254, radius: s.radius) }
    time("a bar's first pictures, both") { for c in row { _ = Harbour.slab(c, width: 1000) } }
    time("a hundred keys after that, each another width") { for i in 1...100 { for c in row { _ = Harbour.slab(c, width: 1000 + i * 3) } } }
    time("a card's first pictures, both") { for c in card { _ = Harbour.slab(c, width: 340) } }
    time("a hundred more widths of it") { for i in 1...100 { for c in card { _ = Harbour.slab(c, width: 340 + i) } } }
}
