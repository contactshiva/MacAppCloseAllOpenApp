import Foundation

public struct AvailableUpdate: Identifiable, Hashable, Sendable {
    public enum Source: String, Sendable { case homebrewFormula = "Homebrew", homebrewCask = "Homebrew Cask", sparkle = "App", appStore = "App Store" }

    /// Includes the app's path: the same app can be installed in /Applications and ~/Applications.
    public var id: String { source.rawValue + ":" + name + ":" + (appURL?.path ?? "") }
    public let name: String
    public let installedVersion: String
    public let latestVersion: String
    public let source: Source
    /// App bundle for Sparkle / App Store apps.
    public let appURL: URL?
    public let pinned: Bool

    public init(name: String, installedVersion: String, latestVersion: String, source: Source, appURL: URL? = nil, pinned: Bool = false) {
        self.name = name
        self.installedVersion = installedVersion
        self.latestVersion = latestVersion
        self.source = source
        self.appURL = appURL
        self.pinned = pinned
    }
}

public enum VersionCompare {
    /// Compares dotted versions numerically ("1.10" > "1.9"); suffixes like "_1" or "-beta" compare as extra parts.
    public static func isNewer(_ candidate: String, than installed: String) -> Bool {
        compare(candidate, installed) == .orderedDescending
    }

    public static func compare(_ a: String, _ b: String) -> ComparisonResult {
        let pa = parts(a), pb = parts(b)
        for i in 0..<max(pa.count, pb.count) {
            let x = i < pa.count ? pa[i] : 0
            let y = i < pb.count ? pb[i] : 0
            if x != y { return x < y ? .orderedAscending : .orderedDescending }
        }
        return .orderedSame
    }

    static func parts(_ version: String) -> [Int] {
        version.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0.prefix(9)) }
    }
}

public enum HomebrewUpdates {
    public static var brewPath: String? { ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"].first { FileManager.default.isExecutableFile(atPath: $0) } }

    /// Parses `brew outdated --json=v2`.
    public static func parse(_ json: Data) -> [AvailableUpdate] {
        guard let root = try? JSONSerialization.jsonObject(with: json) as? [String: Any] else { return [] }
        func entries(_ key: String, _ source: AvailableUpdate.Source) -> [AvailableUpdate] {
            (root[key] as? [[String: Any]] ?? []).compactMap { entry in
                guard let name = entry["name"] as? String else { return nil }
                let installed = (entry["installed_versions"] as? [String])?.last ?? ""
                let current = entry["current_version"] as? String ?? ""
                return AvailableUpdate(name: name, installedVersion: installed, latestVersion: current, source: source,
                                       pinned: entry["pinned"] as? Bool ?? false)
            }
        }
        return entries("casks", .homebrewCask) + entries("formulae", .homebrewFormula)
    }

    public static func outdated() async -> [AvailableUpdate]? {
        guard let brew = brewPath,
              let result = try? await ProcessRunner.run(brew, ["outdated", "--json=v2"], timeout: 180) else { return nil }
        return parse(Data(result.stdout.utf8))
    }

    /// Upgrades one package (or everything when `name` is nil). Long-running.
    public static func upgrade(_ update: AvailableUpdate?, log: OperationLog = .shared) async -> ProcessResult? {
        guard let brew = brewPath else { return nil }
        var args = ["upgrade"]
        if let update = update {
            if update.source == .homebrewCask { args.append("--cask") }
            args.append(update.name)
        }
        let result = try? await ProcessRunner.run(brew, args, timeout: 3600)
        log.record(result?.succeeded == true ? "brew-upgrade" : "brew-upgrade-failed", update?.name ?? "all")
        return result
    }
}

/// Apps that update themselves with the Sparkle framework publish an "appcast" feed. Checking it is a network request,
/// so it only happens when the user presses "Check for Updates".
public enum SparkleUpdates {
    public struct Candidate: Sendable {
        public let app: InstalledApp
        public let feed: URL
    }

