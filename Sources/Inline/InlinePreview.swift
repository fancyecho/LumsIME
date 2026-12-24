import SwiftUI

/// 描红 in Settings: a line of a light page and of a dark one, as it looks while the hand rests. It writes
/// the word once when shown, and again when clicked.
struct InlinePreview: View {
    let ink: LumaInk
    @State private var light = InlineSheet()
    @State private var dark = InlineSheet()
    @State private var play: Task<Void, Never>?

    var body: some View {
        VStack(spacing: 0) {
            InlinePage(sheet: light, side: .light, ink: ink)
            InlinePage(sheet: dark, side: .dark, ink: ink)
        }
        .frame(height: 112)
        .onAppear { write() }
        .onChange(of: ink) { write() }
        .onDisappear { play?.cancel() }
    }

    private func write() {
        play?.cancel()
        play = Task {
            try? await Task.sleep(for: .seconds(1.6))
            guard !Task.isCancelled else { return }
            for sheet in [light, dark] { sheet.press(Key.space, ink: ink) }
        }
    }
}
