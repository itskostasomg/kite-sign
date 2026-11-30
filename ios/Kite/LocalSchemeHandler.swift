import Foundation
import UniformTypeIdentifiers
import WebKit

/// Serves one app's folder as `kiteapp://<app id>/...`.
///
/// Loading from `file://` breaks a lot of real web code (fetch, ES modules, workers) and makes
/// localStorage unreliable. A custom scheme gives every app a proper, stable origin, so saves
/// persist and each app's storage stays separate from the others.
final class LocalSchemeHandler: NSObject, WKURLSchemeHandler {
    static let scheme = "kiteapp"

    private let root: URL

    init(root: URL) {
        self.root = root.standardizedFileURL
    }

    static func url(appID: String, path: String) -> URL? {
        var components = URLComponents()
        components.scheme = scheme
        components.host = appID
        components.path = "/" + path
        return components.url
    }

    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url else {
            urlSchemeTask.didFailWithError(URLError(.badURL))
            return
        }

        var path = url.path
        if path.isEmpty || path.hasSuffix("/") { path += "index.html" }
        var file = root.appendingPathComponent(String(path.drop(while: { $0 == "/" }))).standardizedFileURL

        // Never serve anything outside the app's own folder.
        guard file.path == root.path || file.path.hasPrefix(root.path + "/") else {
            respond(urlSchemeTask, url: url, status: 403, text: "Forbidden")
            return
        }

        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: file.path, isDirectory: &isDirectory), isDirectory.boolValue {
            file = file.appendingPathComponent("index.html")
        }

        guard let data = try? Data(contentsOf: file, options: .mappedIfSafe) else {
            respond(urlSchemeTask, url: url, status: 404, text: "Not found: \(path)")
            return
        }

        var headers = [
            "Content-Type": Self.mimeType(for: file.pathExtension),
            "Access-Control-Allow-Origin": "*",
            "Cache-Control": "no-cache",
            "Accept-Ranges": "bytes",
        ]
        var status = 200
        var body = data

        // Audio and video elements ask for byte ranges.
        if let header = urlSchemeTask.request.value(forHTTPHeaderField: "Range"),
           let range = Self.parseRange(header, length: data.count) {
            body = data.subdata(in: range)
            status = 206
            headers["Content-Range"] = "bytes \(range.lowerBound)-\(range.upperBound - 1)/\(data.count)"
        }
        headers["Content-Length"] = String(body.count)

        guard let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1",
                                             headerFields: headers) else {
            urlSchemeTask.didFailWithError(URLError(.cannotParseResponse))
            return
        }
        urlSchemeTask.didReceive(response)
        urlSchemeTask.didReceive(body)
        urlSchemeTask.didFinish()
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {
        // Every response is sent synchronously in start(), so there is nothing to cancel.
    }

    private func respond(_ task: WKURLSchemeTask, url: URL, status: Int, text: String) {
        let body = Data(text.utf8)
        let headers = ["Content-Type": "text/plain; charset=utf-8", "Content-Length": String(body.count)]
        if let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1",
                                          headerFields: headers) {
            task.didReceive(response)
        }
        task.didReceive(body)
        task.didFinish()
    }

    static func mimeType(for ext: String) -> String {
        switch ext.lowercased() {
        case "html", "htm": return "text/html; charset=utf-8"
        case "js", "mjs": return "text/javascript; charset=utf-8"
        case "css": return "text/css; charset=utf-8"
        case "json", "map", "webmanifest": return "application/json"
        case "wasm": return "application/wasm"
        case "svg": return "image/svg+xml"
        case "txt": return "text/plain; charset=utf-8"
        default: return UTType(filenameExtension: ext)?.preferredMIMEType ?? "application/octet-stream"
        }
    }

    static func parseRange(_ header: String, length: Int) -> Range<Int>? {
        guard header.hasPrefix("bytes="), length > 0 else { return nil }
        let spec = header.dropFirst(6).split(separator: ",").first.map(String.init) ?? ""
        let parts = spec.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return nil }
        let first = Int(parts[0].trimmingCharacters(in: .whitespaces))
        let second = Int(parts[1].trimmingCharacters(in: .whitespaces))

        let start: Int
        let end: Int
        if let first {
            start = first
            end = min(second ?? length - 1, length - 1)
        } else if let second {
            start = max(length - second, 0)
            end = length - 1
        } else {
            return nil
        }
        guard start <= end, start < length else { return nil }
        return start..<(end + 1)
    }
}
