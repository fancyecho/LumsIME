import SwiftUI

/// The candidate bar's keys, and what the marks on it mean.
struct BarGuide: View {
    var body: some View {
        Section(L10n.t("tips.section.keys", fallback: "按键")) {
            TipRow(keys: [L10n.t("tips.key.space", fallback: "空格"), "1–9"], text: L10n.t("tips.commit", fallback: "上屏选中的候选 / 对应编号的候选"))
            TipRow(keys: ["←", "→"], text: L10n.t("tips.move", fallback: "移动选中项（竖排时用 ↑ ↓）"))
            TipRow(keys: ["-", "="], text: L10n.t("tips.page", fallback: "翻页，也可以用 Page Up / Page Down 或点翻页箭头"))
            TipRow(keys: ["⇥", "8 9 0"], text: L10n.t("tips.ai", fallback: "选 AI 候选：候选栏最右端、竖线后面的那几个"))
            TipRow(keys: ["↩"], text: L10n.t("tips.return", fallback: "把打出的字母原样上屏"))
            TipRow(keys: ["esc"], text: L10n.t("tips.escape", fallback: "取消输入"))
        }
        Section(L10n.t("tips.section.marks", fallback: "候选上的标记")) {
            mark(Text(verbatim: "词").font(.system(size: 16.5)), L10n.t("tips.mark.lead", fallback: "透镜下的词会放大一点：按空格上屏的就是它"))
            mark(HStack(alignment: .firstTextBaseline, spacing: 3) { Text(verbatim: "8").font(.system(size: 9, weight: .medium)); Text(verbatim: "实践").font(.system(size: 15)) }
                    .foregroundStyle(LumenStyle.accent),
                 L10n.t("tips.mark.ai", fallback: "AI 推测的读法"))
            mark(Circle().fill(LumenStyle.accent).frame(width: 5, height: 5),
                 L10n.t("tips.mark.typo", fallback: "纠正了手误的候选；显示拼音时，改过的音节也是这个颜色"))
        }
    }

    private func mark(_ symbol: some View, _ text: String) -> some View {
        HStack(alignment: .center, spacing: 12) {
            symbol.frame(width: 92, alignment: .leading)
            Text(text)
        }
    }
}
