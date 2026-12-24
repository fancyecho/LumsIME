import SwiftUI

/// A key, as it's drawn in the tips.
struct KeyCap: View {
    let label: String

    var body: some View {
        Text(label)
            .font(.system(size: 11, weight: .medium, design: .rounded))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .frame(minWidth: 20)
            .background(RoundedRectangle(cornerRadius: 4).fill(.quaternary))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.secondary.opacity(0.3), lineWidth: 0.5))
    }
}

/// What a key, or a few together, do.
struct TipRow: View {
    let keys: [String]
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            HStack(spacing: 4) { ForEach(keys, id: \.self) { KeyCap(label: $0) } }
                .frame(width: 92, alignment: .leading)
            Text(text)
        }
    }
}
