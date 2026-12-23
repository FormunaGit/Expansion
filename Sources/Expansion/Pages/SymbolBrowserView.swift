import SwiftUI
import UIKit

enum SymbolNameLoader {
    static func allNames() -> [String] {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        if let names = namesFromAvailability(version: version), !names.isEmpty {
            return names
        }
        if let names = namesFromSearchIndex(), !names.isEmpty {
            return names
        }
        return []
    }

    private static func namesFromAvailability(version: OperatingSystemVersion) -> [String]? {
        let current = (version.majorVersion, version.minorVersion)
        for path in candidatePaths(file: "name_availability") {
            guard let plist = NSDictionary(contentsOfFile: path) as? [String: Any],
                let symbols = plist["symbols"] as? [String: String]
            else { continue }
            let releases = plist["year_to_release"] as? [String: [String: String]] ?? [:]
            var names: [String] = []
            for (name, year) in symbols {
                if let release = releases[year]?["iOS"] {
                    guard let required = parseVersion(release), required <= current else { continue }
                }
                names.append(name)
            }
            return names.sorted()
        }
        return nil
    }

    private static func namesFromSearchIndex() -> [String]? {
        for path in candidatePaths(file: "symbol_search") {
            guard let plist = NSDictionary(contentsOfFile: path) as? [String: Any] else { continue }
            if let symbols = plist["symbols"] as? [String: Any] {
                return symbols.keys.sorted()
            }
            let keys = plist.keys.filter { $0.contains(".") && !$0.contains(" ") }
            if !keys.isEmpty {
                return keys.sorted()
            }
        }
        return nil
    }

    private static func candidatePaths(file: String) -> [String] {
        var roots: [String] = []
        if let bundle = Bundle(identifier: "com.apple.CoreGlyphs") {
            roots.append(bundle.bundlePath)
        }
        if let framework = Bundle(identifier: "com.apple.SFSymbolsFramework"),
            let inner = framework.path(forResource: "CoreGlyphs", ofType: "bundle")
        {
            roots.append(inner)
        }
        roots.append("/System/Library/PrivateFrameworks/CoreGlyphs.framework/CoreGlyphs.bundle")
        roots.append("/System/Library/CoreServices/CoreGlyphs.bundle")

        var paths: [String] = []
        for root in roots {
            paths.append("\(root)/\(file).plist")
            paths.append("\(root)/Contents/Resources/\(file).plist")
            paths.append("\(root)/Resources/\(file).plist")
        }
        return paths
    }

    private static func parseVersion(_ text: String) -> (Int, Int)? {
        let parts = text.split(separator: ".").compactMap { Int($0) }
        guard let major = parts.first else { return nil }
        return (major, parts.count > 1 ? parts[1] : 0)
    }
}

@MainActor
final class SymbolCatalog: ObservableObject {
    @Published var symbols: [String] = []
    @Published var loading = false
    @Published var error: String?

    func load() {
        guard !loading, symbols.isEmpty else { return }
        loading = true
        error = nil
        Task.detached(priority: .userInitiated) { [weak self] in
            let names = SymbolNameLoader.allNames()
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.symbols = names
                self.loading = false
                if names.isEmpty {
                    self.error = "Cannot read the SF Symbol list from this system."
                }
            }
        }
    }
}

enum SymbolRendering: String, CaseIterable, Identifiable {
    case monochrome
    case hierarchical
    case multicolor

    var id: String { rawValue }

    var title: String {
        switch self {
        case .monochrome: return "Monochrome"
        case .hierarchical: return "Duochrome"
        case .multicolor: return "Color"
        }
    }

    var mode: SymbolRenderingMode {
        switch self {
        case .monochrome: return .monochrome
        case .hierarchical: return .hierarchical
        case .multicolor: return .multicolor
        }
    }

    // symbols without multicolor variant are monochrome so tint them in Color mode instead of leaving them white
    var tint: Color {
        self == .multicolor ? Color.accentColor : Color.primary
    }
}

struct SymbolSelection: Identifiable {
    let name: String
    var id: String { name }
}

