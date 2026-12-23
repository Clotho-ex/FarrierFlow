import SwiftUI

struct VisitHorseResultRow: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let horse: VisitHorseResult

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: SpacingTokens.rowContent))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: SpacingTokens.related))
        layout {
            Text(verbatim: horse.horseName)
                .font(Typography.recordTitle)
                .fixedSize(horizontal: false, vertical: true)
            if horse.outcome != .serviced {
                if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 0) }
                Text(horse.outcome.localizedTitle)
                    .font(Typography.recordMetadata.weight(.semibold))
                    .foregroundStyle(ColorTokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: horse.horseName))
        .accessibilityValue(Text(horse.outcome.localizedTitle))
        .accessibilityAddTraits(.isHeader)
    }
}
