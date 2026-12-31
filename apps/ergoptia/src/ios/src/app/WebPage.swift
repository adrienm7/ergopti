// apps/ergoptia/src/ios/src/app/WebPage.swift

import KeyboardCore
import UIKit
import UniformTypeIdentifiers
import WebKit

/// A page of the computers, shown in the application (app_pages.md of the touch-keyboard package). A page of its own
/// extends this: it says which one, what it opens with, and does what it asks.
///
/// Nothing leaves the phone: each file comes from the application, or nothing answers; the page cannot go elsewhere; and
/// the policy sent with it refuses any other address.
@MainActor
class WebPage: UIViewController {
	/// The name under which the page finds the application (app_page.js).
	private static let handler = "page"
	/// The largest file a layout is read from, in bytes.
	private static let most = 8 << 20

	/// Its name, a folder of the pages the application carries.
	let page: String
	let rules: AppPages
	/// Closes the page.
	private let onClose: () -> Void
	private var web: WKWebView?
	private var isReady = false
	private var crashes = 0
	private var slow: Task<Void, Never>?
	/// What the page asked to find again.
	private var state: Any?
	/// Whether it opens again after a stop of its engine.
	private var isBack = false
	/// The file that is saved, in a folder of its own while iOS asks where.
	private var saved: URL?

	init(_ page: String, rules: AppPages, onClose: @escaping () -> Void) {
		(self.page, self.rules, self.onClose) = (page, rules, onClose)
		super.init(nibName: nil, bundle: nil)
	}

	@available(*, unavailable)
	required init?(coder: NSCoder) { fatalError("no page comes from a file") }

	/// What it opens with.
	func opens() throws -> [String: Any] { [:] }

	/// Does what the page asks, beyond what every page may ask.
	func takes(_ message: AppPages.Message) throws { throw KeyboardDataError(message.name) }

	override func viewDidLoad() {
		super.viewDidLoad()
		view.backgroundColor = .systemGroupedBackground
		begin()
	}

	/// The page closes what is open on it first, and says when there is nothing left.
	func back() { if isReady { send("back") } else { close() } }

	func close() {
		stop()
		onClose()
	}

	// ======= The page =======

	private func begin() {
		isReady = false
		let own = WKWebViewConfiguration()
		// How the screen looks is kept from one opening to the next (localStorage), and nothing else is.
		own.websiteDataStore = .default()
		own.setURLSchemeHandler(PageFiles(page, rules), forURLScheme: AppPages.scheme)
		own.userContentController.add(PageEar(self), name: WebPage.handler)
		let web = WKWebView(frame: view.bounds, configuration: own)
		web.navigationDelegate = self
		web.isOpaque = false
		web.backgroundColor = .clear
		web.allowsLinkPreview = false
		web.autoresizingMask = [.flexibleWidth, .flexibleHeight]
		view.addSubview(web)
		self.web = web
		slow = Task { [weak self, wait = rules.wait] in
			try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
			if !Task.isCancelled { self?.refuse() }
		}
		web.load(URLRequest(url: rules.address(page, language: Locale.current.language.languageCode?.identifier)))
	}

	func stop() {
		slow?.cancel()
		web?.configuration.userContentController.removeScriptMessageHandler(forName: WebPage.handler)
		web?.stopLoading()
		web?.removeFromSuperview()
		web = nil
	}

	/// Says why the page does not open.
	private func refuse() {
		stop()
		let why = UILabel()
		why.text = Texts.AppPages.stopped
		why.font = .preferredFont(forTextStyle: .body)
		why.adjustsFontForContentSizeCategory = true
		why.numberOfLines = 0
		why.textAlignment = .center
		why.translatesAutoresizingMaskIntoConstraints = false
		view.addSubview(why)
		NSLayoutConstraint.activate([
			why.centerYAnchor.constraint(equalTo: view.centerYAnchor),
			why.leadingAnchor.constraint(equalTo: view.layoutMarginsGuide.leadingAnchor),
			why.trailingAnchor.constraint(equalTo: view.layoutMarginsGuide.trailingAnchor)
		])
		UIAccessibility.post(notification: .screenChanged, argument: why)
	}

	// ======= What they say to each other =======

	/// Says something to the page.
	func send(_ name: String, _ data: [String: Any] = [:]) {
		do {
			let text = try rules.say(name, data)
			web?.callAsyncJavaScript("APP_PAGE.receive(text)", arguments: ["text": text], in: nil, in: .page) { result in
				if case .failure(let error) = result { Store.log.error("a page did not hear \(name, privacy: .public): \(error)") }
			}
		} catch { Store.log.error("nothing said to a page: \(error)") }
	}

