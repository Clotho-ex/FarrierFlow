import SwiftUI

struct RecordEmptyStateRow<Actions: View>: View {
    let title: LocalizedStringResource
    let description: Text?
    let actions: Actions

    init(_ title: LocalizedStringResource, description: Text? = nil, @ViewBuilder actions: () -> Actions) {
        self.title = title
        self.description = description
        self.actions = actions()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: SpacingTokens.related) {
            VStack(alignment: .leading, spacing: SpacingTokens.compact) {
                Text(title)
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
                description?.foregroundStyle(ColorTokens.textSecondary)
            }
            .fixedSize(horizontal: false, vertical: true)

            actions
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .listRowInsets(EdgeInsets(top: SpacingTokens.related, leading: 0, bottom: SpacingTokens.related, trailing: 0))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }
}
