import Foundation

public enum Weekday: Int, CaseIterable, Codable, Sendable {
    case sunday = 1
    case monday = 2
    case tuesday = 3
    case wednesday = 4
    case thursday = 5
    case friday = 6
    case saturday = 7
}

public enum WorkStatus: String, Codable, Sendable {
    case restDay
    case beforeWork
    case working
    case unpaidBreak
    case finished
}

public struct MinuteRange: Codable, Equatable, Sendable {
    public let start: Int
    public let end: Int

    public init(start: Int, end: Int) {
        self.start = start
        self.end = end
    }
}

public struct WorkSchedule: Codable, Equatable, Sendable {
    public static let defaultWorkDays = Set(Weekday.allCases.filter {
        $0 != .saturday && $0 != .sunday
    })

    public var workDays: Set<Weekday>
    public var startMinute: Int
    public var endMinute: Int
    public var lunchStartMinute: Int
    public var lunchEndMinute: Int
    public var lunchPaid: Bool
    public var dinnerEnabled: Bool
    public var dinnerStartMinute: Int
    public var dinnerEndMinute: Int
    public var dinnerPaid: Bool

    public init(
        workDays: Set<Weekday> = WorkSchedule.defaultWorkDays,
        startMinute: Int = 9 * 60,
        endMinute: Int = 18 * 60,
        lunchStartMinute: Int = 12 * 60,
        lunchEndMinute: Int = 13 * 60,
        lunchPaid: Bool = false,
        dinnerEnabled: Bool = false,
        dinnerStartMinute: Int = 18 * 60,
        dinnerEndMinute: Int = 18 * 60 + 30,
        dinnerPaid: Bool = false
    ) {
        self.workDays = workDays
        self.startMinute = startMinute
        self.endMinute = endMinute
        self.lunchStartMinute = lunchStartMinute
        self.lunchEndMinute = lunchEndMinute
        self.lunchPaid = lunchPaid
        self.dinnerEnabled = dinnerEnabled
        self.dinnerStartMinute = dinnerStartMinute
        self.dinnerEndMinute = dinnerEndMinute
        self.dinnerPaid = dinnerPaid
    }

    public var lunchActive: Bool {
        lunchEndMinute > lunchStartMinute &&
            lunchStartMinute >= startMinute &&
            lunchEndMinute <= endMinute
    }

    public var dinnerActive: Bool {
        dinnerEnabled &&
            dinnerEndMinute > dinnerStartMinute &&
            dinnerStartMinute >= startMinute &&
            dinnerEndMinute <= endMinute
    }

    public var paidSegments: [MinuteRange] {
        var unpaidBreaks: [MinuteRange] = []
        if !lunchPaid && lunchActive {
            unpaidBreaks.append(MinuteRange(start: lunchStartMinute, end: lunchEndMinute))
        }
        if !dinnerPaid && dinnerActive {
            unpaidBreaks.append(MinuteRange(start: dinnerStartMinute, end: dinnerEndMinute))
        }
        guard !unpaidBreaks.isEmpty else {
            return [MinuteRange(start: startMinute, end: endMinute)]
        }

        var mergedBreaks: [MinuteRange] = []
        for breakRange in unpaidBreaks.sorted(by: { $0.start < $1.start }) {
            guard let previous = mergedBreaks.last else {
                mergedBreaks.append(breakRange)
                continue
            }
            if breakRange.start > previous.end {
                mergedBreaks.append(breakRange)
            } else {
                mergedBreaks[mergedBreaks.count - 1] = MinuteRange(
                    start: previous.start,
                    end: max(previous.end, breakRange.end)
                )
            }
        }

        var segments: [MinuteRange] = []
        var cursor = startMinute
        for breakRange in mergedBreaks {
            if breakRange.start > cursor {
                segments.append(MinuteRange(start: cursor, end: breakRange.start))
            }
            cursor = max(cursor, breakRange.end)
        }
        if cursor < endMinute {
            segments.append(MinuteRange(start: cursor, end: endMinute))
        }
        return segments
    }

    public var paidSecondsPerDay: Int {
        paidSegments.reduce(0) { total, segment in
            total + max(0, segment.end - segment.start) * 60
        }
    }

    public func isWorkDay(_ date: Date, calendar: Calendar) -> Bool {
        guard let weekday = Weekday(rawValue: calendar.component(.weekday, from: date)) else {
            return false
        }
        return workDays.contains(weekday)
    }
}

