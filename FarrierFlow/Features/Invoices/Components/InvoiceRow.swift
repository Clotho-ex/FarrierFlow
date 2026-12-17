import Foundation
import SwiftUI

struct InvoiceRow: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.locale) private var locale
    let number: String
    let clientName: String?
    let invoiceDate: Date
    let total: MoneyAvailability
    let currencyCode: String
    let status: InvoiceStatus

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                stackedContent
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: SpacingTokens.related) {
                        invoiceIdentity.fixedSize(horizontal: true, vertical: false)
                        Spacer(minLength: 0)
                        paymentSummary(alignment: .trailing)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    stackedContent
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityValue("\(formattedTotal), \(status.displayName)")
        .accessibilityIdentifier("invoice-row-\(number)")
    }

    private var stackedContent: some View {
        VStack(alignment: .leading, spacing: SpacingTokens.compact) {
            invoiceIdentity
            paymentSummary(alignment: .leading)
        }
    }

    private var invoiceIdentity: some View {
        VStack(alignment: .leading, spacing: SpacingTokens.rowContent) {
            Text("Invoice \(number)")
                .font(Typography.recordTitle)
            if let clientName {
                Text(verbatim: clientName)
                    .font(Typography.recordMetadata)
                    .foregroundStyle(ColorTokens.textSecondary)
            }
            Text(
                invoiceDate,
                format: .dateTime.month(.abbreviated).day().year()
            )
            .font(Typography.recordMetadata)
            .foregroundStyle(ColorTokens.textSecondary)
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func paymentSummary(alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: SpacingTokens.rowContent) {
            Text(verbatim: formattedTotal)
                .rollingStateText(value: formattedTotal)
                .font(.body.weight(.medium))
                .monospacedDigit()
            Text(status.displayName)
                .rollingStateText(value: status.rawValue)
                .font(Typography.recordMetadata)
                .foregroundStyle(status == .paid ? ColorTokens.success : ColorTokens.textSecondary)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var accessibilityLabel: String {
        let date = invoiceDate.formatted(
            .dateTime.month(.abbreviated).day().year().locale(locale)
        )
        guard let clientName else {
            return String(
                localized: "Invoice \(number), \(date)",
                locale: locale
            )
        }
        return String(
            localized: "Invoice \(number), \(clientName), \(date)",
            locale: locale
        )
    }

    private var formattedTotal: String {
        switch total {
        case .available(let amount):
            MoneyFormatter.currency(
                minorUnits: amount,
                currencyCode: currencyCode,
                locale: locale
            )
                ?? String(localized: "Unavailable", locale: locale)
        case .unavailable:
            String(localized: "Unavailable", locale: locale)
        }
    }
}

extension InvoiceRow {
    init(summary: InvoiceSummary, showsClientName: Bool = true) {
        self.init(number: summary.number, clientName: showsClientName ? summary.clientName : nil,
                  invoiceDate: summary.invoiceDate, total: summary.total,
                  currencyCode: summary.currencyCode, status: summary.status)
    }
}
