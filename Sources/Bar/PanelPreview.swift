import SwiftUI

/// The panel itself, live, on a light page and a dark one: what the choices below it do. It's the
/// real bar with a few set candidates, so clicking and hovering work as they do when typing.
struct PanelPreview: View {
    let store: PreferencesStore
    @State private var light = PanelModel.sample()
    @State private var dark = PanelModel.sample()
    @State private var thought: Task<Void, Never>?

    /// What the preview follows.
    private struct Look: Equatable {
        let glass: LumaGlass, hour: LumaHour, zone: String?, glow: LumaGlow, layout: LumaLayout, size: LumaTextSize, pinyin: Bool, cat: LumaCat
    }

    private var look: Look {
        Look(glass: store.glass, hour: store.hour, zone: store.timeZone, glow: store.glow, layout: store.layout, size: store.textSize, pinyin: store.showPinyin, cat: store.cat)
    }

    /// Something for the glass to lie on.
    static let passage = "窗外的光慢慢移到纸上，停在刚写下的那个字旁边。风翻过一页，她又添了一行，想了想，把最后两个字划掉。楼下有人推着自行车经过，铃声很轻。茶已经凉了，杯口还留着一圈淡淡的水汽。她抬头看了一会儿云，才发现整个下午都过去了，桌上的影子从左边走到了右边。明天要寄的信还没有写完，不过没关系，夜里会很安静，月亮也会升起来。"

    var body: some View {
        // Bars lie one over the other, cards stand side by side.
        let pages = store.layout == .vertical ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
        pages {
            page(light, .light)
            page(dark, .dark)
        }
        .fixedSize(horizontal: false, vertical: true)
        .onChange(of: look, initial: true) { old, new in
            for model in [light, dark] { show(new, on: model) }
            if light.cat == .thinking && old.cat != .thinking { think() }
        }
        .onDisappear { thought?.cancel() }
    }

    private func page(_ model: PanelModel, _ scheme: ColorScheme) -> some View {
        ZStack {
            Page()
            CandidateBar(model: model)
                .modifier(AccessibilityReader())
                .padding(.vertical, 20)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .environment(\.colorScheme, scheme)
        .environment(\.glassInWindow, true)
    }

    private func show(_ look: Look, on model: PanelModel) {
        (model.glass, model.hour, model.glow) = (look.glass, look.hour.light(), look.glow)
        (model.vertical, model.textSize, model.showPinyin) = (look.layout == .vertical, look.size, look.pinyin)
        model.catChoice = look.cat
        model.catRise = model.cat == .always ? 1 : 0
        let words = model.vertical ? ["月光", "越广", "月"] : ["月光", "越广", "月", "越"]
        model.candidates = words.enumerated().map { RimeCandidateItem(text: $1, comment: "", label: String($0 + 1)) }
        model.highlighted = min(model.highlighted, words.count - 1)
        model.header = PinyinHeader.make(preedit: "yue guang", candidate: words[model.highlighted])
    }

    /// Plays a moment of thinking, for the cat that only shows then.
    private func think() {
        thought?.cancel()
        let models = [light, dark]
        thought = Task {
            for model in models { model.aiPending = true }
            withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) { for model in models { model.catRise = 1 } }
            try? await Task.sleep(for: .seconds(2.4))
            withAnimation(.easeIn(duration: 0.16)) { for model in models { model.catRise = 0 } }
            for model in models { model.aiPending = false }
        }
    }

    private struct Page: View {
        @Environment(\.colorScheme) private var scheme

        var body: some View {
            let dark = scheme == .dark
            Rectangle()
                .fill(dark ? Color(hex: 0x1E1E20) : .white)
                .overlay(alignment: .topLeading) {
                    Text(PanelPreview.passage + PanelPreview.passage)
                        .font(.system(size: 12))
                        .lineSpacing(7)
                        .foregroundStyle(dark ? Color(white: 1, opacity: 0.2) : Color(white: 0, opacity: 0.18))
                        .padding(.horizontal, 18)
                        .padding(.top, 12)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .clipped()
                .accessibilityHidden(true)
        }
    }
}

extension PanelModel {
    /// A panel at rest with a few candidates, for the preview in Settings.
    static func sample() -> PanelModel {
        let model = PanelModel()
        model.visible = true
        model.live = true
        model.hasNext = true
        model.reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        model.onSelect = { [weak model] index in
            guard let model, index != model.highlighted else { return }
            model.moveDirection = index > model.highlighted ? 1 : -1
            model.moveToken &+= 1
            model.highlighted = index
            model.header = PinyinHeader.make(preedit: "yue guang", candidate: model.candidates[index].text)
        }
        return model
    }
}
