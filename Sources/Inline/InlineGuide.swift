import SwiftUI

/// How 描红 goes: a word to try the keys on, and what each does. A click on a row does it on the word above.
/// They are InlineChoices' own rules, so nothing here can say otherwise than what happens.
struct InlineGuide: View {
    let ink: LumaInk
    @State private var sheet = InlineSheet()
    @Environment(\.colorScheme) private var scheme

    private struct Row: Identifiable {
        var keys: [String], text: String
        /// The key it shows on the word above, if there's something to be seen.
        var shows: Int32?
        var id: String { text }
    }

    private var side: PageLayers.Side { scheme == .dark ? .dark : .light }

    var body: some View {
        Section {
            InlinePage(sheet: sheet, side: side, ink: ink, plays: true)
                .frame(height: 76)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .listRowInsets(EdgeInsets())
            Text(sheet.said ?? L10n.t("guide.try", fallback: "点一下这一行，用键盘试试：← → ↑ ↓、数字、空格"))
                .foregroundStyle(sheet.said == nil ? .secondary : .primary)
            .onAppear {
                // (For screenshots: `--press 1,3` presses the keys of those rows.)
                for key in LumaSettings.argument("--press")?.split(separator: ",") ?? [] { Int32(key).map { sheet.press($0, ink: ink) } }
            }
        } footer: {
            Text(L10n.f("guide.rule", fallback: "%1$@就是空格会写下的字。上下键只是看，左右键才换。", ink.word))
        }

        Section(L10n.t("guide.write", fallback: "写下")) {
            rows([Row(keys: [L10n.t("tips.key.space", fallback: "空格")], text: L10n.f("guide.space", fallback: "写下%@", ink.word), shows: Key.space),
                  Row(keys: ["2", "3", "…"], text: L10n.f("guide.numbers", fallback: "写下旁边那个。编号就是眼前看到的，1 是最初的%@", ink.word), shows: 0x33),
                  Row(keys: ["⇥"], text: L10n.f("guide.model", fallback: "写下%@的那个：AI 的读法。它总排在最后，编号接着数", ink.models), shows: Key.tab),
                  Row(keys: ["↩"], text: L10n.t("guide.return", fallback: "写下字母本身"), shows: Key.enter)])
        }
        Section(L10n.t("guide.choose", fallback: "挑")) {
            rows([Row(keys: ["→", "←"], text: L10n.f("guide.step", fallback: "%@换成下一个、上一个，旁边不动", ink.word), shows: Key.right),
                  Row(keys: ["↓", "↑"], text: L10n.f("guide.look", fallback: "旁边换下一排、上一排，%@不动。= 和 - 也行", ink.word), shows: Key.down),
                  Row(keys: ["↑"], text: L10n.f("guide.back", fallback: "已经是第一排时，%@变回最初那个", ink.word)),
                  Row(keys: ["←"], text: L10n.f("guide.letters", fallback: "%@是最初那个时，进到拼音里改字母", ink.word)),
                  Row(keys: ["esc"], text: L10n.t("guide.escape", fallback: "不写了"))])
        }
        Section(L10n.t("tips.section.inline", fallback: "行里的字")) {
            mark(HStack(spacing: 0) { sample("月", 1); sample("光", InlineReader.growing) }, L10n.t("tips.inline.pale", fallback: "淡一点的，是正在打的那个字，还可能变"))
            mark(HStack(spacing: 0) { sample("现", 1); sample("za", 1) }, L10n.t("tips.inline.held", fallback: "音节没打完时先留着字母，前面的字不动"))
            mark(note("2", "试验", nil), L10n.t("tips.inline.rest", fallback: "手停一下，别的读法才出现，先列最可能的几个"))
            mark(note("3", "实践", nil, number: ink.hue.other), L10n.f("guide.agrees", fallback: "只有编号是%@的：词库里的字，AI 也这么认为", ink.models))
            mark(Text(verbatim: "月光").font(.system(size: 15)).overlay(alignment: .bottom) { Rectangle().fill(tint(1)).frame(height: 1.5).offset(y: 2) },
                 L10n.t("tips.inline.line", fallback: "染不了色的底上，改在字下画一道细线"))
        }
    }

    private func rows(_ rows: [Row]) -> some View {
        ForEach(rows) { row in
            Button { if let key = row.shows { sheet.press(key, ink: ink) } } label: {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    HStack(spacing: 4) { ForEach(row.keys, id: \.self) { KeyCap(label: $0) } }
                        .frame(width: 92, alignment: .leading)
                    Text(row.text)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(row.shows == nil ? "" : L10n.t("guide.show", fallback: "点一下，在上面演示"))
        }
    }

    private func tint(_ sure: Double) -> Color { Color(cgColor: ink.hue.color(side, sure: sure)) }
    private func sample(_ text: String, _ sure: Double) -> some View { Text(verbatim: text).font(.system(size: 15)).foregroundStyle(tint(sure)) }

    private func note(_ label: String, _ text: String, _ hue: PageLayers.Hue?, number: PageLayers.Hue? = nil) -> some View {
        func color(_ hue: PageLayers.Hue?) -> Color { hue.map { Color(cgColor: $0.color(side, sure: 1)) } ?? .secondary }
        return HStack(alignment: .top, spacing: 2) {
            Text(verbatim: label).font(.system(size: 9, weight: .medium)).foregroundStyle(color(number ?? hue))
            Text(verbatim: text).font(.system(size: 15)).foregroundStyle(color(hue))
        }
    }

    private func mark(_ symbol: some View, _ text: String) -> some View {
        HStack(alignment: .center, spacing: 12) {
            symbol.frame(width: 92, alignment: .leading)
            Text(text)
        }
    }
}