public struct SalaryConfig: Codable, Equatable, Sendable {
    public var monthlySalaryCents: Int
    public var paidDaysPerMonth: Double
    public var payday: Int
    public var schedule: WorkSchedule

    public init(
        monthlySalaryCents: Int = 1_000_000,
        paidDaysPerMonth: Double = 21.75,
        payday: Int = 15,
        schedule: WorkSchedule = WorkSchedule()
    ) {
        self.monthlySalaryCents = monthlySalaryCents
        self.paidDaysPerMonth = paidDaysPerMonth
        self.payday = payday
        self.schedule = schedule
    }
}

public struct SettlementPeriod: Equatable, Sendable {
    public let start: Date
    public let end: Date
    public let key: String

    public init(start: Date, end: Date, key: String) {
        self.start = start
        self.end = end
        self.key = key
    }
}

public struct SalaryClock: Sendable {
    public let config: SalaryConfig

    public init(config: SalaryConfig) {
        self.config = config
    }

    public var paidSecondsPerDay: Int {
        config.schedule.paidSecondsPerDay
    }

    public var dailyPayCents: Double {
        guard config.paidDaysPerMonth > 0 else { return 0 }
        return Double(config.monthlySalaryCents) / config.paidDaysPerMonth
    }

    public var centsPerSecond: Double {
        guard paidSecondsPerDay > 0 else { return 0 }
        return dailyPayCents / Double(paidSecondsPerDay)
    }

    public func status(at date: Date, calendar: Calendar = .current) -> WorkStatus {
        guard config.schedule.isWorkDay(date, calendar: calendar) else {
            return .restDay
        }
        let second = secondOfDay(for: date, calendar: calendar)
        let schedule = config.schedule
        if second < schedule.startMinute * 60 {
            return .beforeWork
        }
        if second >= schedule.endMinute * 60 {
            return .finished
        }
        if !schedule.lunchPaid &&
            schedule.lunchActive &&
            contains(second, rangeStart: schedule.lunchStartMinute, rangeEnd: schedule.lunchEndMinute) {
            return .unpaidBreak
        }
        if !schedule.dinnerPaid &&
            schedule.dinnerActive &&
            contains(second, rangeStart: schedule.dinnerStartMinute, rangeEnd: schedule.dinnerEndMinute) {
            return .unpaidBreak
        }
        return .working
    }

    public func earnedToday(at date: Date, calendar: Calendar = .current) -> Double {
        let dayStart = calendar.startOfDay(for: date)
        return earnedCents(from: dayStart, to: date, calendar: calendar)
    }

    public func earnedCents(
        from: Date,
        to: Date,
        calendar: Calendar = .current
    ) -> Double {
        guard to > from else { return 0 }
        var totalSeconds = 0.0
        var day = calendar.startOfDay(for: from)
        let lastDay = calendar.startOfDay(for: to)

        while day <= lastDay {
            if config.schedule.isWorkDay(day, calendar: calendar) {
                for segment in config.schedule.paidSegments {
                    guard
                        let segmentStart = calendar.date(
                            byAdding: .minute,
                            value: segment.start,
                            to: day
                        ),
                        let segmentEnd = calendar.date(
                            byAdding: .minute,
                            value: segment.end,
                            to: day
                        )
                    else {
                        continue
                    }
                    let overlapStart = max(from, segmentStart)
                    let overlapEnd = min(to, segmentEnd)
                    if overlapEnd > overlapStart {
                        totalSeconds += overlapEnd.timeIntervalSince(overlapStart)
                    }
                }
            }
            guard let nextDay = calendar.date(byAdding: .day, value: 1, to: day) else {
                break
            }
            day = nextDay
        }

        return totalSeconds * centsPerSecond
    }

    public func dayProgress(at date: Date, calendar: Calendar = .current) -> Double {
        let duration = Double(config.schedule.endMinute - config.schedule.startMinute) * 60
        guard duration > 0 else { return 0 }
        let elapsed = Double(secondOfDay(for: date, calendar: calendar)) -
            Double(config.schedule.startMinute * 60)
        return min(max(elapsed / duration, 0), 1)
    }

    // MARK: - Payday settlement

