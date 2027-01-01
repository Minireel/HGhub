import AppKit
import Foundation
import WebKit

struct LoginConditions: Codable {
    let urlPrefix: String?
    let cookieNames: [String]
}

struct LoginRequest: Codable {
    let url: String
    let title: String?
    let doneWhen: LoginConditions
    let timeoutSec: UInt64
}

struct CookieRecord: Codable {
    let name: String
    let value: String
    let domain: String
    let hostOnly: Bool
    let path: String
    let secure: Bool
    let httpOnly: Bool
    let expiresAt: UInt64?
}

struct SuccessResponse: Codable {
    let ok: Bool
    let finalUrl: String
    let cookies: [CookieRecord]
}

struct ErrorResponse: Codable {
    let ok: Bool
    let code: String
    let message: String
}

func emit<T: Encodable>(_ value: T, exitCode: Int32) -> Never {
    let encoder = JSONEncoder()
    if let data = try? encoder.encode(value),
       let text = String(data: data, encoding: .utf8) {
        FileHandle.standardOutput.write(Data((text + "\n").utf8))
    }
    exit(exitCode)
}

func fail(code: String, message: String) -> Never {
    emit(ErrorResponse(ok: false, code: code, message: message), exitCode: 0)
}

func originKey(_ url: URL) -> String? {
    guard let scheme = url.scheme?.lowercased(),
          let host = url.host?.lowercased() else {
        return nil
    }
    let defaultPort = scheme == "https" ? 443 : (scheme == "http" ? 80 : -1)
    let port = url.port ?? defaultPort
    return "\(scheme)://\(host):\(port)"
}

func cookieMatchesURL(_ cookie: HTTPCookie, url: URL) -> Bool {
    guard let host = url.host?.lowercased() else { return false }
    let domain = cookie.domain.lowercased()
    let bare = domain.hasPrefix(".") ? String(domain.dropFirst()) : domain
    let domainMatch: Bool
    if domain.hasPrefix(".") {
        domainMatch = host == bare || host.hasSuffix("." + bare)
    } else {
        domainMatch = host == bare
    }
    guard domainMatch else { return false }
    if cookie.isSecure && url.scheme?.lowercased() != "https" {
        return false
    }
    let urlPath = url.path.isEmpty ? "/" : url.path
    let cookiePath = cookie.path.isEmpty ? "/" : cookie.path
    if urlPath != cookiePath {
        if cookiePath.hasSuffix("/") {
            if !urlPath.hasPrefix(cookiePath) { return false }
        } else if !urlPath.hasPrefix(cookiePath + "/") {
            return false
        }
    }
    if let exp = cookie.expiresDate, exp <= Date() {
        return false
    }
    return true
}

final class LoginController: NSObject, NSApplicationDelegate, NSWindowDelegate, WKNavigationDelegate, WKUIDelegate {
    private let request: LoginRequest
    private let startURL: URL
    private let prefixURL: URL?
    private let startOrigin: String
    private var window: NSWindow!
    private var webView: WKWebView!
    private var statusLabel: NSTextField!
    private var finished = false
    private var pollTimer: Timer?
    private var timeoutTimer: Timer?

