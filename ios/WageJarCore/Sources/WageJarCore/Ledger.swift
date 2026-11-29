import Foundation

public enum TransactionKind: String, Codable, CaseIterable, Sendable {
    case expense
    case income
    case savingIn
    case savingOut
}

public struct LedgerTransaction: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public var type: TransactionKind
    public var amountCents: Int
    public var category: String
    public var note: String
    public var occurredAt: Date
    /// Non-nil for entries created by automatic payday settlement.
    public var settlementKey: String?

    public var isAutomatic: Bool {
        settlementKey != nil
    }

    public init(
        id: UUID = UUID(),
        type: TransactionKind,
        amountCents: Int,
        category: String,
        note: String = "",
        occurredAt: Date = Date(),
        settlementKey: String? = nil
    ) {
        self.id = id
        self.type = type
        self.amountCents = amountCents
        self.category = category
        self.note = note
        self.occurredAt = occurredAt
        self.settlementKey = settlementKey
    }
}

public enum LedgerMath {
    public static let balanceCalibrationCategory = "balance_calibration"

    public static func balanceDeltaCents(for transaction: LedgerTransaction) -> Int {
        switch transaction.type {
        case .income:
            transaction.amountCents
        case .expense:
            -transaction.amountCents
        case .savingIn where transaction.category == balanceCalibrationCategory:
            transaction.amountCents
        case .savingOut where transaction.category == balanceCalibrationCategory:
            -transaction.amountCents
        case .savingIn, .savingOut:
            0
        }
    }

    public static func savingsCents(transactions: [LedgerTransaction]) -> Int {
        transactions.reduce(0) { $0 + balanceDeltaCents(for: $1) }
    }
}
