import AppIntents
import Foundation

struct OpenExpansionIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Expansion"
    static let description = IntentDescription("Opens the Expansion app.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        return .result()
    }
}

enum FileCategory: String, AppEnum {
    case appData
    case appGroups
    case media
    case library

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "File Category")
    static let caseDisplayRepresentations: [FileCategory: DisplayRepresentation] = [
        .appData: "App Data",
        .appGroups: "App Groups",
        .media: "Media",
        .library: "Library",
    ]

    var rootPath: String {
        switch self {
        case .appData: return "/private/var/mobile/Containers/Data/Application"
        case .appGroups: return "/private/var/mobile/Containers/Shared/AppGroup"
        case .media: return "/private/var/mobile/Media"
        case .library: return "/private/var/mobile/Library"
        }
    }
}

struct ListFilesIntent: AppIntent {
    static let title: LocalizedStringResource = "List Files in Category"
    static let description = IntentDescription(
        "Lists files and folders in one of the app's file categories.")

    @Parameter(title: "Category", default: .appData)
    var category: FileCategory

    init() {}

    init(category: FileCategory) {
        self.category = category
    }

    func perform() async throws -> some IntentResult & ReturnsValue<[String]> {
        let root = category.rootPath
        let outcome = await Task.detached(priority: .userInitiated) {
            FileExplorerModel.loadEntries(root)
        }.value
        guard outcome.granted, outcome.entries.isEmpty == false || outcome.message.isEmpty else {
            return .result(value: [outcome.message])
        }
        let lines = outcome.entries.map { entry in
            entry.isDir ? "Folder: \(entry.name)" : "File: \(entry.name)"
        }
        return .result(value: lines)
    }
}

struct ListSFSymbolsIntent: AppIntent {
    static let title: LocalizedStringResource = "List SF Symbols"
    static let description = IntentDescription(
        "Lists SF Symbol names on this device. Returns at most the given limit (50 by default, 500 at most).")

    @Parameter(title: "Limit", default: 50)
    var limit: Int

    init() {}

    init(limit: Int) {
        self.limit = limit
    }

    func perform() async throws -> some IntentResult & ReturnsValue<[String]> {
        let count = min(max(limit, 1), 500)
        let names = await Task.detached(priority: .userInitiated) {
            Array(SymbolNameLoader.allNames().prefix(count))
        }.value
        return .result(value: names)
    }
}

struct SearchSFSymbolsIntent: AppIntent {
    static let title: LocalizedStringResource = "Search SF Symbols"
    static let description = IntentDescription(
        "Finds SF Symbols whose names contain the search text. Returns at most the given limit (50 by default, 500 at most).")

    @Parameter(title: "Query")
    var query: String

    @Parameter(title: "Limit", default: 50)
    var limit: Int

    init() {}

    init(query: String, limit: Int = 50) {
        self.query = query
        self.limit = limit
    }

    func perform() async throws -> some IntentResult & ReturnsValue<[String]> {
        let search = query
        let count = min(max(limit, 1), 500)
        let names = await Task.detached(priority: .userInitiated) {
            let tokens = search.split(whereSeparator: \.isWhitespace).map(String.init)
            let all = SymbolNameLoader.allNames()
            let matches: [String]
            if tokens.isEmpty {
                matches = all
            } else {
                matches = all.filter { name in
                    tokens.allSatisfy { name.localizedCaseInsensitiveContains($0) }
                }
            }
            return Array(matches.prefix(count))
        }.value
        return .result(value: names)
    }
}

struct ExpansionShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: OpenExpansionIntent(),
            phrases: ["Open \(.applicationName)"],
            shortTitle: "Open Expansion",
            systemImageName: "wrench.and.screwdriver"
        )
    }
}