    init(request: LoginRequest, startURL: URL, prefixURL: URL?, startOrigin: String) {
        self.request = request
        self.startURL = startURL
        self.prefixURL = prefixURL
        self.startOrigin = startOrigin
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.preferences.javaScriptCanOpenWindowsAutomatically = true

        webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.translatesAutoresizingMaskIntoConstraints = false

        let topBar = NSView()
        topBar.translatesAutoresizingMaskIntoConstraints = false

        statusLabel = NSTextField(labelWithString: startURL.host ?? request.url)
        statusLabel.lineBreakMode = .byTruncatingMiddle
        statusLabel.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.translatesAutoresizingMaskIntoConstraints = false

        let cancelButton = NSButton(title: "取消", target: self, action: #selector(cancelPressed))
        cancelButton.bezelStyle = .rounded
        cancelButton.translatesAutoresizingMaskIntoConstraints = false

        let sep = NSBox()
        sep.boxType = .separator
        sep.translatesAutoresizingMaskIntoConstraints = false

        topBar.addSubview(statusLabel)
        topBar.addSubview(cancelButton)

        let container = NSView(frame: NSRect(x: 0, y: 0, width: 920, height: 680))
        container.addSubview(topBar)
        container.addSubview(sep)
        container.addSubview(webView)

        NSLayoutConstraint.activate([
            topBar.topAnchor.constraint(equalTo: container.topAnchor),
            topBar.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            topBar.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            topBar.heightAnchor.constraint(equalToConstant: 42),

            statusLabel.leadingAnchor.constraint(equalTo: topBar.leadingAnchor, constant: 14),
            statusLabel.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            statusLabel.trailingAnchor.constraint(lessThanOrEqualTo: cancelButton.leadingAnchor, constant: -12),

            cancelButton.trailingAnchor.constraint(equalTo: topBar.trailingAnchor, constant: -14),
            cancelButton.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),

            sep.topAnchor.constraint(equalTo: topBar.bottomAnchor),
            sep.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            sep.trailingAnchor.constraint(equalTo: container.trailingAnchor),

            webView.topAnchor.constraint(equalTo: sep.bottomAnchor),
            webView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            webView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])

        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 920, height: 680),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = request.title ?? "登录"
        window.contentView = container
        window.delegate = self
        window.center()
        window.makeKeyAndOrderFront(nil)

        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)

        webView.load(URLRequest(url: startURL))

        pollTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            self?.checkCompletion()
        }
        let timeout = TimeInterval(min(max(request.timeoutSec, 1), 600))
        timeoutTimer = Timer.scheduledTimer(withTimeInterval: timeout, repeats: false) { [weak self] _ in
            self?.finishError(code: "TIMEOUT", message: "网页登录超时，请重试")
        }
    }

    @objc private func cancelPressed() {
        finishError(code: "AUTH_CANCELLED", message: "已取消网页登录")
    }

    func windowWillClose(_ notification: Notification) {
        finishError(code: "AUTH_CANCELLED", message: "已关闭登录窗口")
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return false
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        if let host = webView.url?.host {
            statusLabel.stringValue = host
        }
        checkCompletion()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if let host = webView.url?.host {
            statusLabel.stringValue = host
        }
        checkCompletion()
    }

    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        // Keep popup auth redirects inside the same isolated WKWebView.
        if navigationAction.targetFrame == nil, let url = navigationAction.request.url {
            webView.load(URLRequest(url: url))
        }
        return nil
    }

    private func matchesPage(_ url: URL) -> Bool {
        guard originKey(url) == startOrigin else { return false }
        guard let prefix = prefixURL else { return true }
        let path = prefix.path.isEmpty ? "/" : prefix.path
        let pagePath = url.path.isEmpty ? "/" : url.path
        if pagePath == path { return true }
        if path.hasSuffix("/") {
            return pagePath.hasPrefix(path)
        }
        return pagePath.hasPrefix(path + "/")
    }

    private func checkCompletion() {
        guard !finished, let currentURL = webView.url else { return }
        guard matchesPage(currentURL) else { return }

        let store = webView.configuration.websiteDataStore.httpCookieStore
        store.getAllCookies { [weak self] allCookies in
            guard let self = self, !self.finished else { return }
            guard let latestURL = self.webView.url, self.matchesPage(latestURL) else { return }

            let matched = allCookies.filter { cookieMatchesURL($0, url: latestURL) }
            let presentNames = Set(matched.map(\.name))
            guard self.request.doneWhen.cookieNames.allSatisfy({ presentNames.contains($0) }) else {
                return
            }

            let records: [CookieRecord] = matched.map { c in
                let rawDomain = c.domain
                let hostOnly = !rawDomain.hasPrefix(".")
                let domain = hostOnly ? rawDomain : String(rawDomain.dropFirst())
                let expiresAt: UInt64? = c.expiresDate.map { UInt64(max(0, $0.timeIntervalSince1970 * 1000.0)) }
                return CookieRecord(
                    name: c.name,
                    value: c.value,
                    domain: domain,
                    hostOnly: hostOnly,
                    path: c.path.isEmpty ? "/" : c.path,
                    secure: c.isSecure,
                    httpOnly: c.isHTTPOnly,
                    expiresAt: expiresAt
                )
            }
            self.finishSuccess(finalUrl: latestURL.absoluteString, cookies: records)
        }
    }

    private func cleanupTimers() {
        pollTimer?.invalidate()
        pollTimer = nil
        timeoutTimer?.invalidate()
        timeoutTimer = nil
    }

    private func finishSuccess(finalUrl: String, cookies: [CookieRecord]) {
        guard !finished else { return }
        finished = true
        cleanupTimers()
        window?.delegate = nil
        window?.close()
        emit(SuccessResponse(ok: true, finalUrl: finalUrl, cookies: cookies), exitCode: 0)
    }

    private func finishError(code: String, message: String) {
        guard !finished else { return }
        finished = true
        cleanupTimers()
        window?.delegate = nil
        window?.close()
        emit(ErrorResponse(ok: false, code: code, message: message), exitCode: 0)
    }
}

// Read one JSON LoginRequest from stdin.
guard let lineData = FileHandle.standardInput.readDataToEndOfFile() as Data?,
      !lineData.isEmpty else {
    fail(code: "INVALID_REQUEST", message: "缺少网页登录请求参数")
}

let request: LoginRequest
do {
    request = try JSONDecoder().decode(LoginRequest.self, from: lineData)
} catch {
    fail(code: "INVALID_REQUEST", message: "网页登录参数解析失败")
}

guard let startURL = URL(string: request.url),
      startURL.scheme?.lowercased() == "https",
      let startOrigin = originKey(startURL) else {
    fail(code: "INVALID_REQUEST", message: "网页登录需要有效的 HTTPS 地址")
}

let prefixURL: URL?
if let rawPrefix = request.doneWhen.urlPrefix {
    guard let parsed = URL(string: rawPrefix),
          originKey(parsed) == startOrigin else {
        fail(code: "INVALID_REQUEST", message: "完成地址须与起始页同源")
    }
    prefixURL = parsed
} else {
    prefixURL = nil
}

let app = NSApplication.shared
let controller = LoginController(
    request: request,
    startURL: startURL,
    prefixURL: prefixURL,
    startOrigin: startOrigin
)
app.delegate = controller
app.run()
