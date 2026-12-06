import Foundation

public struct CopilotAccountUsage: Equatable, Sendable {
    public let premiumRequestsUsed: Int64?
    public let premiumRequestsIncluded: Int64?
    public let premiumRequestsBilled: Int64?
    public let aiCreditsUsed: Double?
    public let premiumRequestsReportAvailable: Bool
    public let aiCreditsReportAvailable: Bool
    public let updatedAt: Date

    public init(premiumRequestsUsed: Int64?,
                premiumRequestsIncluded: Int64?,
                premiumRequestsBilled: Int64?,
                aiCreditsUsed: Double?,
                premiumRequestsReportAvailable: Bool,
                aiCreditsReportAvailable: Bool,
                updatedAt: Date) {
        self.premiumRequestsUsed = premiumRequestsUsed
        self.premiumRequestsIncluded = premiumRequestsIncluded
        self.premiumRequestsBilled = premiumRequestsBilled
        self.aiCreditsUsed = aiCreditsUsed
        self.premiumRequestsReportAvailable = premiumRequestsReportAvailable
        self.aiCreditsReportAvailable = aiCreditsReportAvailable
        self.updatedAt = updatedAt
    }
}

/// Reads only user-level Copilot billing aggregates; raw report rows and
/// account identifiers are not retained by this value.
public enum CopilotAccountUsageParser {
    public static func parse(premiumRequests: Any?, aiCredits: Any?,
                             premiumRequestsReportAvailable: Bool = true,
                             aiCreditsReportAvailable: Bool = true,
                             updatedAt: Date = Date()) -> CopilotAccountUsage? {
        let premiumItems = usageItems(from: premiumRequests).filter { item in
            let product = (item["product"] as? String ?? "").lowercased()
            let sku = (item["sku"] as? String ?? "").lowercased()
            let unit = (item["unitType"] as? String ?? "").lowercased()
            return (product.contains("copilot") || sku.contains("copilot"))
                && (sku.contains("premium request") || unit == "requests")
        }
        let creditItems = usageItems(from: aiCredits).filter { item in
            let product = (item["product"] as? String ?? "").lowercased()
            let sku = (item["sku"] as? String ?? "").lowercased()
            let unit = (item["unitType"] as? String ?? "").lowercased()
            return (product.contains("copilot") || sku.contains("copilot"))
                && (sku.contains("credit") || unit.contains("credit"))
        }
        guard premiumRequests != nil || aiCredits != nil else { return nil }
        return CopilotAccountUsage(
            premiumRequestsUsed: sumInteger("grossQuantity", in: premiumItems),
            premiumRequestsIncluded: sumInteger("discountQuantity", in: premiumItems),
            premiumRequestsBilled: sumInteger("netQuantity", in: premiumItems),
            aiCreditsUsed: sumNumber("grossQuantity", in: creditItems),
            premiumRequestsReportAvailable: premiumRequestsReportAvailable,
            aiCreditsReportAvailable: aiCreditsReportAvailable,
            updatedAt: updatedAt
        )
    }

    private static func usageItems(from value: Any?) -> [[String: Any]] {
        guard let root = value as? [String: Any],
              let items = root["usageItems"] as? [[String: Any]] else { return [] }
        return items
    }

    private static func sumInteger(_ key: String, in items: [[String: Any]]) -> Int64? {
        let values = items.compactMap { finiteNumber($0[key]) }
        guard values.isEmpty == false else { return nil }
        let total = values.reduce(0, +)
        guard total.isFinite else { return Int64.max }
        if total >= Double(Int64.max) { return Int64.max }
        return Int64(total.rounded(.towardZero))
    }

    private static func sumNumber(_ key: String, in items: [[String: Any]]) -> Double? {
        let values = items.compactMap { finiteNumber($0[key]) }
        guard values.isEmpty == false else { return nil }
        let total = values.reduce(0, +)
        return total.isFinite ? total : nil
    }

    private static func finiteNumber(_ value: Any?) -> Double? {
        guard let number = value as? NSNumber else { return nil }
        let value = number.doubleValue
        return value.isFinite && value >= 0 ? value : nil
    }
}