    public static func candidates(_ apps: [InstalledApp]) -> [Candidate] {
        apps.compactMap { app in
            guard let info = NSDictionary(contentsOf: app.url.appendingPathComponent("Contents/Info.plist")),
                  let feed = (info["SUFeedURL"] as? String).flatMap(URL.init(string:)),
                  feed.scheme == "https" else { return nil }
            return Candidate(app: app, feed: feed)
        }
    }

    /// Highest version in an appcast feed.
    public static func latestVersion(inAppcast data: Data) -> String? {
        let parser = AppcastParser()
        let xml = XMLParser(data: data)
        xml.delegate = parser
        xml.parse()
        return parser.versions.max { VersionCompare.compare($0, $1) == .orderedAscending }
    }

    public static func check(_ candidates: [Candidate]) async -> [AvailableUpdate] {
        await withTaskGroup(of: AvailableUpdate?.self) { group in
            for candidate in candidates {
                group.addTask {
                    var request = URLRequest(url: candidate.feed, timeoutInterval: 20)
                    request.setValue("MacCare-UpdateCheck", forHTTPHeaderField: "User-Agent")
                    guard let (data, _) = try? await URLSession.shared.data(for: request),
                          let latest = latestVersion(inAppcast: data),
                          VersionCompare.isNewer(latest, than: candidate.app.version) else { return nil }
                    return AvailableUpdate(name: candidate.app.name, installedVersion: candidate.app.version,
                                           latestVersion: latest, source: .sparkle, appURL: candidate.app.url)
                }
            }
            var result: [AvailableUpdate] = []
            for await update in group { if let u = update { result.append(u) } }
            return result.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        }
    }
}

/// Reads each `<item>`'s marketing version. Items on a non-default channel (e.g. beta) and delta enclosures are ignored.
final class AppcastParser: NSObject, XMLParserDelegate {
    var versions: [String] = []
    private var text = ""
    private var inItem = false
    private var inDeltas = false
    private var itemVersion: String?
    private var itemChannel: String?

    func parser(_ parser: XMLParser, didStartElement element: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
        text = ""
        switch element {
        case "item":
            inItem = true
            itemVersion = nil
            itemChannel = nil
        case "sparkle:deltas":
            inDeltas = true
        case "enclosure" where inItem && !inDeltas:
            if itemVersion == nil, let v = attributes["sparkle:shortVersionString"] { itemVersion = v }
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }

    func parser(_ parser: XMLParser, didEndElement element: String, namespaceURI: String?, qualifiedName: String?) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch element {
        case "sparkle:shortVersionString" where inItem && !value.isEmpty:
            itemVersion = value
        case "sparkle:channel" where inItem:
            itemChannel = value
        case "sparkle:deltas":
            inDeltas = false
        case "item":
            if let v = itemVersion, itemChannel == nil || itemChannel == "" || itemChannel == "stable" { versions.append(v) }
            inItem = false
        default:
            break
        }
        text = ""
    }
}

/// App Store updates via the optional `mas` command-line tool (brew install mas).
public enum AppStoreUpdates {
    public static var masPath: String? { ToolLocator.find("mas") }

    /// Parses `mas outdated` lines: "497799835 Xcode (15.0 -> 15.1)".
    public static func parse(_ output: String) -> [AvailableUpdate] {
        output.split(separator: "\n").compactMap { line in
            let text = String(line)
            guard let open = text.lastIndex(of: "("), let close = text.lastIndex(of: ")"), open < close else { return nil }
            let versions = text[text.index(after: open)..<close].components(separatedBy: " -> ")
            guard versions.count == 2 else { return nil }
            let head = text[..<open].trimmingCharacters(in: .whitespaces)
            let name = head.split(separator: " ", maxSplits: 1).dropFirst().first.map(String.init) ?? head
            return AvailableUpdate(name: name, installedVersion: versions[0], latestVersion: versions[1], source: .appStore)
        }
    }

    public static func outdated() async -> [AvailableUpdate]? {
        guard let mas = masPath, let result = try? await ProcessRunner.run(mas, ["outdated"], timeout: 120) else { return nil }
        return parse(result.stdout)
    }

    public static let updatesPageURL = URL(string: "macappstore://showUpdatesPage")!
}
