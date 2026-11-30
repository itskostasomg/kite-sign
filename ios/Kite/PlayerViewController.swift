import UIKit
import WebKit

/// Runs one HTML app full screen with no browser chrome at all.
/// The only way out is a three-finger long press, which opens a small Close / Reload sheet.
final class PlayerViewController: UIViewController, WKNavigationDelegate, WKUIDelegate,
                                  UIGestureRecognizerDelegate {
    private let app: WebApp
    private var webView: WKWebView!
    private var schemeHandler: LocalSchemeHandler?

    private static let hintKey = "kite.seenExitHint"

    init(app: WebApp) {
        self.app = app
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    // MARK: No chrome

    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
    // Swipes from the edges go to the app first; a second swipe reaches iOS.
    override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge { .all }

    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        switch app.orientation {
        case .auto: return .all
        case .portrait: return .portrait
        case .landscape: return .landscape
        }
    }

    override var preferredInterfaceOrientationForPresentation: UIInterfaceOrientation {
        switch app.orientation {
        case .portrait: return .portrait
        case .landscape: return .landscapeRight
        case .auto: return super.preferredInterfaceOrientationForPresentation
        }
    }

    override func loadView() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.allowsAirPlayForMediaPlayback = true
        config.preferences.javaScriptCanOpenWindowsAutomatically = true
        if #available(iOS 15.4, *) {
            config.preferences.isElementFullscreenEnabled = true
        }
        config.userContentController.addUserScript(WKUserScript(
            source: Self.nativeFeelScript, injectionTime: .atDocumentEnd, forMainFrameOnly: true))

        if app.remoteURL == nil {
            let handler = LocalSchemeHandler(root: app.folder)
            config.setURLSchemeHandler(handler, forURLScheme: LocalSchemeHandler.scheme)
            schemeHandler = handler
        }

        let web = WKWebView(frame: .zero, configuration: config)
        web.isOpaque = false
        web.backgroundColor = .black
        web.scrollView.backgroundColor = .black
        web.scrollView.bounces = false
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.allowsLinkPreview = false
        web.allowsBackForwardNavigationGestures = false
        web.navigationDelegate = self
        web.uiDelegate = self
        if #available(iOS 16.4, *) {
            web.isInspectable = true // Debug from Safari on a Mac: Develop › your iPhone.
        }
        webView = web

        let root = UIView()
        root.backgroundColor = .black
        root.addSubview(web)
        web.translatesAutoresizingMaskIntoConstraints = false
        if app.avoidNotch {
            let guide = root.safeAreaLayoutGuide
            NSLayoutConstraint.activate([
                web.topAnchor.constraint(equalTo: guide.topAnchor),
                web.bottomAnchor.constraint(equalTo: guide.bottomAnchor),
                web.leadingAnchor.constraint(equalTo: guide.leadingAnchor),
                web.trailingAnchor.constraint(equalTo: guide.trailingAnchor),
            ])
        } else {
            NSLayoutConstraint.activate([
                web.topAnchor.constraint(equalTo: root.topAnchor),
                web.bottomAnchor.constraint(equalTo: root.bottomAnchor),
                web.leadingAnchor.constraint(equalTo: root.leadingAnchor),
                web.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            ])
        }

        let hold = UILongPressGestureRecognizer(target: self, action: #selector(showMenu(_:)))
        hold.numberOfTouchesRequired = 3
        hold.minimumPressDuration = 0.6
        hold.cancelsTouchesInView = false
        hold.delegate = self
        root.addGestureRecognizer(hold)

        view = root
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        loadStart()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        UIApplication.shared.isIdleTimerDisabled = true
        setNeedsUpdateOfHomeIndicatorAutoHidden()
        setNeedsUpdateOfScreenEdgesDeferringSystemGestures()
        if #available(iOS 16.0, *) {
            setNeedsUpdateOfSupportedInterfaceOrientations()
            if app.orientation != .auto {
                view.window?.windowScene?.requestGeometryUpdate(
                    .iOS(interfaceOrientations: supportedInterfaceOrientations)) { _ in }
            }
        }
        showExitHintOnce()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        UIApplication.shared.isIdleTimerDisabled = false
    }

    private var startURL: URL? {
        if let remote = app.remoteURL { return remote }
        guard let entry = app.entry else { return nil }
        return LocalSchemeHandler.url(appID: app.id, path: entry)
    }

    private func loadStart() {
        guard let url = startURL else { return }
        webView.load(URLRequest(url: url))
    }

    // MARK: Way out

    @objc private func showMenu(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began, presentedViewController == nil else { return }
        let haptic = UIImpactFeedbackGenerator(style: .medium)
        haptic.impactOccurred()

        let sheet = UIAlertController(title: app.name, message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "Close", style: .destructive) { [weak self] _ in
            self?.close()
        })
        sheet.addAction(UIAlertAction(title: "Reload", style: .default) { [weak self] _ in
            self?.reloadApp()
        })
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        if let popover = sheet.popoverPresentationController {
            popover.sourceView = view
            popover.sourceRect = CGRect(origin: gesture.location(in: view), size: .zero)
        }
        present(sheet, animated: true)
    }

    private func reloadApp() {
        let scheme = webView.url?.scheme?.lowercased()
        if scheme == nil || scheme == "about" {
            loadStart()
        } else {
            webView.reload()
        }
    }

    private func close() {
        webView.stopLoading()
        dismiss(animated: true)
    }

    private func showExitHintOnce() {
        guard !UserDefaults.standard.bool(forKey: Self.hintKey) else { return }
        UserDefaults.standard.set(true, forKey: Self.hintKey)

        let label = PaddedLabel()
        label.text = "Hold three fingers on the screen to leave"
        label.font = .systemFont(ofSize: 14, weight: .semibold)
        label.textColor = .white
        label.backgroundColor = UIColor(white: 0.1, alpha: 0.85)
        label.layer.cornerRadius = 16
        label.layer.masksToBounds = true
        label.alpha = 0
        label.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            label.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -24),
        ])
        UIView.animate(withDuration: 0.3, animations: { label.alpha = 1 }) { _ in
            UIView.animate(withDuration: 0.5, delay: 2.5, options: [], animations: { label.alpha = 0 }) { _ in
                label.removeFromSuperview()
            }
        }
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        true
    }

    // MARK: Navigation

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url, let scheme = url.scheme?.lowercased() else {
            decisionHandler(.allow)
            return
        }
        if ["http", "https", "about", "data", "blob", LocalSchemeHandler.scheme].contains(scheme) {
            decisionHandler(.allow)
        } else {
            // mailto:, tel:, other apps' links.
            UIApplication.shared.open(url)
            decisionHandler(.cancel)
        }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
                 withError error: Error) {
        showError(error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        reloadApp()
    }

    private func showError(_ error: Error) {
        let ns = error as NSError
        if ns.code == NSURLErrorCancelled { return }
        if ns.domain == "WebKitErrorDomain" && ns.code == 102 { return } // Frame load interrupted.
        let text = ns.localizedDescription
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
        let html = """
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <body style="margin:0;height:100vh;display:flex;align-items:center;justify-content:center;
          background:#000;color:#bbb;font:16px -apple-system;text-align:center;padding:32px;box-sizing:border-box">
          <div><p>\(text)</p>
          <p style="color:#666;font-size:13px">Hold three fingers on the screen to reload or close.</p></div>
        </body>
        """
        webView.loadHTMLString(html, baseURL: nil)
    }

    // MARK: Pop-ups and dialogs

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        // target=_blank and window.open: stay in the same view.
        if navigationAction.targetFrame == nil {
            webView.load(navigationAction.request)
        }
        return nil
    }

    func webViewDidClose(_ webView: WKWebView) {
        close()
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler() })
        presentDialog(alert, orElse: completionHandler)
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in completionHandler(false) })
        alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler(true) })
        presentDialog(alert, orElse: { completionHandler(false) })
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String,
                 defaultText: String?, initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping (String?) -> Void) {
        let alert = UIAlertController(title: nil, message: prompt, preferredStyle: .alert)
        alert.addTextField { $0.text = defaultText }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in completionHandler(nil) })
        alert.addAction(UIAlertAction(title: "OK", style: .default) { [weak alert] _ in
            completionHandler(alert?.textFields?.first?.text ?? "")
        })
        presentDialog(alert, orElse: { completionHandler(nil) })
    }

    /// The page waits on these, so if one can't be shown, answer straight away.
    private func presentDialog(_ alert: UIAlertController, orElse fallback: () -> Void) {
        if presentedViewController == nil, view.window != nil {
            present(alert, animated: true)
        } else {
            fallback()
        }
    }

    // MARK: Native feel

    /// Turns off the things that give away "this is a web page": pinch and double-tap zoom,
    /// the long-press callout and text selection, and the grey tap flash. Text fields still work.
    private static let nativeFeelScript = """
    (function () {
      var head = document.head || document.documentElement;
      var vp = document.querySelector('meta[name="viewport"]');
      if (!vp) {
        vp = document.createElement('meta');
        vp.name = 'viewport';
        vp.content = 'width=device-width, initial-scale=1';
        head.appendChild(vp);
      }
      if (!/user-scalable/i.test(vp.content)) {
        vp.content += ', maximum-scale=1, user-scalable=no';
      }
      var style = document.createElement('style');
      style.textContent =
        'html,body{-webkit-touch-callout:none;-webkit-user-select:none;user-select:none;' +
        '-webkit-tap-highlight-color:transparent;-webkit-text-size-adjust:100%;}' +
        'input,textarea,select,[contenteditable],[contenteditable] *{-webkit-user-select:text;' +
        'user-select:text;-webkit-touch-callout:default;}';
      head.appendChild(style);
    })();
    """
}

private final class PaddedLabel: UILabel {
    private let insets = UIEdgeInsets(top: 9, left: 16, bottom: 9, right: 16)

    override func drawText(in rect: CGRect) {
        super.drawText(in: rect.inset(by: insets))
    }

    override var intrinsicContentSize: CGSize {
        let size = super.intrinsicContentSize
        return CGSize(width: size.width + insets.left + insets.right, height: size.height + insets.top + insets.bottom)
    }
}
