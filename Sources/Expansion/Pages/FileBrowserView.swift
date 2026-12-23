import Darwin
import Sandbox
import SwiftUI
import UIKit

struct ExplorerEntry: Identifiable, Sendable {
    let id = UUID()
    let name: String
    let path: String
    let isDir: Bool
    let isLink: Bool
    let size: UInt64
    let modeString: String
    let mtime: Double
    let readable: Bool
    var appName: String?

    init?(_ dict: [AnyHashable: Any]) {
        guard let name = dict["name"] as? String, let path = dict["path"] as? String else {
            return nil
        }
        self.name = name
        self.path = path
        let isDir = (dict["isDir"] as? Bool) ?? false
        let linkIsDir = (dict["linkIsDir"] as? Bool) ?? false
        self.isDir = isDir || linkIsDir
        self.isLink = (dict["isLink"] as? Bool) ?? false
        self.size = (dict["size"] as? NSNumber)?.uint64Value ?? 0
        self.modeString = (dict["modeString"] as? String) ?? "?????????"
        self.mtime = (dict["mtime"] as? NSNumber)?.doubleValue ?? 0
        self.readable = (dict["readable"] as? Bool) ?? false
    }
}

final class SandboxSession: @unchecked Sendable {
    static let shared = SandboxSession()

    struct GrantResult: Sendable {
        let ok: Bool
        let connectError: String?
    }

    private let lock = NSLock()
    private var hotd0gConnected = false

    func grant(_ target: String) -> GrantResult {
        lock.lock()
        defer { lock.unlock() }
        let result = grantHotd0g(target)
        return GrantResult(ok: result.ok, connectError: result.connectError)
    }

    private func grantHotd0g(_ target: String) -> (ok: Bool, connectError: String?) {
        if !hotd0gConnected {
            let result = hd_connect() ?? [:]
            hotd0gConnected = (result["ok"] as? Bool) ?? false
            if !hotd0gConnected {
                let text = result["error"] as? String ?? "cannot connect to VoiceShortcuts"
                return (false, "hotd0g: \(text)")
            }
        }

        // PhotosFileProvider traversal reaches Containers, Media, Library and the
        // mobile home itself.
        let photos = hd_photos_grant(target) ?? [:]
        if (photos["ok"] as? Bool) ?? false { return (true, nil) }

        let plain = hd_grant(target) ?? [:]
        if (plain["ok"] as? Bool) ?? false { return (true, nil) }

        // LocalStorage fid=<inode> route as a last fallback.
        let fid = hd_fid_grant(target) ?? [:]
        if (fid["ok"] as? Bool) ?? false { return (true, nil) }

        return (false, nil)
    }
}

struct LoadOutcome: Sendable {
    let granted: Bool
    let entries: [ExplorerEntry]
    let message: String
}

@MainActor
final class FileExplorerModel: ObservableObject {
    static let containerRoot = "/private/var/mobile/Containers"
    static let mediaRoot = "/private/var/mobile/Media"
    static let homeRoot = "/private/var/mobile"

    @Published var path: String = "/private/var/mobile/Containers/Data/Application"
    @Published var pathField: String = "/private/var/mobile/Containers/Data/Application"
    @Published var entries: [ExplorerEntry] = []
    @Published var message: String = ""
    @Published var loading = false
    @Published var preview: Preview?
    @Published var editor: EditorTarget?
    private var nameTask: Task<Void, Never>?

    struct Preview: Identifiable {
        let id = UUID()
        let name: String
        let path: String
        let text: String?
        let hex: String
        let size: UInt64
    }

    struct EditorTarget: Identifiable {
        let id = UUID()
        let name: String
        let path: String
        let text: String
    }

    var canGoUp: Bool {
        path != "/" && path != Self.containerRoot
    }

