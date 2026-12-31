// apps/ergoptia/src/ios/src/app/LayoutPage.swift

import KeyboardCore
import SwiftUI
import UIKit

/// The Lab in the application: a page that reads a layout of any format and changes one. What it asks to keep goes
/// through the settings of the application, as everywhere else.
final class LayoutPage: WebPage {
	/// What the page is opened for.
	struct Opening: Identifiable {
		let id = UUID()
		fileprivate let with: [String: Any]
		/// The layout that what the page gives is made from, or nil.
		fileprivate var from: String?
	}

	private static var tried = 0

	private let opening: Opening
	private let model: AppModel
	/// Makes the trial last while the page is there.
	private var lasting: Timer?
	private var trial: Trial?

	init(_ opening: Opening, _ model: AppModel, rules: AppPages, onClose: @escaping () -> Void) {
		(self.opening, self.model) = (opening, model)
		super.init("layout", rules: rules, onClose: onClose)
		let center = NotificationCenter.default
		center.addObserver(self, selector: #selector(pause), name: UIApplication.didEnterBackgroundNotification, object: nil)
		center.addObserver(self, selector: #selector(resume), name: UIApplication.willEnterForegroundNotification, object: nil)
	}

	override func opens() throws -> [String: Any] { opening.with }

	override func takes(_ message: AppPages.Message) throws {
		do {
			switch message.name {
			case "tried": lend(nil)
			case "try":
				LayoutPage.tried += 1
				let own = try OwnLayout(message, least: 0)
				lend(Trial(own, number: LayoutPage.tried, until: Date(timeIntervalSinceNow: rules.trial)))
				// iOS tells no application which keyboard is in use: the page then says how to change it.
				send("trying", ["ours": NSNull()])
			case "add":
				model.notice = try model.keep(OwnLayout(message, least: rules.leastKeys, from: opening.from))
				close()
			default: try super.takes(message)
			}
		} catch { send("refused", ["why": Texts.AppPages.failed.with("why", error.localizedDescription)]) }
	}

	override func stop() {
		super.stop()
		lend(nil)
	}

	// ======= The trial =======

	private func lend(_ trial: Trial?) {
		lasting?.invalidate()
		lasting = nil
		guard trial != nil || self.trial != nil else { return }
		self.trial = trial
		write(trial)
		guard trial != nil else { return }
		lasting = Timer.scheduledTimer(timeInterval: rules.trial / 2, target: self, selector: #selector(resume), userInfo: nil, repeats: true)
	}

	private func write(_ trial: Trial?) {
		do { try Store.save(trial) } catch { Store.log.error("the trial of a layout is not written: \(error)") }
	}

	/// The keyboard is about to write in another application, with the layout it had.
	@objc private func pause() { if trial != nil { write(nil) } }

	@objc private func resume() { write(trial?.lasting(until: Date(timeIntervalSinceNow: rules.trial))) }
}

/// The ways to open it: each gives nothing, and says why, when what it is about cannot be read.
extension AppModel {
	/// To bring a layout.
	func bringLayout() { openLayoutPage { try about("import") } }

	/// To bring the layout of a file that another application opens with this one.
	func bringLayout(_ file: URL) {
		openLayoutPage { try about("import").merging(["file": WebPage.given(file)]) { $1 } }
		// iOS leaves a copy in the inbox of the application, which nothing else removes.
		guard file.pathComponents.contains("Inbox") else { return }
		do { try FileManager.default.removeItem(at: file) } catch { Store.log.error("a file stays in the inbox: \(error)") }
	}

	/// To change a layout: one of the user's in place, one of the library as a new one.
	/// - Parameter isExport: Whether the page opens on the formats of a file to save.
	func changeLayout(_ id: String, isExport: Bool = false) {
		let isOwn = Store.isOwn(id)
		openLayoutPage(from: isOwn ? (try? Store.layout(id))?.from : id) {
			let own: Any = isOwn ? id : NSNull()
			let layout = try Store.layout(id, settings)
			var written = layout.written
			if !isOwn, !isExport { written["name"] = Personal.name(layout.name) { isTaken($0) } }
			let what: [String: Any] = [
				"layout": written, "held": settings.held(id), "id": own, "export": isExport
			]
			return try about("edit").merging(what) { $1 }
		}
	}

	private func openLayoutPage(from: String? = nil, _ with: () throws -> [String: Any]) {
		do { layoutPage = LayoutPage.Opening(with: try with(), from: from) } catch {
			problem = Texts.AppPages.failed.with("why", error.localizedDescription)
		}
	}

	/// What every opening tells the page.
	private func about(_ view: String) throws -> [String: Any] {
		let codes = Set(layouts.map(\.language)).subtracting([""])
		let languages = codes.map { [$0, LayoutList.name(ofLanguage: $0)] }
			.sorted { $0[1].localizedCaseInsensitiveCompare($1[1]) == .orderedAscending }
		// A layout that does not say its language is changed in that of the usual one.
		let now = [settings.layout, Settings.usualLayout].compactMap { id in layouts.first { $0.id == id }?.language }.first { !$0.isEmpty }
		return [
			"view": view, "language": now ?? "", "languages": languages,
			"names": Dictionary(ownLayouts.map { ($0.name, $0.id) }) { first, _ in first }, "least": try Store.appPages().leastKeys
		]
	}
}

/// The page over the settings, with the button that goes back in it.
struct LayoutPageView: View {
	let opening: LayoutPage.Opening
	@EnvironmentObject private var model: AppModel
	@State private var holder = Holder()

	/// The page shown, which the button of the bar speaks to.
	@MainActor
	fileprivate final class Holder { weak var page: LayoutPage? }

	private struct Page: UIViewControllerRepresentable {
		let opening: LayoutPage.Opening
		let model: AppModel
		let holder: Holder

		func makeUIViewController(context: Context) -> UIViewController {
			do {
				let page = LayoutPage(opening, model, rules: try Store.appPages()) { model.layoutPage = nil }
				holder.page = page
				return page
			} catch { fatalError("the rules of the pages cannot be read: \(error)") }
		}

		func updateUIViewController(_ controller: UIViewController, context: Context) {}

		static func dismantleUIViewController(_ controller: UIViewController, coordinator: Void) { (controller as? LayoutPage)?.stop() }
	}

	var body: some View {
		NavigationStack {
			Page(opening: opening, model: model, holder: holder)
				.id(opening.id)
				.ignoresSafeArea(.container, edges: .bottom)
				.navigationBarTitleDisplayMode(.inline)
				.toolbar {
					ToolbarItem(placement: .cancellationAction) {
						Button { back() } label: { Label(Texts.AppPages.back, systemImage: "chevron.backward") }
							.accessibilityIdentifier("page-back")
					}
				}
		}
		.accessibilityAction(.escape) { back() }
	}

	private func back() { if let page = holder.page { page.back() } else { model.layoutPage = nil } }
}
