import SwiftData
import SwiftUI

struct DemoDataButton: View {
    @Environment(\.modelContext) private var context
    @Environment(\.appClock) private var appClock
    @Environment(\.calendar) private var calendar
    @Environment(\.backupSync) private var backupSync
    @State private var isAvailable = false
    @State private var showsError = false

    let onLoaded: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            if isAvailable, workspaceIsLocal {
                Button("Load Demo Data", action: load)
                    .farrierFlowBorderedAction(tint: ColorTokens.brandActionText)
                    .accessibilityIdentifier("load-demo-data")
            }
        }
        .task { refreshAvailability() }
        .alert("Couldn’t Load Demo Data", isPresented: $showsError) {
            Button("OK", role: .cancel) { }
        }
    }

    private var workspaceIsLocal: Bool {
        backupSync?.session?.accountID == nil && backupSync?.session?.isBusy != true
    }

    private func refreshAvailability() {
        // An unavailable store cannot provide the empty-workspace guarantee.
        isAvailable = (try? DemoBusinessData.canLoad(in: context)) ?? false
    }

    private func load() {
        guard workspaceIsLocal else { return }
        do {
            try DemoBusinessData.load(in: context.container, now: appClock.now(), calendar: calendar)
            isAvailable = false
            onLoaded()
        } catch {
            refreshAvailability()
            showsError = true
        }
    }
}