    func navigate(to newPath: String) {
        let clean = Self.normalize(newPath)
        guard !clean.isEmpty else { return }
        loading = true
        preview = nil
        message = ""
        nameTask?.cancel()
        nameTask = nil
        Task.detached(priority: .userInitiated) { [weak self] in
            let outcome = Self.loadEntries(clean)
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.loading = false
                guard outcome.granted else {
                    self.message = outcome.message
                    return
                }
                self.path = clean
                self.pathField = clean
                self.entries = outcome.entries
                self.message = outcome.message
                self.startResolvingNames(for: outcome.entries)
            }
        }
    }

    private func startResolvingNames(for entries: [ExplorerEntry]) {
        nameTask?.cancel()
        let targets = entries.filter { $0.isDir && Self.isContainerFolder($0.path) }
        guard !targets.isEmpty else {
            nameTask = nil
            return
        }
        nameTask = Task.detached(priority: .utility) { [weak self] in
            for entry in targets {
                if Task.isCancelled { return }
                let info = sandbox_app_info(entry.path) ?? [:]
                let name = info["name"] as? String ?? ""
                if name.isEmpty { continue }
                if Task.isCancelled { return }
                await MainActor.run { [weak self] in
                    guard let self else { return }
                    guard let index = self.entries.firstIndex(where: { $0.id == entry.id }) else { return }
                    var updated = self.entries
                    updated[index].appName = name
                    self.entries = updated
                }
            }
        }
    }

    nonisolated static func isContainerFolder(_ path: String) -> Bool {
        let roots = [
            "/private/var/mobile/Containers/Data/Application/",
            "/private/var/mobile/Containers/Data/PluginKitPlugin/",
            "/private/var/mobile/Containers/Shared/AppGroup/",
        ]
        for root in roots where path.hasPrefix(root) {
            let rest = path.dropFirst(root.count)
            return !rest.isEmpty && !rest.contains("/")
        }
        return false
    }

    nonisolated static func loadEntries(_ target: String) -> LoadOutcome {
        let grant = SandboxSession.shared.grant(target)
        guard grant.ok else {
            if let error = grant.connectError, !error.isEmpty {
                return LoadOutcome(granted: false, entries: [], message: error)
            }
            return LoadOutcome(
                granted: false, entries: [],
                message: "Access denied for \(target).")
        }
        let result = hd_list(target) ?? [:]
        let dicts = (result["entries"] as? [[AnyHashable: Any]]) ?? []
        let parsed = dicts.compactMap(ExplorerEntry.init)
        var text = ""
        let ok = (result["ok"] as? Bool) ?? false
        if !ok {
            let errnoValue = (result["errnoValue"] as? NSNumber)?.intValue ?? 0
            text = "Cannot list this folder (errno \(errnoValue))."
        } else if parsed.isEmpty {
            text = "Folder is empty."
        }
        return LoadOutcome(granted: true, entries: parsed, message: text)
    }

    func refresh() {
        navigate(to: path)
    }

    func goUp() {
        let parent = (path as NSString).deletingLastPathComponent
        guard parent != path, !parent.isEmpty else { return }
        navigate(to: parent.isEmpty ? "/" : parent)
    }

    func open(_ entry: ExplorerEntry) {
        if entry.isDir {
            navigate(to: entry.path)
        } else {
            openExternally(entry)
        }
    }

    func openInQuickLook(_ entry: ExplorerEntry) {
        openExternally(entry, quickLookOnly: true)
    }

    private func openExternally(_ entry: ExplorerEntry, quickLookOnly: Bool = false) {
        message = ""
        Task.detached(priority: .userInitiated) { [weak self] in
            let base = FileManager.default.temporaryDirectory.appendingPathComponent("OpenIn", isDirectory: true)
            let dir = base.appendingPathComponent(UUID().uuidString, isDirectory: true)
            do {
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            } catch {
                await MainActor.run { [weak self] in
                    self?.message = "Cannot open \(entry.name)."
                }
                return
            }
            let dest = dir.appendingPathComponent(entry.name)
            guard FileManager.default.createFile(atPath: dest.path, contents: nil) else {
                await MainActor.run { [weak self] in
                    self?.message = "Cannot open \(entry.name)."
                }
                return
            }
            var errorText: String?
            do {
                let handle = try FileHandle(forWritingTo: dest)
                defer { try? handle.close() }
                var offset: UInt64 = 0
                let chunk: UInt64 = 4 * 1024 * 1024
                while true {
                    let result = hd_read(entry.path, offset, chunk) ?? [:]
                    guard (result["ok"] as? Bool) ?? false else {
                        let errnoValue = (result["errnoValue"] as? NSNumber)?.intValue ?? 0
                        errorText = "Cannot open \(entry.name) (errno \(errnoValue))."
                        break
                    }
                    let data = (result["data"] as? Data) ?? Data()
                    let size = (result["size"] as? NSNumber)?.uint64Value ?? 0
                    if data.isEmpty { break }
                    try handle.write(contentsOf: data)
                    offset += UInt64(data.count)
                    if offset >= size { break }
                }
            } catch {
                errorText = "Cannot open \(entry.name)."
            }
            if let errorText {
                try? FileManager.default.removeItem(at: dir)
                await MainActor.run { [weak self] in
                    self?.message = errorText
                }
                return
            }
            await MainActor.run { [weak self] in
                guard let self else { return }
                if quickLookOnly {
                    if !DocumentOpener.shared.presentQuickLook(url: dest) {
                        self.message = "Cannot preview \(entry.name)."
                    }
                } else {
                    DocumentOpener.shared.present(url: dest)
                }
            }
        }
    }

    func createFile(named name: String) {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, !clean.contains("/") else {
            message = "Enter a valid name without /."
            return
        }
        guard grant(path) else { return }
        let result = hd_make_file(Self.join(path, clean)) ?? [:]
        finish(result, fallback: "Cannot create \(clean)")
    }

    func createFolder(named name: String) {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, !clean.contains("/") else {
            message = "Enter a valid name without /."
            return
        }
        guard grant(path) else { return }
        let result = hd_make_dir(Self.join(path, clean)) ?? [:]
        finish(result, fallback: "Cannot create \(clean)")
    }

    func rename(_ entry: ExplorerEntry, to newName: String) {
        let clean = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, !clean.contains("/") else {
            message = "Enter a valid name without /."
            return
        }
        guard clean != entry.name else { return }
        let dir = Self.parent(entry.path)
        guard grant(dir) else { return }
        move(entry, to: Self.join(dir, clean), fallback: "Cannot rename \(entry.name)")
    }

    func move(_ entry: ExplorerEntry, toDirectory dir: String) {
        let cleanDir = Self.normalize(dir)
        guard !cleanDir.isEmpty else {
            message = "Enter a folder path."
            return
        }
        let dest = Self.join(cleanDir, entry.name)
        guard dest != entry.path else { return }
        guard grant(cleanDir) else { return }
        move(entry, to: dest, fallback: "Cannot move \(entry.name)")
    }

    private func move(_ entry: ExplorerEntry, to dest: String, fallback: String) {
        if (hd_status(dest)?["exists"] as? Bool) ?? false {
            message = "\(dest) already exists."
            return
        }
        let result = hd_rename(entry.path, dest) ?? [:]
        finish(result, fallback: fallback)
    }

    func delete(_ entry: ExplorerEntry) {
        guard grant(Self.parent(entry.path)) else { return }
        _ = grant(entry.path)
        let result = hd_remove(entry.path) ?? [:]
        finish(result, fallback: "Cannot delete \(entry.name)")
    }

    func loadEditor(_ entry: ExplorerEntry) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let result = hd_read(entry.path, 0, 2 * 1024 * 1024) ?? [:]
            guard (result["ok"] as? Bool) ?? false else {
                let errnoValue = (result["errnoValue"] as? NSNumber)?.intValue ?? 0
                self.message = "Cannot read \(entry.name) (errno \(errnoValue))."
                return
            }
            let data = (result["data"] as? Data) ?? Data()
            guard let text = String(data: data, encoding: .utf8) else {
                self.message = "\(entry.name) is not a UTF-8 text file."
                return
            }
            self.editor = EditorTarget(name: entry.name, path: entry.path, text: text)
        }
    }

    func saveText(path targetPath: String, text: String) {
        guard grant(Self.parent(targetPath)) else { return }
        _ = grant(targetPath)
        let result = hd_write_file(targetPath, Data(text.utf8)) ?? [:]
        finish(result, fallback: "Cannot save \(targetPath)")
    }

    private func finish(_ result: [AnyHashable: Any], fallback: String) {
        if (result["ok"] as? Bool) ?? false {
            refresh()
            message = ""
        } else {
            let errnoValue = (result["errnoValue"] as? NSNumber)?.intValue ?? 0
            message = "\(fallback) (errno \(errnoValue))."
        }
    }

    static func parent(_ target: String) -> String {
        let parent = (target as NSString).deletingLastPathComponent
        return parent.isEmpty ? "/" : parent
    }

    static func join(_ dir: String, _ name: String) -> String {
        dir == "/" ? "/" + name : dir + "/" + name
    }

    private func grant(_ target: String) -> Bool {
        let result = SandboxSession.shared.grant(target)
        if result.ok { return true }
        if let error = result.connectError, !error.isEmpty {
            message = error
        } else {
            message = "Access denied for \(target)."
        }
        return false
    }

    func loadPreview(_ entry: ExplorerEntry) {
        preview = nil
        let maxBytes: UInt64 = 256 * 1024
        DispatchQueue.main.async { [weak self] in
            let result = hd_read(entry.path, 0, maxBytes) ?? [:]
            let data = (result["data"] as? Data) ?? Data()
            let size = (result["size"] as? NSNumber)?.uint64Value ?? 0
            guard (result["ok"] as? Bool) ?? false else {
                let errnoValue = (result["errnoValue"] as? NSNumber)?.intValue ?? 0
                self?.message = "Cannot read \(entry.name) (errno \(errnoValue))."
                return
            }
            var text: String? = nil
            if !data.isEmpty, data.count <= 64 * 1024,
                let string = String(data: data, encoding: .utf8)
            {
                text = string
            }
            self?.preview = Preview(
                name: entry.name, path: entry.path, text: text,
                hex: Self.hexDump(data), size: size)
        }
    }

    private static func hexDump(_ data: Data) -> String {
        let limit = min(data.count, 4096)
        var lines: [String] = []
        var offset = 0
        while offset < limit {
            let end = min(offset + 16, limit)
            let chunk = data[offset..<end]
            let hex = chunk.map { String(format: "%02x", $0) }.joined(separator: " ")
            let ascii = chunk.map { byte -> String in
                (byte >= 0x20 && byte < 0x7f) ? String(UnicodeScalar(byte)) : "."
            }.joined()
            let paddedHex = hex.padding(toLength: 47, withPad: " ", startingAt: 0)
            lines.append(String(format: "%08x  %@  %@", offset, paddedHex, ascii))
            offset = end
        }
        return lines.joined(separator: "\n")
    }

    static func normalize(_ raw: String) -> String {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return "" }
        if value == "/var" { return "/private/var" }
        if value.hasPrefix("/var/") { value = "/private" + value }
        while value.count > 1 && value.hasSuffix("/") { value.removeLast() }
        return value
    }
}

