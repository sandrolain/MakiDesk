import AppKit
import Foundation
import WebKit

struct BrowserNavigationState: Sendable {
    var url: URL?
    var title: String?
    var isLoading: Bool
    var canGoBack: Bool
    var canGoForward: Bool
}

/// Owns one `WKWebView` and forwards its events to the store. The store keeps
/// the session alive; the session never owns the model.
@MainActor
final class BrowserTabSession: NSObject, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate {
    private(set) var tabID: UUID
    var hasBlockerList = false
    private(set) var webView: WKWebView!
    private weak var store: BrowserStore?
    private var stateObservations: [NSKeyValueObservation] = []
    private var stateUpdateTask: Task<Void, Never>?
    private var activeNavigationID: ObjectIdentifier?
    private var downloads: [ObjectIdentifier: WKDownload] = [:]
    private var reservedDownloadPaths: Set<String> = []
    private var downloadDestinations: [ObjectIdentifier: URL] = [:]
    private var downloadProgressTimer: Timer?
    private var isHandlingDownloadNavigation = false

    init(tabID: UUID,
         configuration: WKWebViewConfiguration,
         store: BrowserStore,
         isInspectable: Bool) {
        self.tabID = tabID
        self.store = store
        super.init()
        self.webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsMagnification = true
        webView.isInspectable = isInspectable
        observeNavigationState()
    }

    func load(_ url: URL) {
        webView.load(URLRequest(url: url))
    }

    func stop() {
        stateUpdateTask?.cancel()
        stateUpdateTask = nil
        activeNavigationID = nil
        downloadProgressTimer?.invalidate()
        downloadProgressTimer = nil
        stateObservations.removeAll()
        webView.stopLoading()
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        webView.removeFromSuperview()
        for download in Array(downloads.values) { cancelDownload(download) }
        downloads.removeAll()
        reservedDownloadPaths.removeAll()
        downloadDestinations.removeAll()
    }

    private func observeNavigationState() {
        stateObservations = [
            webView.observe(\.url, options: [.new]) { [weak self] _, _ in
                self?.navigationStateDidChange()
            },
            webView.observe(\.title, options: [.new]) { [weak self] _, _ in
                self?.navigationStateDidChange()
            },
            webView.observe(\.isLoading, options: [.new]) { [weak self] _, _ in
                self?.navigationStateDidChange()
            },
            webView.observe(\.canGoBack, options: [.new]) { [weak self] _, _ in
                self?.navigationStateDidChange()
            },
            webView.observe(\.canGoForward, options: [.new]) { [weak self] _, _ in
                self?.navigationStateDidChange()
            },
        ]
    }

    /// WebKit KVO notifications are delivered on the thread that changes the
    /// observed UI property. WebKit mutations and this session are main-thread
    /// owned; check that invariant before entering the main actor synchronously.
    nonisolated private func navigationStateDidChange() {
        guard Thread.isMainThread else {
            assertionFailure("WKWebView navigation state changed off the main thread")
            return
        }
        MainActor.assumeIsolated {
            scheduleNavigationStateUpdate()
        }
    }

    private func scheduleNavigationStateUpdate() {
        guard stateUpdateTask == nil else { return }
        stateUpdateTask = Task { @MainActor [weak self] in
            guard let self else { return }
            self.stateUpdateTask = nil
            let state = BrowserNavigationState(url: self.webView.url,
                                               title: self.webView.title,
                                               isLoading: self.webView.isLoading,
                                               canGoBack: self.webView.canGoBack,
                                               canGoForward: self.webView.canGoForward)
            self.store?.sessionDidObserve(self, state: state)
        }
    }