	fileprivate func hear(_ body: Any) {
		guard let message = (body as? String).flatMap(rules.message) else {
			Store.log.error("a page said what no page says")
			return
		}
		do {
			switch message.name {
			case "ready": try open()
			case "keep": state = try message.values()["state"]
			case "close": close()
			case "pick": pick()
			case "save": try save(message)
			default: try takes(message)
			}
		} catch { Store.log.error("a page said half of something: \(error)") }
	}

	private func open() throws {
		slow?.cancel()
		isReady = true
		var with = try opens()
		if isBack, let state { with["kept"] = state }
		send("open", with)
	}

	// ======= Files =======

	/// A file, as a page takes it.
	static func given(_ file: URL) throws -> [String: Any] {
		let isOpen = file.startAccessingSecurityScopedResource()
		defer { if isOpen { file.stopAccessingSecurityScopedResource() } }
		let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
		guard size <= most else { throw KeyboardDataError("fichier trop gros") }
		return ["name": file.lastPathComponent, "base64": try Data(contentsOf: file).base64EncodedString()]
	}

	private func pick() {
		// iOS knows no kind of file for most layouts: any may be chosen, and the page says what is none.
		let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: true)
		picker.delegate = self
		present(picker, animated: true)
	}

	private struct Written: Decodable {
		let name: String
		let text: String
	}

	private func save(_ message: AppPages.Message) throws {
		let written = try message.read(Written.self)
		let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
		let file = folder.appendingPathComponent(written.name.replacingOccurrences(of: "/", with: "-"))
		try Data(written.text.utf8).write(to: file)
		saved = file
		let picker = UIDocumentPickerViewController(forExporting: [file], asCopy: true)
		picker.delegate = self
		present(picker, animated: true)
	}

	/// What was saved is where the user wants it: the file that waited goes.
	private func forgetSaved() {
		guard let saved else { return }
		self.saved = nil
		do { try FileManager.default.removeItem(at: saved.deletingLastPathComponent()) } catch {
			Store.log.error("a saved file stays in the temporary folder: \(error)")
		}
	}
}

extension WebPage: UIDocumentPickerDelegate {
	func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
		if saved != nil {
			forgetSaved()
			return send("saved")
		}
		guard let file = urls.first else { return }
		do { send("picked", try WebPage.given(file)) } catch {
			send("refused", ["why": Texts.AppPages.failed.with("why", error.localizedDescription)])
		}
	}

	func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { forgetSaved() }
}

extension WebPage: WKNavigationDelegate {
	/// The page stays where it is: no link of it leads anywhere.
	func webView(
		_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
	) {
		let address = navigationAction.request.url?.absoluteString ?? ""
		decisionHandler(rules.file(page, address) == nil ? .cancel : .allow)
	}

	func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
		stop()
		isBack = true
		crashes += 1
		if crashes < rules.crashes { begin() } else { refuse() }
	}
}

/// Hears the page without holding it: WebKit keeps what hears a page as long as its engine.
@MainActor
private final class PageEar: NSObject, WKScriptMessageHandler {
	private weak var page: WebPage?

	init(_ page: WebPage) { self.page = page }

	func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) { page?.hear(message.body) }
}

/// Gives a page its files, and nothing else: whatever it asks for is answered here, with a file or with nothing.
@MainActor
private final class PageFiles: NSObject, WKURLSchemeHandler {
	private let page: String
	private let rules: AppPages

	init(_ page: String, _ rules: AppPages) { (self.page, self.rules) = (page, rules) }

	func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
		let address = task.request.url!
		let file = rules.file(page, address.absoluteString)
		let data = file.flatMap { file -> Data? in
			do { return try Store.page(page, file) } catch {
				Store.log.error("a file of a page is missing: \(error)")
				return nil
			}
		}
		let head = [
			"Content-Type": "\(file.flatMap(rules.mime) ?? "text/plain"); charset=utf-8",
			"Content-Security-Policy": rules.policy,
			"X-Content-Type-Options": "nosniff"
		]
		task.didReceive(HTTPURLResponse(url: address, statusCode: data == nil ? 404 : 200, httpVersion: "HTTP/1.1", headerFields: head)!)
		task.didReceive(data ?? Data())
		task.didFinish()
	}

	/// Each file is given at once: there is nothing to stop.
	func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) {}
}
