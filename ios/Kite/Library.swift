import Foundation
import UIKit
import WebKit
import ZIPFoundation

enum Orientation: String, CaseIterable {
    case auto, portrait, landscape

    var title: String {
        switch self {
        case .auto: return "Rotate Freely"
        case .portrait: return "Portrait"
        case .landscape: return "Landscape"
        }
    }
}

/// One HTML app on the shelf. Each app is just a folder in the app's Documents directory, which
/// is also visible in the Files app, so people can add or edit apps there directly.
struct WebApp: Identifiable {
    let id: String
    let name: String
    let folder: URL
    /// Path of the page to open, relative to `folder`. Nil for website apps.
    let entry: String?
    /// Set for apps that are a website rather than local files.
    let remoteURL: URL?
    let avoidNotch: Bool
    let orientation: Orientation
    let icon: UIImage?
    let hasCustomIcon: Bool

    var launchLink: String { "kitelauncher://open/\(id)" }
}

/// Settings Kite keeps inside each app folder as `.kite.json` (hidden in Files).
private struct AppMeta: Codable {
    var id: String
    var url: String?
    var avoidNotch: Bool?
    var orientation: String?
}

enum ImportError: LocalizedError {
    case noPage(String)
    case unsupported(String)
    case badURL(String)

    var errorDescription: String? {
        switch self {
        case .noPage(let name): return "\(name) doesn't have an .html page in it."
        case .unsupported(let name): return "Kite can't open \(name). Use an .html file, a folder, or a .zip."
        case .badURL(let text): return "\"\(text)\" isn't a web address Kite understands."
        }
    }
}

final class Library: ObservableObject {
    static let shared = Library()

    @Published private(set) var apps: [WebApp] = []
    /// Shown as an alert by the launcher, then cleared.
    @Published var message: String?
    /// Short confirmation shown at the bottom of the launcher for a moment.
    @Published private(set) var toast: String?

    let root: URL
    private let fm = FileManager.default

    private static let metaFile = ".kite.json"
    private static let iconFile = ".kite-icon.png"
    private static let samplesKey = "kite.installedSamples.1"

    init() {
        root = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    // MARK: Scanning

    func reload() {
        let folders = ((try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey],
                                                     options: [.skipsHiddenFiles])) ?? [])
            .filter { isDirectory($0) && $0.lastPathComponent != "Inbox" }

        var seenIDs = Set<String>()
        var result: [WebApp] = []

        for folder in folders {
            var meta = loadMeta(folder) ?? AppMeta(id: Self.newID())
            // A folder duplicated in Files would share an id, and with it saved data. Split them.
            if seenIDs.contains(meta.id) || meta.id.isEmpty {
                meta.id = Self.newID()
                saveMeta(meta, in: folder)
            } else if loadMeta(folder) == nil {
                saveMeta(meta, in: folder)
            }
            seenIDs.insert(meta.id)

            let remote = meta.url.flatMap { URL(string: $0) }
            let entry = remote == nil ? findEntry(in: folder) : nil
            if remote == nil && entry == nil { continue }

            let customIcon = folder.appendingPathComponent(Self.iconFile)
            result.append(WebApp(
                id: meta.id,
                name: folder.lastPathComponent,
                folder: folder,
                entry: entry,
                remoteURL: remote,
                avoidNotch: meta.avoidNotch ?? false,
                orientation: Orientation(rawValue: meta.orientation ?? "") ?? .auto,
                icon: loadIcon(folder: folder, entry: entry),
                hasCustomIcon: fm.fileExists(atPath: customIcon.path)
            ))
        }

