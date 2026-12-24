import SwiftUI

/// 描红 in Settings: a line of a light page and of a dark one, as it looks while the hand rests.
/// It writes the word once when shown, and again when clicked.
struct InlinePreview: View {
    let ink: LumaInk
    @State private var written: CGFloat = 0
    @State private var play: Task<Void, Never>?

    var body: some View {
        HStack(spacing: 0) {
            page(.light)
            page(.dark)
        }
        .frame(height: 92)
        .contentShape(Rectangle())
        .onTapGesture { write() }
        .onAppear { write() }
        .onChange(of: ink) { write() }
        .onDisappear { play?.cancel() }
        .accessibilityElement()
        .accessibilityLabel(L10n.t("prefs.style.inline.desc", fallback: "没有框。字先用朱墨写在这一行里，空格一按就变黑；停下来，别的读法才出现在旁边。"))
    }

    private func write() {
        play?.cancel()
        written = 0
        play = Task {
            try? await Task.sleep(for: .seconds(1.4))
            guard !Task.isCancelled else { return }
            withAnimation(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : .linear(duration: 0.16)) { written = 1 }
            try? await Task.sleep(for: .seconds(1.6))
            guard !Task.isCancelled else { return }
            written = 0
        }
    }

    private func page(_ scheme: ColorScheme) -> some View {
        let dark = scheme == .dark, side: PageLayers.Side = dark ? .dark : .light
        let text = dark ? Color(white: 0.88) : Color(white: 0.1), size: CGFloat = 17
        return HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(verbatim: "昨晚的").foregroundStyle(text)
            Text(verbatim: "月光").foregroundStyle(text)
                .overlay {
                    Text(verbatim: "月光").foregroundStyle(Color(cgColor: ink.hue.color(side, sure: 1))).background(dark ? Color(white: 0.115) : .white)
                        .mask(alignment: .trailing) { GeometryReader { g in Rectangle().frame(width: g.size.width * (1 - written)).frame(maxWidth: .infinity, alignment: .trailing) } }
                }
            HStack(alignment: .firstTextBaseline, spacing: 16) {
                ForEach([("2", "越广"), ("3", "月")], id: \.0) { label, word in
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(verbatim: label).font(.system(size: 10, weight: .medium)).baselineOffset(6)
                        Text(verbatim: word)
                    }
                }
            }
            .foregroundStyle(text.opacity(0.62))
            .opacity(written == 0 ? 1 : 0)
            .padding(.leading, 20)
        }
        .font(.system(size: size))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(dark ? Color(white: 0.115) : .white)
    }
}
