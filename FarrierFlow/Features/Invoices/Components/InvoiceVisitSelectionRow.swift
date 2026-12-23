import SwiftUI

struct InvoiceVisitSelectionRow: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.locale) private var locale
    let choice: InvoiceVisitChoice
    let isSelected: Bool
    let onToggle: () -> Void

    var body: some View {
        Button(action: onToggle) {
            HStack(alignment: .top, spacing: SpacingTokens.rowContent) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isSelected ? ColorTokens.brandPrimary : ColorTokens.textSecondary)
                    .imageScale(.large)
                    .accessibilityHidden(true)
                if dynamicTypeSize.isAccessibilitySize {
                    stackedDetails
                } else {
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .firstTextBaseline, spacing: SpacingTokens.related) {
                            location.fixedSize(horizontal: true, vertical: false)
                            Spacer(minLength: 0)
                            VStack(alignment: .trailing, spacing: SpacingTokens.tight) {
                                dateText
                                subtotalText
                            }
                            .fixedSize()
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
        VStack(alignment: .leading, spacing: SpacingTokens.rowContent) {
            location
            dateText
            subtotalText
        }
    }

    private var location: some View {
        Text(choice.serviceLocationName)
            .font(Typography.recordTitle)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var dateText: some View {
        Text(choice.visitDate, format: .dateTime.month(.abbreviated).day().year())
            .font(Typography.recordMetadata)
            .foregroundStyle(ColorTokens.textSecondary)
    }

    private var subtotalText: some View {
        Text(subtotal)
            .font(Typography.recordMetadata)
            .foregroundStyle(ColorTokens.textSecondary)
    }

    private var accessibilityLabel: String {
        let date = choice.visitDate.formatted(
            .dateTime.month(.abbreviated).day().year().locale(locale)
        )
        return String(
            localized: "\(choice.serviceLocationName), visit on \(date), \(subtotal)",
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
