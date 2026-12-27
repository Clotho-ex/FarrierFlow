import SwiftUI
import UIKit
#if DEBUG
import OSLog
#endif

extension View {
    func actionConfirmation(
        _ title: LocalizedStringKey,
        isPresented: Binding<Bool>,
        actionTitle: LocalizedStringKey,
        cancelTitle: LocalizedStringKey = "Cancel",
        role: ButtonRole? = nil,
        actionIdentifier: String? = nil,
        message: Text? = nil,
        action: @escaping () -> Void
    ) -> some View {
        alert(title, isPresented: isPresented) {
            if let actionIdentifier {
                Button(actionTitle, role: role, action: action)
                    .accessibilityIdentifier(actionIdentifier)
            } else {
                Button(actionTitle, role: role, action: action)
            }
            Button(cancelTitle, role: .cancel) {}
        } message: {
            message
        }
    }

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

    func farrierFlowRefreshable(action: @escaping @MainActor @Sendable () async -> Void) -> some View {
        modifier(FarrierFlowRefreshModifier(action: action))
    }

    func farrierFlowBorderedAction(tint: Color = ColorTokens.textSecondary) -> some View {
        buttonStyle(.bordered)
            .controlSize(.regular)
            .tint(tint)
            .frame(maxWidth: .infinity, minHeight: SpacingTokens.minimumTouchTarget)
            .contentShape(Rectangle())
    }

    func farrierFlowCardActionShape() -> some View {
        buttonBorderShape(.roundedRectangle(radius: SpacingTokens.related))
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

private struct FarrierFlowRefreshModifier: ViewModifier {
    let action: @MainActor @Sendable () async -> Void
    @State private var impact: UIImpactFeedbackGenerator?
    @State private var pullFeedback = RefreshPullFeedback()
    @State private var isRefreshing = false
    #if DEBUG
    private static let pullProbeScenario = ProcessInfo.processInfo.environment["FARRIERFLOW_UI_TEST_REFRESH_PROBE"]
    private static let pullProbe = Logger(subsystem: "com.farrierflow.yusufcan.FarrierFlow", category: "RefreshPullProbe")
    #endif

    func body(content: Content) -> some View {
        content
            .scrollBounceBehavior(.always, axes: .vertical)
            .refreshable {
                #if DEBUG
                if let scenario = Self.pullProbeScenario {
                    Self.pullProbe.notice("\(scenario, privacy: .public): native refresh started")
                }
                #endif
                isRefreshing = true
                pullFeedback = RefreshPullFeedback()
                defer { isRefreshing = false }
                await action()
            }
            .onAppear {
                pullFeedback = RefreshPullFeedback(restingSince: ProcessInfo.processInfo.systemUptime)
            }
            .onScrollGeometryChange(for: Int.self, of: Self.pullDetent) { _, detent in
                playFeedback(at: detent)
            }
    }

    private nonisolated static func pullDetent(for geometry: ScrollGeometry) -> Int {
        RefreshPullFeedback.detent(forOverscroll: -(geometry.contentOffset.y + geometry.contentInsets.top))
    }

    private func playFeedback(at detent: Int) {
        if isRefreshing, detent > 0 { return }
        guard pullFeedback.advance(to: detent, at: ProcessInfo.processInfo.systemUptime) else { return }
        if impact == nil { impact = UIImpactFeedbackGenerator(style: .soft) }
        #if DEBUG
        if let scenario = Self.pullProbeScenario {
            Self.pullProbe.notice("\(scenario, privacy: .public): pull detent \(detent)")
        }
        #endif
        impact?.impactOccurred(intensity: 0.65)
        impact?.prepare()
    }
}

nonisolated struct RefreshPullFeedback {
    private static let pointsPerDetent: CGFloat = 12
    private static let finalDetent = 5

    private var restingSince: TimeInterval?
    private var isPullFromRest = false
    private var furthestDetent = 0
    private var lastImpact: TimeInterval?

    init(restingSince: TimeInterval? = nil) {
        self.restingSince = restingSince
    }

    static func detent(forOverscroll distance: CGFloat) -> Int {
        if distance < -2 { return -1 }
        // Stop the soft ticks before the native refresh control's release cue.
        let cutoff = CGFloat(finalDetent + 1) * pointsPerDetent
        return Int(min(max(distance, 0), cutoff) / pointsPerDetent)
    }

    mutating func advance(to detent: Int, at time: TimeInterval) -> Bool {
        if detent <= 0 {
            self = RefreshPullFeedback(restingSince: detent == 0 ? time : nil)
            return false
        }
        if furthestDetent == 0 {
            // Some SwiftUI lists report offsets for the pull but stay in the
            // idle phase. A settled top edge distinguishes a pull from a fling.
            isPullFromRest = restingSince.map { time - $0 >= 0.1 } ?? false
        }
        guard detent > furthestDetent else { return false }
        furthestDetent = detent
        guard isPullFromRest, detent <= Self.finalDetent,
              lastImpact.map({ time - $0 >= 0.045 }) ?? true else { return false }
        lastImpact = time
        return true
    }
}

struct FarrierFlowToolbarDeleteButton: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled

    let title: LocalizedStringKey
    let action: () -> Void

    var body: some View {
        Button(role: .destructive, action: action) {
            Label {
                Text(title)
            } icon: {
                if let symbol = UIImage(systemName: "trash") {
                    // Original rendering keeps the glyph red under the navigation bar's accent tint.
                    let paletteColor = isEnabled ? ColorTokens.Palette.destructive : ColorTokens.Palette.textSecondary
                    let traits = UITraitCollection(userInterfaceStyle: colorScheme == .dark ? .dark : .light)
                    Image(uiImage: symbol.withTintColor(paletteColor.resolvedColor(with: traits), renderingMode: .alwaysOriginal))
                } else {
                    Image(systemName: "trash")
                }
            }
            .labelStyle(.iconOnly)
        }
        .farrierFlowToolbarAction(tint: ColorTokens.destructive)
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
