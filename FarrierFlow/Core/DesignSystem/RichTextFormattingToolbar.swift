import SwiftUI
import UIKit

@available(iOS 26, *)
struct RichTextFormattingToolbar: View {
    let editing: RichTextEditing
    let identifierPrefix: String
    let doneIdentifier: String
    let dismiss: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(RichTextStyle.allCases, id: \.self) { style in
                let active = editing.activeStyles.contains(style)
                Button {
                    editing.toggleStyle?(style)
                    playFormattingFeedback()
                } label: {
                    controlIcon(style.rawValue, active: active)
                }
                .accessibilityLabel(style.title)
                .accessibilityAddTraits(active ? .isSelected : [])
                .accessibilityIdentifier("\(identifierPrefix)-format-\(style.rawValue)")
            }
            listButton("Bulleted List", symbol: "list.bullet", identifier: "bullets", style: .bullets)
            listButton("Numbered List", symbol: "list.number", identifier: "numbers", style: .numbers)
            Spacer(minLength: 0)
            Button {
                dismiss()
            } label: {
                controlIcon("keyboard.chevron.compact.down")
            }
            .accessibilityLabel("Done")
            .accessibilityHint("Dismisses the keyboard")
            .accessibilityIdentifier(doneIdentifier)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, SpacingTokens.compact)
        .glassEffect(.regular, in: .capsule)
        .padding(.horizontal, SpacingTokens.standard)
        .padding(.vertical, SpacingTokens.compact)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("\(identifierPrefix)-format-toolbar")
    }

    private func listButton(_ title: LocalizedStringKey, symbol: String, identifier: String,
                            style: RichTextListStyle) -> some View {
        let active = editing.activeList == style
        return Button {
            editing.toggleList?(style)
            playFormattingFeedback()
        } label: {
            controlIcon(symbol, active: active)
        }
        .accessibilityLabel(title)
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityIdentifier("\(identifierPrefix)-format-\(identifier)")
    }

    private func controlIcon(_ symbol: String, active: Bool = false) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 17, weight: .medium))
            .foregroundStyle(active ? ColorTokens.onBrand : ColorTokens.textPrimary)
            .frame(width: SpacingTokens.minimumTouchTarget, height: SpacingTokens.minimumTouchTarget)
            .background {
                if active {
                    Circle().fill(ColorTokens.brandPrimary).padding(4)
                }
            }
            .contentShape(.rect)
    }

    private func playFormattingFeedback() {
        UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.7)
    }
}