    /// The payday in the month containing `date`, clamped to the last day of short months.
    public func paydayDate(inMonthOf date: Date, calendar: Calendar = .current) -> Date {
        let components = calendar.dateComponents([.year, .month], from: date)
        let dayCount = calendar.range(of: .day, in: .month, for: date)?.count ?? 28
        let day = min(max(config.payday, 1), dayCount)
        return calendar.date(
            from: DateComponents(
                year: components.year,
                month: components.month,
                day: day
            )
        ) ?? calendar.startOfDay(for: date)
    }

    /// The first payday strictly after `date`.
    public func nextPayday(after date: Date, calendar: Calendar = .current) -> Date {
        let today = calendar.startOfDay(for: date)
        let thisMonth = paydayDate(inMonthOf: today, calendar: calendar)
        if thisMonth > today {
            return thisMonth
        }
        guard let nextMonth = calendar.date(byAdding: .month, value: 1, to: today) else {
            return thisMonth
        }
        return paydayDate(inMonthOf: nextMonth, calendar: calendar)
    }

    /// The most recent payday on or before `date`.
    public func paydayOnOrBefore(_ date: Date, calendar: Calendar = .current) -> Date {
        let today = calendar.startOfDay(for: date)
        let thisMonth = paydayDate(inMonthOf: today, calendar: calendar)
        if thisMonth <= today {
            return thisMonth
        }
        guard let previousMonth = calendar.date(byAdding: .month, value: -1, to: today) else {
            return thisMonth
        }
        return paydayDate(inMonthOf: previousMonth, calendar: calendar)
    }

    /// Whole days until the next payday. Payday itself returns 0.
    public func daysToPayday(from date: Date, calendar: Calendar = .current) -> Int {
        let today = calendar.startOfDay(for: date)
        guard let yesterday = calendar.date(byAdding: .day, value: -1, to: today) else {
            return 0
        }
        let next = nextPayday(after: yesterday, calendar: calendar)
        return calendar.dateComponents([.day], from: today, to: next).day ?? 0
    }

    /// The salary period ending on `end`, from the day after the previous payday.
    public func periodEnding(at end: Date, calendar: Calendar = .current) -> SettlementPeriod {
        let endDay = calendar.startOfDay(for: end)
        let previousMonth = calendar.date(byAdding: .month, value: -1, to: endDay) ?? endDay
        let previousPayday = paydayDate(inMonthOf: previousMonth, calendar: calendar)
        let start = calendar.date(byAdding: .day, value: 1, to: previousPayday) ?? previousPayday
        return SettlementPeriod(
            start: start,
            end: endDay,
            key: Self.settlementKey(for: endDay, calendar: calendar)
        )
    }

    /// Paydays that became due after `lastSettledEnd`, in ascending order.
    ///
    /// A `nil` baseline returns only the latest payday so a first launch never
    /// backfills historical salary. `limit` caps catch-up after long absences.
    public func duePeriods(
        lastSettledEnd: Date?,
        now: Date,
        calendar: Calendar = .current,
        limit: Int = 24
    ) -> [SettlementPeriod] {
        let latest = paydayOnOrBefore(now, calendar: calendar)
        var periods: [SettlementPeriod] = []
        var cursor = latest
        var step = 0
        while step <= limit {
            if let lastSettledEnd,
               cursor <= calendar.startOfDay(for: lastSettledEnd) {
                break
            }
            periods.append(periodEnding(at: cursor, calendar: calendar))
            guard let previousMonth = calendar.date(byAdding: .month, value: -1, to: cursor) else {
                break
            }
            cursor = paydayDate(inMonthOf: previousMonth, calendar: calendar)
            step += 1
        }

        let ordered = Array(periods.reversed())
        if lastSettledEnd == nil {
            return Array(ordered.suffix(1))
        }
        return Array(ordered.suffix(limit))
    }

    /// Stable `yyyy-MM-dd` key used to deduplicate automatic settlement entries.
    public static func settlementKey(
        for date: Date,
        calendar: Calendar = .current
    ) -> String {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        return String(
            format: "%04d-%02d-%02d",
            components.year ?? 0,
            components.month ?? 0,
            components.day ?? 0
        )
    }

    private func secondOfDay(for date: Date, calendar: Calendar) -> Int {
        calendar.component(.hour, from: date) * 3600 +
            calendar.component(.minute, from: date) * 60 +
            calendar.component(.second, from: date)
    }

    private func contains(_ second: Int, rangeStart: Int, rangeEnd: Int) -> Bool {
        second >= rangeStart * 60 && second < rangeEnd * 60
    }
}
