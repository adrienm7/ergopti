// apps/ergoptia/src/ios/src/app/HomeView.swift

import KeyboardCore
import SwiftUI

/// The menu: how to turn the keyboard on, a place to try it, and the pages of settings.
struct HomeView: View {
	@EnvironmentObject private var model: AppModel
	@State private var tried = ""
	@State private var number = ""
	@State private var asked = ""
	@FocusState private var isTrying: Bool
	@Environment(\.openURL) private var openURL

	var body: some View {
		NavigationStack {
			List {
				if !asked.isEmpty { FoundRows(asked: asked) } else { menu }
			}
			.pageFrame()
			.searchable(text: $asked, prompt: Texts.Finder.search)
			.navigationTitle(Bundle.appName)
			#if DEBUG || MEASURED
				// The simulator job opens the keyboard so, without the tests.
				.onAppear { isTrying = ProcessInfo.processInfo.arguments.contains("-tries") }
			#endif
			.sheet(item: $model.replacement) { ReplaceView(replacement: $0) }
			.alert(
				Texts.Notices.access, isPresented: .init(get: { model.asksToNotify != nil }, set: { if !$0 { model.asksToNotify = nil } }),
				presenting: model.asksToNotify
			) { turned in
				Button(Texts.Notices.go) { model.answer(notify: true, for: turned) }
				Button(Texts.Notices.later, role: .cancel) { model.answer(notify: false, for: turned) }
			} message: { _ in
				Text(Texts.Notices.why)
			}
			.task { await model.planNotices() }
			.onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
				Task { await model.planNotices() }
			}
			.alert("Problème", isPresented: .init(get: { model.problem != nil }, set: { if !$0 { model.problem = nil } })) {
			} message: {
				Text(model.problem ?? "")
			}
		}
		.background(ScreenWatch { model.stand(on: $0) })
	}

	@ViewBuilder
	private var menu: some View {
		if !Store.isShared {
			Section {
				Text("""
					iOS n’a donné aucun dossier commun à l’application et au clavier : les réglages choisis ici n’arrivent pas \
					jusqu’au clavier, qui garde ceux d’origine.
					""")
			}
		}
		Section {
			TextField("Écrire ici : bjr★, etait, mel…", text: $tried, axis: .vertical).lineLimit(1...4)
				.accessibilityIdentifier("try").focused($isTrying)
			TextField("Un nombre", text: $number).keyboardType(.decimalPad).accessibilityIdentifier("number")
		} header: {
			Text("Essayer").aroundRows()
		}
		Section {
			Button("Ouvrir les réglages d’iOS") { openURL(URL(string: UIApplication.openSettingsURLString)!) }
		} header: {
			Text("Activer le clavier").aroundRows()
		} footer: {
			Text("""
				Dans « Claviers », activer \(Bundle.appName). « Autoriser l’accès complet » n’est utile que pour le presse-papiers et pour voir les statistiques de frappe : \
				sans lui, iOS garantit que rien de ce qui est tapé ne sort du clavier.
				""").aroundRows()
		}
		Section {
			NavigationLink { LayoutsView() } label: { ValueRow(title: Place.layouts.title, value: model.layoutName) }
				.accessibilityIdentifier("layouts")
		} header: {
			Text("Disposition").aroundRows()
		}
		Section {
			ForEach(model.catalog.pages.filter { $0.isHidden != true }) { page in
				NavigationLink { SettingsPageView(page: page) } label: { Label(page.title, systemImage: page.symbol) }
					.accessibilityIdentifier("page-\(page.id)")
			}
			NavigationLink { HotstringsView() } label: { Label(Place.hotstrings.title, systemImage: "star") }
				.accessibilityIdentifier("page-hotstrings")
			if let row = model.catalog.row("allSettings") {
				Toggle(isOn: .init(get: { model.settings.flag(row.id) }, set: { model.settings[row.id] = .flag($0) })) {
					VStack(alignment: .leading) {
						Text(row.label)
						if let help = row.help { Text(help).font(.caption).foregroundStyle(Color.beside) }
					}
				}
			}
		} header: {
			Text("Réglages").aroundRows()
		}
		Section {
			NavigationLink { BackupView() } label: { Label(Place.backup.title, systemImage: "square.and.arrow.up.on.square") }
				.accessibilityIdentifier("page-backup")
		} footer: {
			Text("Version \(Bundle.version)").aroundRows().textSelection(.enabled).accessibilityIdentifier("version")
		}
	}
}

/// Tells which screen the app is on, at first and each time its room changes: folding a phone ends no app.
private struct ScreenWatch: UIViewRepresentable {
	let onScreen: @MainActor (Screen) -> Void

	final class Watcher: UIView {
		var onScreen: (@MainActor (Screen) -> Void)?

		override func layoutSubviews() {
			super.layoutSubviews()
			guard window != nil else { return }
			let screen = screen
			// SwiftUI may be laying its views out, and takes no change until it is done.
			Task { @MainActor [onScreen] in onScreen?(screen) }
		}
	}

	func makeUIView(context: Context) -> Watcher {
		let view = Watcher()
		view.isUserInteractionEnabled = false
		return view
	}

	func updateUIView(_ view: Watcher, context: Context) { view.onScreen = onScreen }
}

/// The keyboard as the settings make it, drawn by the code of the real one.
struct PreviewView: UIViewRepresentable {
	let settings: Settings
	/// The way to show the keyboard whose sizes the page changes.
	let mode: Mode
	let screen: Screen
	@Environment(\.colorScheme) private var scheme

	func makeCoordinator() -> Coordinator { Coordinator() }

	final class Coordinator {
		fileprivate let target = NoText()
	}

	func makeUIView(context: Context) -> UIView {
		let view = UIView()
		view.isUserInteractionEnabled = false
		view.isAccessibilityElement = true
		view.accessibilityLabel = "Aperçu du clavier"
		return view
	}

	private func keys(_ target: TextTarget) -> KeyboardView {
		do {
			var settings = settings
			settings["split"] = .flag(mode == .split)
			let typist = Typist(
				layout: try Store.typed(settings), hotstrings: Hotstrings(), spaces: try Store.spaces(),
				rules: try Store.rules(), words: nil, target: target)
			let model = try KeyboardModel(settings: settings, typist: typist, boards: try Store.boards(), target: target)
			model.setWide(mode.isWide)
			let sizes = Sizes(settings, mode, screen: screen)
			model.setHand(isLeft: sizes.isLeft)
			model.setWidth(sizes.keys(in: screen.width, isPad: false).width, centerMargin: sizes.apart)
			return KeyboardView(model: model, look: Look(settings, sizes: sizes, isDark: scheme == .dark))
		} catch {
			fatalError("the preview cannot read its data: \(error)")
		}
	}

	func updateUIView(_ view: UIView, context: Context) {
		for old in view.subviews { old.removeFromSuperview() }
		let keys = keys(context.coordinator.target)
		let ground = GroundView(frame: view.bounds)
		ground.autoresizingMask = [.flexibleWidth, .flexibleHeight]
		ground.show(keys.look)
		view.addSubview(ground)
		view.backgroundColor = UIColor(keys.look.palette.back)
		keys.frame = view.bounds
		keys.autoresizingMask = [.flexibleWidth, .flexibleHeight]
		view.addSubview(keys)
	}

	func sizeThatFits(_ proposal: ProposedViewSize, uiView: UIView, context: Context) -> CGSize? {
		guard let width = proposal.width, let keys = uiView.subviews.last as? KeyboardView else { return nil }
		return CGSize(width: width, height: keys.idealHeight)
	}
}
