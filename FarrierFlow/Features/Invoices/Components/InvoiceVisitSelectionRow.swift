import SwiftUI

struct InvoiceVisitSelectionRow: View {
    @Environment(\.recordDates) private var recordDates
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.locale) private var locale
    let choice: InvoiceVisitChoice
    let isSelected: Bool
    let onToggle: () -> Void

    var body: some View {
        Button(action: onToggle) {
            HStack(alignment: .firstTextBaseline, spacing: SpacingTokens.compact) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(Typography.recordTitle)
                    .foregroundStyle(isSelected ? ColorTokens.brandActionText : ColorTokens.textSecondary)
                    .accessibilityHidden(true)
                if dynamicTypeSize.isAccessibilitySize {
                    stackedDetails
                } else {
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .firstTextBaseline, spacing: SpacingTokens.related) {
                            visitDetails.fixedSize(horizontal: true, vertical: false)
                            Spacer(minLength: 0)
                            subtotalDetails(alignment: .trailing).fixedSize()
                        }
                        stackedDetails
                    }
                }
            }
            .frame(maxWidth: .infinity, minHeight: SpacingTokens.minimumTouchTarget, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityValue(isSelected ? "Selected" : "Not selected")
        .accessibilityHint("Includes all eligible recorded work for this client.")
    }

    private var stackedDetails: some View {
        VStack(alignment: .leading, spacing: SpacingTokens.compact) {
            visitDetails
            subtotalDetails(alignment: .leading)
        }
    }

    private var visitDetails: some View {
        VStack(alignment: .leading, spacing: SpacingTokens.rowContent) {
            Text(choice.serviceLocationName)
                .font(Typography.recordTitle)
            Text("Visit date: \(date)")
                .font(Typography.recordMetadata)
                .foregroundStyle(ColorTokens.textSecondary)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func subtotalDetails(alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: SpacingTokens.rowContent) {
            Text("Visit subtotal")
                .font(Typography.recordMetadata)
                .foregroundStyle(ColorTokens.textSecondary)
            Text(verbatim: subtotal)
                .font(.subheadline.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(ColorTokens.textPrimary)
        }
    }

    private var date: String { recordDates.dateTime(choice.visitDate) }

    private var accessibilityLabel: String {
        String(
            localized: "\(choice.serviceLocationName), visit date \(date), visit subtotal \(subtotal)",
            locale: locale
        )
    }

    private var subtotal: String {
        MoneyFormatter.currency(
            minorUnits: choice.subtotalMinorUnits,
            currencyCode: choice.currencyCode,
            locale: locale
        )
            ?? String(localized: "Unavailable", locale: locale)
    }
}
