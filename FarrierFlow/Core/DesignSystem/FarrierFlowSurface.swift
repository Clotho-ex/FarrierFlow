import SwiftUI

extension View {
    func farrierFlowPrimaryAction() -> some View {
        modifier(FarrierFlowPrimaryActionModifier())
    }

    func farrierFlowStandardPrimaryAction() -> some View {
        farrierFlowPrimaryAction()
            .controlSize(.regular)
    }

    func farrierFlowStandardPrimaryActionLabel() -> some View {
        // The native button adds vertical padding around the label.
        frame(maxWidth: .infinity, minHeight: 32)
    }

    func farrierFlowToolbarAction(tint: Color = ColorTokens.brandActionText) -> some View {
        modifier(FarrierFlowToolbarActionModifier(tint: tint))
    }

    func farrierFlowBorderedAction(tint: Color = ColorTokens.textSecondary) -> some View {
        buttonStyle(.bordered)
            .controlSize(.regular)
            .tint(tint)
            .frame(maxWidth: .infinity, minHeight: SpacingTokens.minimumTouchTarget)
            .contentShape(Rectangle())
    }

    func farrierFlowScreenBackground() -> some View {
        frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(ColorTokens.background.ignoresSafeArea())
            .farrierFlowNavigationBackground()
    }

    @ViewBuilder
    func farrierFlowScrollBackground() -> some View {
        let content = scrollContentBackground(.hidden)
            .background(ColorTokens.background.ignoresSafeArea())
            .farrierFlowNavigationBackground()
        if #available(iOS 26, *) {
            content.scrollEdgeEffectStyle(.hard, for: .bottom)
        } else {
            content
        }
    }

    @ViewBuilder
    func farrierFlowNavigationBackground(_ color: Color = ColorTokens.background) -> some View {
        if #available(iOS 26, *) {
            toolbarBackgroundVisibility(.hidden, for: .navigationBar)
                .scrollEdgeEffectStyle(.soft, for: .top)
        } else {
            toolbarBackground(color, for: .navigationBar)
        }
    }
}

private struct FarrierFlowToolbarActionModifier: ViewModifier {
    @Environment(\.isEnabled) private var isEnabled

    let tint: Color

    func body(content: Content) -> some View {
        content
            .tint(tint)
            .foregroundStyle(isEnabled ? tint : ColorTokens.textSecondary)
    }
}

private struct FarrierFlowPrimaryActionModifier: ViewModifier {
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        content
            .buttonStyle(.borderedProminent)
            .tint(ColorTokens.brandPrimary)
            .foregroundStyle(isEnabled ? ColorTokens.onBrand : ColorTokens.textSecondary)
    }
}
