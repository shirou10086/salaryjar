import SwiftUI

@main
@MainActor
struct WageJarApp: App {
    @StateObject private var store = SettingsStore()
    @StateObject private var ledger = LedgerStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environmentObject(ledger)
                .task {
                    settlePaydayIfDue()
                }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active {
                        settlePaydayIfDue()
                    }
                }
                .onChange(of: store.settings.onboarded) { _, onboarded in
                    if onboarded {
                        settlePaydayIfDue()
                    }
                }
        }
    }

    private func settlePaydayIfDue() {
        guard store.settings.onboarded else { return }
        guard let outcome = ledger.settlePaydayIfDue(
            salary: store.settings.salary,
            lastSettledPeriodEnd: store.settings.lastSettledPeriodEnd,
            autoSettleEnabled: store.settings.autoSettleEnabled
        ) else {
            return
        }
        guard outcome.lastPeriodEnd != store.settings.lastSettledPeriodEnd else {
            return
        }
        var settings = store.settings
        settings.lastSettledPeriodEnd = outcome.lastPeriodEnd
        store.settings = settings
    }
}