        result.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        apps = result
    }

    func app(withID id: String) -> WebApp? {
        apps.first { $0.id == id }
    }

    /// Picks the page an app opens on: index.html if there is one, otherwise the only/first page.
    /// Looks one folder down too, since zips often wrap everything in a single folder.
    private func findEntry(in folder: URL, depth: Int = 0) -> String? {
        let items = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey],
                                                  options: [.skipsHiddenFiles])) ?? []
        let pages = items
            .filter { ["html", "htm"].contains($0.pathExtension.lowercased()) && !isDirectory($0) }
            .map { $0.lastPathComponent }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }

        if let index = pages.first(where: { ["index.html", "index.htm"].contains($0.lowercased()) }) {
            return index
        }
        if let page = pages.first { return page }
        guard depth < 2 else { return nil }

        let subfolders = items.filter { isDirectory($0) }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        for sub in subfolders {
            if let inner = findEntry(in: sub, depth: depth + 1) {
                return sub.lastPathComponent + "/" + inner
            }
        }
        return nil
    }

    // MARK: Icons

    private func loadIcon(folder: URL, entry: String?) -> UIImage? {
        if let custom = UIImage(contentsOfFile: folder.appendingPathComponent(Self.iconFile).path) {
            return custom
        }
        guard let entry else { return nil }
        let page = folder.appendingPathComponent(entry)
        let pageDir = page.deletingLastPathComponent()

        // An icon the page declares itself.
        if let html = readPrefix(of: page), let href = Self.iconHref(in: html),
           !href.contains("://"), !href.hasPrefix("data:") {
            let clean = href.components(separatedBy: CharacterSet(charactersIn: "?#")).first ?? href
            let path = clean.removingPercentEncoding ?? clean
            let file = path.hasPrefix("/")
                ? folder.appendingPathComponent(String(path.dropFirst()))
                : pageDir.appendingPathComponent(path)
            if let image = UIImage(contentsOfFile: file.path) { return image }
        }

        // Common icon file names.
        let names = ["apple-touch-icon.png", "apple-touch-icon-precomposed.png", "icon.png",
                     "icon-512.png", "icon-192.png", "logo.png", "favicon.png"]
        for dir in [pageDir, folder] {
            for name in names {
                if let image = UIImage(contentsOfFile: dir.appendingPathComponent(name).path) { return image }
            }
        }
        return nil
    }

    private func readPrefix(of file: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: 65_536) else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    private static func iconHref(in html: String) -> String? {
        guard let linkTag = try? NSRegularExpression(pattern: #"<link\b[^>]*>"#, options: .caseInsensitive) else {
            return nil
        }
        let ns = html as NSString
        var best: (rank: Int, href: String)?
        for match in linkTag.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
            let tag = ns.substring(with: match.range)
            guard let rel = attribute("rel", in: tag)?.lowercased(), let href = attribute("href", in: tag) else {
                continue
            }
            let words = rel.split(separator: " ").map(String.init)
            let rank = rel.contains("apple-touch-icon") ? 0 : (words.contains("icon") ? 1 : 99)
            if rank < (best?.rank ?? 99) { best = (rank, href) }
        }
        return best?.href
    }

    private static func attribute(_ name: String, in tag: String) -> String? {
        let pattern = #"\b"# + name + #"\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))"#
        let ns = tag as NSString
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let match = regex.firstMatch(in: tag, range: NSRange(location: 0, length: ns.length)) else {
            return nil
        }
        for group in 1...3 {
            let range = match.range(at: group)
            if range.location != NSNotFound { return ns.substring(with: range) }
        }
        return nil
    }

    // MARK: Adding apps

    /// Copies the HTML apps that ship inside Kite (PIP.EXE) onto the shelf, once.
    func installBundledSamplesIfNeeded() {
        guard !UserDefaults.standard.bool(forKey: Self.samplesKey) else { return }
        UserDefaults.standard.set(true, forKey: Self.samplesKey)
        guard let bundled = Bundle.main.resourceURL?.appendingPathComponent("Bundled"),
              let samples = try? fm.contentsOfDirectory(at: bundled, includingPropertiesForKeys: nil) else { return }
        for sample in samples where isDirectory(sample) {
            let dest = root.appendingPathComponent(sample.lastPathComponent)
            if !fm.fileExists(atPath: dest.path) {
                try? fm.copyItem(at: sample, to: dest)
            }
        }
    }

    /// Imports and puts any problem in `message` for the launcher to show.
    func importAndReport(_ url: URL) {
        importAll([url])
    }

    /// Imports each item, then says what happened: a toast on success, an alert listing failures.
    func importAll(_ urls: [URL]) {
        var added: [String] = []
        var failures: [String] = []
        for url in urls {
            do {
                if let app = try importItem(at: url) { added.append(app.name) }
            } catch {
                failures.append(error.localizedDescription)
            }
        }
        if !failures.isEmpty {
            message = failures.joined(separator: "\n\n")
        } else if added.count == 1 {
            showToast("Added \(added[0])")
        } else if !added.isEmpty {
            showToast("Added \(added.count) apps")
        }
    }

    func showToast(_ text: String) {
        toast = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { [weak self] in
            if self?.toast == text { self?.toast = nil }
        }
    }

    /// Turns an .html file, a folder, or a .zip into an app on the shelf.
    @discardableResult
    func importItem(at url: URL) throws -> WebApp? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer {
            if scoped { url.stopAccessingSecurityScopedResource() }
            // Files handed over through the share sheet may land in Documents/Inbox.
            if url.path.contains("/Documents/Inbox/") || url.path.contains("-Inbox/") {
                try? fm.removeItem(at: url)
            }
        }

        let ext = url.pathExtension.lowercased()
        let baseName = url.deletingPathExtension().lastPathComponent
        let dest = uniqueFolder(named: baseName)

        if isDirectory(url) {
            try fm.copyItem(at: url, to: dest)
        } else if ext == "zip" {
            let temp = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try fm.createDirectory(at: temp, withIntermediateDirectories: true)
            defer { try? fm.removeItem(at: temp) }
            try fm.unzipItem(at: url, to: temp)
            try? fm.removeItem(at: temp.appendingPathComponent("__MACOSX"))

            // A zip holding a single folder: use what's inside that folder.
            let top = (try? fm.contentsOfDirectory(at: temp, includingPropertiesForKeys: [.isDirectoryKey],
                                                    options: [.skipsHiddenFiles])) ?? []
            let source = (top.count == 1 && isDirectory(top[0])) ? top[0] : temp
            try fm.moveItem(at: source, to: dest)
        } else if ext == "html" || ext == "htm" {
            try fm.createDirectory(at: dest, withIntermediateDirectories: true)
            try fm.copyItem(at: url, to: dest.appendingPathComponent(url.lastPathComponent))
        } else {
            throw ImportError.unsupported(url.lastPathComponent)
        }

        // A folder exported from Kite brings its settings along; give it its own identity.
        var meta = loadMeta(dest) ?? AppMeta(id: Self.newID())
        meta.id = Self.newID()
        saveMeta(meta, in: dest)

        guard meta.url != nil || findEntry(in: dest) != nil else {
            try? fm.removeItem(at: dest)
            throw ImportError.noPage(url.lastPathComponent)
        }

        reload()
        return app(withID: meta.id)
    }

    func addWebsite(name: String, address: String) throws {
        var text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.contains("://") { text = "https://" + text }
        guard let url = URL(string: text), let host = url.host, !host.isEmpty else {
            throw ImportError.badURL(address)
        }
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let dest = uniqueFolder(named: title.isEmpty ? host : title)
        try fm.createDirectory(at: dest, withIntermediateDirectories: true)
        saveMeta(AppMeta(id: Self.newID(), url: url.absoluteString), in: dest)
        reload()
    }

    // MARK: Editing apps

    func rename(_ app: WebApp, to newName: String) {
        let clean = Self.sanitize(newName)
        guard !clean.isEmpty, clean != app.name else { return }
        let dest = uniqueFolder(named: clean)
        do {
            try fm.moveItem(at: app.folder, to: dest)
        } catch {
            message = error.localizedDescription
        }
        reload()
    }

    func delete(_ app: WebApp) {
        try? fm.removeItem(at: app.folder)
        // Also forget what the app saved (localStorage and friends) under its origin.
        let store = WKWebsiteDataStore.default()
        store.fetchDataRecords(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes()) { records in
            let mine = records.filter { $0.displayName == app.id }
            if !mine.isEmpty {
                store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), for: mine) {}
            }
        }
        reload()
    }

    func setOrientation(_ orientation: Orientation, for app: WebApp) {
        updateMeta(app) { $0.orientation = orientation.rawValue }
    }

    func setAvoidNotch(_ avoid: Bool, for app: WebApp) {
        updateMeta(app) { $0.avoidNotch = avoid }
    }

    func setIcon(_ data: Data, for app: WebApp) {
        guard let image = UIImage(data: data) else { return }
        let side: CGFloat = 256
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let square = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { _ in
            let scale = max(side / image.size.width, side / image.size.height)
            let width = image.size.width * scale
            let height = image.size.height * scale
            image.draw(in: CGRect(x: (side - width) / 2, y: (side - height) / 2, width: width, height: height))
        }
        try? square.pngData()?.write(to: app.folder.appendingPathComponent(Self.iconFile), options: .atomic)
        reload()
    }

    func resetIcon(for app: WebApp) {
        try? fm.removeItem(at: app.folder.appendingPathComponent(Self.iconFile))
        reload()
    }

    // MARK: Helpers

    private func updateMeta(_ app: WebApp, _ change: (inout AppMeta) -> Void) {
        var meta = loadMeta(app.folder) ?? AppMeta(id: app.id)
        change(&meta)
        saveMeta(meta, in: app.folder)
        reload()
    }

    private func loadMeta(_ folder: URL) -> AppMeta? {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent(Self.metaFile)) else { return nil }
        return try? JSONDecoder().decode(AppMeta.self, from: data)
    }

    private func saveMeta(_ meta: AppMeta, in folder: URL) {
        guard let data = try? JSONEncoder().encode(meta) else { return }
        try? data.write(to: folder.appendingPathComponent(Self.metaFile), options: .atomic)
    }

    private func uniqueFolder(named raw: String) -> URL {
        let clean = Self.sanitize(raw)
        let base = clean.isEmpty ? "App" : clean
        var name = base
        var counter = 2
        while fm.fileExists(atPath: root.appendingPathComponent(name).path) || name == "Inbox" {
            name = "\(base) \(counter)"
            counter += 1
        }
        return root.appendingPathComponent(name, isDirectory: true)
    }

    private func isDirectory(_ url: URL) -> Bool {
        var flag: ObjCBool = false
        return fm.fileExists(atPath: url.path, isDirectory: &flag) && flag.boolValue
    }

    private static func sanitize(_ name: String) -> String {
        name.replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "."))
    }

    /// Doubles as the app's web origin host, so it must be a valid hostname.
    private static func newID() -> String {
        UUID().uuidString.lowercased()
    }
}