struct FileBrowserView: View {
    @StateObject private var model = FileExplorerModel()
    @State private var modal: Modal?
    @State private var promptText = ""

    struct TextPrompt {
        let title: String
        let message: String?
        let placeholder: String
        let text: String
        let confirm: String
        let action: (String) -> Void
    }

    enum Modal: Identifiable {
        case text(TextPrompt)
        case delete(ExplorerEntry)

        var id: String {
            switch self {
            case .text(let prompt): return "text-\(prompt.title)"
            case .delete(let entry): return "delete-\(entry.id.uuidString)"
            }
        }
    }

    private let shortcuts: [(String, String)] = [
        ("App Data", "/private/var/mobile/Containers/Data/Application"),
        ("App Groups", "/private/var/mobile/Containers/Shared/AppGroup"),
        ("Media", "/private/var/mobile/Media"),
        ("Home", "/private/var/mobile"),
        ("Library", "/private/var/mobile/Library"),
    ]

    var body: some View {
        VStack(spacing: 0) {
            header
            List {
                if !model.message.isEmpty {
                    Section {
                        Text(model.message)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                Section {
                    ForEach(model.entries) { entry in
                        Button {
                            model.open(entry)
                        } label: {
                            row(entry)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            if !entry.isDir {
                                Button {
                                    model.openInQuickLook(entry)
                                } label: {
                                    Label("Open", systemImage: "eye")
                                }
                                Button {
                                    model.loadEditor(entry)
                                } label: {
                                    Label("Edit", systemImage: "pencil")
                                }
                            }
                            Button {
                                ask(TextPrompt(title: "Rename", message: "New name for \(entry.name).", placeholder: "Name", text: entry.name, confirm: "Rename") { model.rename(entry, to: $0) })
                            } label: {
                                Label("Rename", systemImage: "text.cursor")
                            }
                            Button {
                                ask(TextPrompt(title: "Move", message: "Folder path for \(entry.name).", placeholder: "/path", text: model.path, confirm: "Move") { model.move(entry, toDirectory: $0) })
                            } label: {
                                Label("Move", systemImage: "folder")
                            }
                            Button(role: .destructive) {
                                modal = .delete(entry)
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .contentMargins(.top, 0, for: .scrollContent)
            .overlay {
                if model.loading {
                    ProgressView()
                }
            }
        }
        .navigationTitle("File Explorer")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    model.goUp()
                } label: {
                    Image(systemName: "chevron.up")
                }.disabled(!model.canGoUp)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        ask(TextPrompt(title: "New File", message: "Name for the new file.", placeholder: "file.txt", text: "", confirm: "Create") { model.createFile(named: $0) })
                    } label: {
                        Label("New File", systemImage: "doc.badge.plus")
                    }
                    Button {
                        ask(TextPrompt(title: "New Folder", message: "Name for the new folder.", placeholder: "Folder", text: "", confirm: "Create") { model.createFolder(named: $0) })
                    } label: {
                        Label("New Folder", systemImage: "folder.badge.plus")
                    }
                } label: {
                    Image(systemName: "plus")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    model.refresh()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
            }
        }
        .sheet(item: $model.preview) { preview in
            PreviewSheet(preview: preview) { text in
                model.saveText(path: preview.path, text: text)
            }
        }
        .sheet(item: $model.editor) { target in
            EditorSheet(target: target) { text in
                model.saveText(path: target.path, text: text)
            }
        }
        .alert(modalTitle, isPresented: modalShown) {
            switch modal {
            case .text(let prompt):
                TextField(prompt.placeholder, text: $promptText)
                Button("Cancel", role: .cancel) {}
                Button(prompt.confirm) { prompt.action(promptText) }
            case .delete:
                Button("Cancel", role: .cancel) {}
                Button("Delete", role: .destructive) {
                    if case .delete(let entry) = modal {
                        model.delete(entry)
                    }
                }
            case .none:
                Button("OK", role: .cancel) {}
            }
        } message: {
            if let text = modalMessage {
                Text(text)
            }
        }
        .onAppear {
            if model.entries.isEmpty {
                model.navigate(to: model.path)
            }
        }
    }

    private var header: some View {
        VStack(spacing: 8) {
            HStack {
                TextField("Path", text: $model.pathField)
                    .font(.system(.footnote, design: .rounded))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onSubmit {
                        model.navigate(to: model.pathField)
                    }
                Button {
                    model.navigate(to: model.pathField)
                } label: {
                    Image(systemName: "chevron.right")
                }
                .font(.footnote.weight(.semibold))
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(shortcuts, id: \.0) { title, target in
                        Button(title) {
                            model.navigate(to: target)
                        }
                        .font(.caption)
                        .buttonStyle(.bordered)
                    }
                }
            }
            HStack {
                Text("\(model.entries.count) items")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal)
        .padding(.top, 8)
        .padding(.bottom, 4)
    }

    private var modalTitle: String {
        switch modal {
        case .text(let prompt): return prompt.title
        case .delete(let entry): return "Delete \(entry.name)?"
        case .none: return ""
        }
    }

    private var modalMessage: String? {
        switch modal {
        case .text(let prompt): return prompt.message
        case .delete(let entry):
            return entry.isDir
                ? "This deletes the folder and all its contents."
                : "This cannot be undone."
        case .none: return nil
        }
    }

    private var modalShown: Binding<Bool> {
        Binding(
            get: { modal != nil },
            set: { if !$0 { modal = nil } }
        )
    }

    private func ask(_ prompt: TextPrompt) {
        promptText = prompt.text
        modal = .text(prompt)
    }

    private func row(_ entry: ExplorerEntry) -> some View {
        HStack(spacing: 10) {
            Image(systemName: iconName(for: entry))
                .foregroundStyle(entry.isDir ? Color.accentColor : Color.secondary)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.name)
                    .lineLimit(1)
                    .foregroundStyle(entry.readable ? .primary : .secondary)
                HStack(spacing: 6) {
                    Text(entry.modeString)
                    if !entry.isDir {
                        Text(ByteCountFormatter.string(fromByteCount: Int64(entry.size), countStyle: .file))
                    }
                    if entry.isLink {
                        Text("link")
                    }
                    Spacer(minLength: 6)
                    if let appName = entry.appName {
                        Text(appName)
                            .lineLimit(1)
                    }
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if entry.isDir {
                Image(systemName: "chevron.right")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .contentShape(Rectangle())
    }

    private func iconName(for entry: ExplorerEntry) -> String {
        if entry.isLink { return "arrow.up.right.square" }
        if entry.isDir { return "folder.fill" }
        return "doc"
    }
}

final class DocumentOpener: NSObject, UIDocumentInteractionControllerDelegate, @unchecked Sendable {
    static let shared = DocumentOpener()

    private var interaction: UIDocumentInteractionController?
    private weak var host: UIViewController?

    private override init() {
        super.init()
    }

    @MainActor
    func present(url: URL) {
        guard let host = Self.topViewController() else { return }
        let controller = UIDocumentInteractionController(url: url)
        controller.delegate = self
        interaction = controller
        self.host = host
        if !controller.presentOpenInMenu(from: host.view.bounds, in: host.view, animated: true) {
            if !controller.presentPreview(animated: true) {
                interaction = nil
                self.host = nil
            }
        }
    }

    @MainActor
    func presentQuickLook(url: URL) -> Bool {
        guard let host = Self.topViewController() else { return false }
        let controller = UIDocumentInteractionController(url: url)
        controller.delegate = self
        interaction = controller
        self.host = host
        if controller.presentPreview(animated: true) {
            return true
        }
        interaction = nil
        self.host = nil
        return false
    }

    nonisolated func documentInteractionControllerViewControllerForPreview(_ controller: UIDocumentInteractionController) -> UIViewController {
        MainActor.assumeIsolated {
            host ?? Self.topViewController() ?? UIViewController()
        }
    }

    nonisolated func documentInteractionControllerViewForPreview(_ controller: UIDocumentInteractionController) -> UIView? {
        MainActor.assumeIsolated {
            (host ?? Self.topViewController())?.view
        }
    }

    nonisolated func documentInteractionControllerRectForPreview(_ controller: UIDocumentInteractionController) -> CGRect {
        MainActor.assumeIsolated {
            (host ?? Self.topViewController())?.view.bounds ?? .zero
        }
    }

    nonisolated func documentInteractionControllerDidEndPreview(_ controller: UIDocumentInteractionController) {
        MainActor.assumeIsolated {
            interaction = nil
            host = nil
        }
    }

    nonisolated func documentInteractionControllerDidDismissOpenInMenu(_ controller: UIDocumentInteractionController) {
        MainActor.assumeIsolated {
            interaction = nil
            host = nil
        }
    }

    nonisolated func documentInteractionControllerDidDismissOptionsMenu(_ controller: UIDocumentInteractionController) {
        MainActor.assumeIsolated {
            interaction = nil
            host = nil
        }
    }

    @MainActor
    private static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        guard let window = scene?.windows.first(where: { $0.isKeyWindow }) ?? scene?.windows.first else {
            return nil
        }
        var top = window.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        return top
    }
}

struct PreviewSheet: View {
    let preview: FileExplorerModel.Preview
    let onSave: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var editing = false
    @State private var editText = ""

    var body: some View {
        NavigationStack {
            Group {
                if editing {
                    TextEditor(text: $editText)
                        .font(.system(.footnote, design: .monospaced))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(.horizontal, 4)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(preview.path)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                            Text(ByteCountFormatter.string(fromByteCount: Int64(preview.size), countStyle: .file))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            if let text = preview.text {
                                Text(text)
                                    .font(.system(.footnote, design: .monospaced))
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            } else {
                                Text(preview.hex)
                                    .font(.system(size: 10, design: .monospaced))
                                    .textSelection(.enabled)
                            }
                        }
                        .padding()
                    }
                }
            }
            .navigationTitle(preview.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(editing ? "Cancel" : "Done") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if editing {
                        Button("Save") {
                            onSave(editText)
                            dismiss()
                        }
                    } else if preview.text != nil {
                        Button("Edit") {
                            editText = preview.text ?? ""
                            editing = true
                        }
                    }
                }
            }
        }
    }
}

struct EditorSheet: View {
    let target: FileExplorerModel.EditorTarget
    let onSave: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text: String

    init(target: FileExplorerModel.EditorTarget, onSave: @escaping (String) -> Void) {
        self.target = target
        self.onSave = onSave
        _text = State(initialValue: target.text)
    }

    var body: some View {
        NavigationStack {
            TextEditor(text: $text)
                .font(.system(.footnote, design: .monospaced))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(.horizontal, 4)
                .navigationTitle(target.name)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Cancel") { dismiss() }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Save") {
                            onSave(text)
                            dismiss()
                        }
                    }
                }
        }
    }
}
