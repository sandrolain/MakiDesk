import Foundation

public enum HomebrewItemKind: String, Codable, Sendable {
    case formula
    case cask
}

public struct HomebrewFormula: Identifiable, Codable, Equatable, Sendable {
    public var id: String { name }
    public let name: String
    public let fullName: String
    public let description: String
    public let installedVersions: [String]
    public let installedOnRequest: Bool
    public let pinned: Bool
    public let outdated: Bool
    public let caveat: String?
    public let homepage: String?
    public var sizeBytes: Int64
    public var installedAt: Date?
    public var binaryPaths: [String]
    public var lastUsedAt: Date?
    public var usageCount: Int
    public var usageConfidence: UsageConfidence
    public var isLeaf: Bool
    public var dependents: [String]

    public var officialURL: URL? {
        if let homepage, let url = URL(string: homepage),
           let scheme = url.scheme,
           scheme == "https" || scheme == "http" {
            return url
        }
        return URL(string: "https://formulae.brew.sh/formula/\(name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? name)")
    }

    public init(name: String, fullName: String, description: String,
                installedVersions: [String], installedOnRequest: Bool,
                pinned: Bool, outdated: Bool, caveat: String?, homepage: String? = nil,
                sizeBytes: Int64 = 0, installedAt: Date? = nil,
                binaryPaths: [String] = [], lastUsedAt: Date? = nil,
                usageCount: Int = 0, usageConfidence: UsageConfidence = .unknown,
                isLeaf: Bool = false, dependents: [String] = []) {
        self.name = name
        self.fullName = fullName
        self.description = description
        self.installedVersions = installedVersions
        self.installedOnRequest = installedOnRequest
        self.pinned = pinned
        self.outdated = outdated
        self.caveat = caveat
        self.homepage = homepage
        self.sizeBytes = sizeBytes
        self.installedAt = installedAt
        self.binaryPaths = binaryPaths
        self.lastUsedAt = lastUsedAt
        self.usageCount = usageCount
        self.usageConfidence = usageConfidence
        self.isLeaf = isLeaf
        self.dependents = dependents
    }
}

public enum UsageConfidence: String, Codable, Sendable {
    case unknown
    case estimated
    case measured

    public var title: String {
        switch self {
        case .unknown: "No data"
        case .estimated: "Estimated"
        case .measured: "Measured"
        }
    }
}

public struct HomebrewCask: Identifiable, Codable, Equatable, Sendable {
    public var id: String { token }
    public let token: String
    public let name: String
    public let description: String
    public let installedVersion: String?
    public let currentVersion: String?
    public let outdated: Bool
    public let caveat: String?
    public let homepage: String?

    public init(token: String, name: String, description: String,
                installedVersion: String?, currentVersion: String?,
                outdated: Bool, caveat: String?, homepage: String? = nil) {
        self.token = token
        self.name = name
        self.description = description
        self.installedVersion = installedVersion
        self.currentVersion = currentVersion
        self.outdated = outdated
        self.caveat = caveat
        self.homepage = homepage
    }
}

public struct HomebrewInventory: Codable, Equatable, Sendable {
    public var formulas: [HomebrewFormula]
    public var casks: [HomebrewCask]
    public var brewVersion: String
    public var prefix: String
    public var refreshedAt: Date
    public var issues: [String]

    public init(formulas: [HomebrewFormula] = [], casks: [HomebrewCask] = [],
                brewVersion: String = "", prefix: String = "",
                refreshedAt: Date = Date(), issues: [String] = []) {
        self.formulas = formulas
        self.casks = casks
        self.brewVersion = brewVersion
        self.prefix = prefix
        self.refreshedAt = refreshedAt
        self.issues = issues
    }
}

public struct UnusedCandidate: Identifiable, Sendable {
    public var id: String { formula.name }
    public let formula: HomebrewFormula
    public let unusedDays: Int?
    public let score: Int
    public let reasons: [String]

    public init(formula: HomebrewFormula, unusedDays: Int?, score: Int, reasons: [String] = []) {
        self.formula = formula
        self.unusedDays = unusedDays
        self.score = score
        self.reasons = reasons
    }
}

public enum HomebrewAnalysis {
    public static func candidates(_ inventory: HomebrewInventory,
                                  now: Date = Date()) -> [UnusedCandidate] {
        inventory.formulas.filter(\.isLeaf).map { formula in
            let days = formula.lastUsedAt.map {
                max(0, Calendar.current.dateComponents([.day], from: $0, to: now).day ?? 0)
            }
            var score = 0
            var reasons: [String] = ["It is a leaf formula, not an internal dependency."]
            if let days {
                score += min(days, 365)
                reasons.append("The selected \(formula.usageConfidence.title.lowercased()) usage signal indicates \(days) days since last use.")
            } else if let installedAt = formula.installedAt {
                score += min(max(0, Calendar.current.dateComponents([.day], from: installedAt, to: now).day ?? 0), 365)
                score += 25
                let installedDays = max(0, Calendar.current.dateComponents([.day], from: installedAt, to: now).day ?? 0)
                reasons.append("No usage record was found; age since installation (\(installedDays) days) is used as an estimate.")
            } else {
                score += 10
                reasons.append("No usage or installation date was found.")
            }
            if formula.sizeBytes > 100_000_000 {
                score += 20
                reasons.append("The installed formula uses more than 100 MB.")
            }
            if formula.outdated {
                score += 10
                reasons.append("An update is available.")
            }
            if formula.installedOnRequest == false {
                score -= 40
                reasons.append("It was not recorded as explicitly requested, so a transitive dependency risk is included.")
            }
            return UnusedCandidate(formula: formula, unusedDays: days,
                                   score: max(0, score), reasons: reasons)
        }.sorted {
            if $0.score != $1.score { return $0.score > $1.score }
            return $0.formula.name.localizedCaseInsensitiveCompare($1.formula.name) == .orderedAscending
        }
    }
}