    // MARK: - Navigation

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        isHandlingDownloadNavigation = false
        if let navigation { activeNavigationID = ObjectIdentifier(navigation) }
        else { activeNavigationID = nil }
        store?.sessionDidStart(self, url: webView.url)
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        guard isCurrentNavigation(navigation) else { return }
        store?.sessionDidCommit(self, url: webView.url)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard isCurrentNavigation(navigation) else { return }
        activeNavigationID = nil
        store?.sessionDidFinish(self,
                                url: webView.url,
                                title: webView.title,
                                canGoBack: webView.canGoBack,
                                canGoForward: webView.canGoForward)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        guard !isHandlingDownloadNavigation else { return }
        guard navigation == nil || isCurrentNavigation(navigation) else { return }
        activeNavigationID = nil
        store?.sessionDidFail(self, error: error)
    }

    func webView(_ webView: WKWebView,
                 didFailProvisionalNavigation navigation: WKNavigation!,
                 withError error: Error) {
        guard !isHandlingDownloadNavigation else { return }
        guard navigation == nil || isCurrentNavigation(navigation) else { return }
        activeNavigationID = nil
        store?.sessionDidFail(self, error: error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        store?.sessionDidTerminate(tabID: tabID)
    }

    func webView(_ webView: WKWebView,
                 createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = navigationAction.request.url {
            store?.sessionDidRequestNewTab(url: url)
        }
        return nil
    }

    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationResponse: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        if !navigationResponse.canShowMIMEType {
            isHandlingDownloadNavigation = true
            decisionHandler(.download)
        } else {
            decisionHandler(.allow)
        }
    }

    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if navigationAction.targetFrame?.isMainFrame != false,
           let destination = navigationAction.request.url {
            store?.prepareBlockerForNavigation(tabID: tabID, destination: destination)
        }
        if navigationAction.shouldPerformDownload {
            isHandlingDownloadNavigation = true
            decisionHandler(.download)
        } else {
            decisionHandler(.allow)
        }
    }

    func webView(_ webView: WKWebView,
                 navigationResponse: WKNavigationResponse,
                 didBecome download: WKDownload) {
        track(download)
    }

    func webView(_ webView: WKWebView,
                 navigationAction: WKNavigationAction,
                 didBecome download: WKDownload) {
        track(download)
    }

    private func track(_ download: WKDownload) {
        downloads[ObjectIdentifier(download)] = download
        download.delegate = self
        isHandlingDownloadNavigation = true
        store?.sessionDidStartDownload(download, session: self)
        guard downloadProgressTimer == nil else { return }
        downloadProgressTimer = Timer.scheduledTimer(withTimeInterval: 0.25,
                                                    repeats: true) { [weak self] _ in
            guard Thread.isMainThread else {
                assertionFailure("Download progress timer left the main run loop")
                return
            }
            MainActor.assumeIsolated {
                self?.publishDownloadProgress()
            }
        }
    }

    func ownsDownload(_ download: WKDownload) -> Bool {
        downloads[ObjectIdentifier(download)] === download
    }

    func cancelDownload(_ download: WKDownload) {
        let key = ObjectIdentifier(download)
        guard downloads.removeValue(forKey: key) != nil else { return }
        if let destination = downloadDestinations.removeValue(forKey: key) {
            reservedDownloadPaths.remove(destination.standardizedFileURL.path)
        }
        store?.sessionDidCancelDownload(download, session: self)
        download.cancel(nil)
        stopDownloadProgressTimerIfIdle()
    }

    func download(_ download: WKDownload,
                  decideDestinationUsing response: URLResponse,
                  suggestedFilename: String,
                  completionHandler: @escaping (URL?) -> Void) {
        guard downloads[ObjectIdentifier(download)] != nil else {
            completionHandler(nil)
            return
        }
        do {
            let destination = try downloadsDirectoryDestination(for: suggestedFilename)
            let key = ObjectIdentifier(download)
            reservedDownloadPaths.insert(destination.standardizedFileURL.path)
            downloadDestinations[key] = destination
            store?.sessionDidSuggestDownloadFilename(download,
                                                     filename: destination.lastPathComponent,
                                                     destination: destination,
                                                     session: self)
            completionHandler(destination)
        } catch {
            store?.sessionDidFailDownload(download, error: error, session: self)
            completionHandler(nil)
        }
    }

    func downloadDidFinish(_ download: WKDownload) {
        let key = ObjectIdentifier(download)
        downloads.removeValue(forKey: key)
        if let destination = downloadDestinations.removeValue(forKey: key) {
            reservedDownloadPaths.remove(destination.standardizedFileURL.path)
        }
        store?.sessionDidFinishDownload(download, session: self)
        stopDownloadProgressTimerIfIdle()
    }

    func download(_ download: WKDownload,
                  didFailWithError error: Error,
                  resumeData: Data?) {
        let key = ObjectIdentifier(download)
        downloads.removeValue(forKey: key)
        if let destination = downloadDestinations.removeValue(forKey: key) {
            reservedDownloadPaths.remove(destination.standardizedFileURL.path)
        }
        store?.sessionDidFailDownload(download, error: error, session: self)
        stopDownloadProgressTimerIfIdle()
    }

    private func publishDownloadProgress() {
        for download in downloads.values {
            store?.sessionDidUpdateDownloadProgress(download,
                                                   fractionCompleted: download.progress.fractionCompleted,
                                                   session: self)
        }
    }

    private func stopDownloadProgressTimerIfIdle() {
        guard downloads.isEmpty else { return }
        downloadProgressTimer?.invalidate()
        downloadProgressTimer = nil
    }

    private func downloadsDirectoryDestination(for suggestedFilename: String) throws -> URL {
        let fileManager = FileManager.default
        let directory = fileManager.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? fileManager.homeDirectoryForCurrentUser.appendingPathComponent("Downloads", isDirectory: true)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)

        let basename = URL(fileURLWithPath: suggestedFilename).lastPathComponent
        let safeName = basename.isEmpty || basename == "." || basename == ".." ? "Download" : basename
        let suggestedURL = URL(fileURLWithPath: safeName)
        let stem = suggestedURL.deletingPathExtension().lastPathComponent
        let suffix = suggestedURL.pathExtension
        func candidate(_ name: String) -> URL {
            directory.appendingPathComponent(name, isDirectory: false)
        }

        var destination = candidate(safeName)
        var index = 2
        while fileManager.fileExists(atPath: destination.path)
                || reservedDownloadPaths.contains(destination.standardizedFileURL.path) {
            let numberedName = suffix.isEmpty
                ? "\(stem) (\(index))"
                : "\(stem) (\(index)).\(suffix)"
            destination = candidate(numberedName)
            index += 1
            if index > 10_000 {
                destination = candidate("\(stem)-\(UUID().uuidString).\(suffix)")
                break
            }
        }
        return destination
    }

    private func isCurrentNavigation(_ navigation: WKNavigation?) -> Bool {
        guard let navigation else { return false }
        return activeNavigationID == ObjectIdentifier(navigation)
    }
}
