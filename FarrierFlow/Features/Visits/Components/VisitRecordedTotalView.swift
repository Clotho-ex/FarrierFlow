import SwiftUI

struct VisitRecordedTotalView: View {
    @Environment(\.locale) private var locale
    let total: VisitRecordedTotal
    var isDraft = false

    var body: some View {
        if total != .none {
            label
                .accessibilityLabel(isDraft ? Text("Draft visit total, \(amount)") : Text("Saved visit total, \(amount)"))
                .accessibilityHint("Recorded services across all clients in this visit.")
                .accessibilityIdentifier(isDraft ? "visit-draft-total" : "visit-saved-total")
        }
    }

    private var label: some View {
        Text(isDraft ? LocalizedStringKey("Draft total \(amount)") : LocalizedStringKey("Saved total \(amount)"))
            .rollingStateText(value: "\(isDraft)-\(amount)")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(ColorTokens.textPrimary)
            .monospacedDigit()
            .fixedSize(horizontal: false, vertical: true)
    }

    private var amount: String {
        switch total {
        case .none, .unavailable:
            String(localized: "Unavailable", locale: locale)
        case let .available(minorUnits, currencyCode):
            MoneyFormatter.currency(minorUnits: minorUnits, currencyCode: currencyCode, locale: locale)
                ?? String(localized: "Unavailable", locale: locale)
        }
    }
}