struct SymbolBrowserView: View {
    @StateObject private var catalog = SymbolCatalog()
    @State private var query = ""
    @State private var selection: SymbolSelection?
    @AppStorage("symbolBrowserShowAsList") private var showAsList = false
    @AppStorage("symbolBrowserRendering") private var rendering: SymbolRendering = .monochrome

    private let columns = [GridItem(.adaptive(minimum: 88), spacing: 10)]

    private var filtered: [String] {
        let tokens = query.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !tokens.isEmpty else { return catalog.symbols }
        return catalog.symbols.filter { name in
            tokens.allSatisfy { name.localizedCaseInsensitiveContains($0) }
        }
    }

    var body: some View {
        Group {
            if catalog.loading && catalog.symbols.isEmpty {
                ProgressView("Loading SF Symbols…")
            } else if let error = catalog.error {
                ContentUnavailableView {
                    Label("No Symbols", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(error)
                } actions: {
                    Button("Try Again") {
                        catalog.load()
                    }
                }
            } else if filtered.isEmpty {
                ContentUnavailableView.search(text: query)
            } else if showAsList {
                symbolsList
            } else {
                symbolsGrid
            }
        }
        .navigationTitle("SF Symbols")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(
            text: $query,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: "Search symbols"
        )
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("Rendering", selection: $rendering) {
                        ForEach(SymbolRendering.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                } label: {
                    Image(systemName: "paintpalette")
                }
                .accessibilityLabel("Rendering mode")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showAsList.toggle()
                } label: {
                    Image(systemName: showAsList ? "square.grid.2x2" : "list.bullet")
                }
                .accessibilityLabel(showAsList ? "Show as grid" : "Show as list")
            }
        }
        .task {
            catalog.load()
        }
        .sheet(item: $selection) { item in
            SymbolDetailView(name: item.name, rendering: rendering)
        }
    }

    private var symbolsGrid: some View {
        ScrollView {
            Text("\(filtered.count) of \(catalog.symbols.count) symbols")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .padding(.top, 8)
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(filtered, id: \.self) { name in
                    Button {
                        selection = SymbolSelection(name: name)
                    } label: {
                        cell(name)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
    }

    private var symbolsList: some View {
        List {
            Section {
                ForEach(filtered, id: \.self) { name in
                    Button {
                        selection = SymbolSelection(name: name)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: name)
                                .symbolRenderingMode(rendering.mode)
                                .foregroundStyle(rendering.tint)
                                .font(.system(size: 20))
                                .frame(width: 30)
                            Text(name)
                                .font(.system(.footnote))
                                .lineLimit(1)
                                .foregroundStyle(.primary)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                Text("\(filtered.count) of \(catalog.symbols.count) symbols")
            }
        }
        .listStyle(.insetGrouped)
    }

    private func cell(_ name: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: name)
                .symbolRenderingMode(rendering.mode)
                .foregroundStyle(rendering.tint)
                .font(.system(size: 24))
                .frame(height: 32)
            Text(name)
                .font(.system(size: 9))
                .lineLimit(2)
                .minimumScaleFactor(0.7)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .padding(.horizontal, 4)
        .background(
            Color(.secondarySystemBackground), in: .rect(cornerRadius: cornerRad.component))
        .contentShape(Rectangle())
    }
}

struct SymbolDetailView: View {
    let name: String
    let rendering: SymbolRendering
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Image(systemName: name)
                    .symbolRenderingMode(rendering.mode)
                    .foregroundStyle(rendering.tint)
                    .font(.system(size: 96))
                    .frame(maxWidth: .infinity)
                    .frame(height: 200)
                    .background(
                        Color(.secondarySystemBackground),
                        in: .rect(cornerRadius: cornerRad.platter))
                Text(name)
                    .font(.system(.body, design: .monospaced))
                    .multilineTextAlignment(.center)
                    .textSelection(.enabled)
                Spacer()
            }
            .padding()
            .navigationTitle("Symbol")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        UIPasteboard.general.string = name
                        copied = true
                    } label: {
                        Label(copied ? "Copied" : "Copy Name", systemImage: copied ? "checkmark" : "doc.on.doc")
                    }
                }
            }
        }
    }
}
