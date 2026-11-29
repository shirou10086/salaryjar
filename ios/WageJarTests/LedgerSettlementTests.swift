import XCTest
import WageJarCore
@testable import WageJar

final class LedgerSettlementTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suiteName: String!
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }()

    private var salary: SalaryConfig {
        SalaryConfig(
            monthlySalaryCents: 1_000_000,
            paidDaysPerMonth: 21.75,
            payday: 15
        )
    }

    override func setUpWithError() throws {
        suiteName = "WageJarTests.\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
    }

    override func tearDownWithError() throws {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        suiteName = nil
    }

    @MainActor
    func testFirstRunStoresBaselineWithoutRecordingIncome() throws {
        let store = LedgerStore(defaults: defaults)

        let outcome = try XCTUnwrap(
            store.settlePaydayIfDue(
                salary: salary,
                lastSettledPeriodEnd: nil,
                autoSettleEnabled: true,
                now: date(2026, 11, 20),
                calendar: calendar
            )
        )

        XCTAssertEqual(outcome.periodsSettled, 0)
        XCTAssertEqual(outcome.incomeCents, 0)
        XCTAssertEqual(outcome.lastPeriodEnd, date(2026, 11, 15))
        XCTAssertTrue(store.transactions.isEmpty)
    }

    @MainActor
    func testDuePaydayRecordsFullSalaryOnce() throws {
        let store = LedgerStore(defaults: defaults)

        let outcome = try XCTUnwrap(
            store.settlePaydayIfDue(
                salary: salary,
                lastSettledPeriodEnd: date(2026, 10, 15),
                autoSettleEnabled: true,
                now: date(2026, 11, 20),
                calendar: calendar
            )
        )

        XCTAssertEqual(outcome.periodsSettled, 1)
        XCTAssertEqual(outcome.incomeCents, 1_000_000)
        XCTAssertEqual(outcome.lastPeriodEnd, date(2026, 11, 15))
        XCTAssertEqual(store.transactions.count, 1)
        XCTAssertEqual(store.transactions.first?.settlementKey, "income:2026-11-15")
        XCTAssertEqual(
            store.transactions.first?.occurredAt,
            date(2026, 11, 15, hour: 9)
        )
        XCTAssertEqual(store.savingsCents, 1_000_000)
    }

    @MainActor
    func testMissedPaydaysAreCaughtUpInOrder() throws {
        let store = LedgerStore(defaults: defaults)

        let outcome = try XCTUnwrap(
            store.settlePaydayIfDue(
                salary: salary,
                lastSettledPeriodEnd: date(2026, 8, 15),
                autoSettleEnabled: true,
                now: date(2026, 11, 20),
                calendar: calendar
            )
        )

        XCTAssertEqual(outcome.periodsSettled, 3)
        XCTAssertEqual(outcome.incomeCents, 3_000_000)
        XCTAssertEqual(store.savingsCents, 3_000_000)
        XCTAssertEqual(
            Set(store.transactions.compactMap(\.settlementKey)),
            Set([
                "income:2026-09-15",
                "income:2026-10-15",
                "income:2026-11-15",
            ])
        )
    }

    @MainActor
    func testSettledPeriodIsNotRecordedTwice() throws {
        let store = LedgerStore(defaults: defaults)
        let lastSettled = date(2026, 10, 15)
        let now = date(2026, 11, 20)

        _ = store.settlePaydayIfDue(
            salary: salary,
            lastSettledPeriodEnd: lastSettled,
            autoSettleEnabled: true,
            now: now,
            calendar: calendar
        )
        let second = try XCTUnwrap(
            store.settlePaydayIfDue(
                salary: salary,
                lastSettledPeriodEnd: lastSettled,
                autoSettleEnabled: true,
                now: now,
                calendar: calendar
            )
        )

        XCTAssertEqual(second.periodsSettled, 0)
        XCTAssertEqual(second.incomeCents, 0)
        XCTAssertEqual(store.transactions.count, 1)
        XCTAssertEqual(store.savingsCents, 1_000_000)
    }

    @MainActor
    func testDisabledAutoSettlementDoesNothing() throws {
        let store = LedgerStore(defaults: defaults)

        let outcome = store.settlePaydayIfDue(
            salary: salary,
            lastSettledPeriodEnd: date(2026, 10, 15),
            autoSettleEnabled: false,
            now: date(2026, 11, 20),
            calendar: calendar
        )

        XCTAssertNil(outcome)
        XCTAssertTrue(store.transactions.isEmpty)
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 0) -> Date {
        calendar.date(
            from: DateComponents(
                year: year,
                month: month,
                day: day,
                hour: hour
            )
        )!
    }
}
