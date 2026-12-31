// apps/ergoptia/src/ios/src/app/Languages.swift

import BackgroundTasks
import KeyboardCore
import SwiftUI

/// What runs the files of the languages in the app: it makes them follow the settings, tries again after a failure, looks
/// again each week, and asks iOS to wake the app for that when nobody opens it.
@MainActor
final class LanguageDownloads: ObservableObject {
	/// The name iOS wakes the app under, which its Info.plist lists.
	static let task = "\(Bundle.main.bundleIdentifier!).language-files"

	@Published private(set) var said = LanguageFiles.Said()
	/// Changes each time a file comes or leaves, for the lists that are read from them.
	@Published private(set) var version = 0
	/// What serves each need now.
	private(set) var served: [String: URL]
	let texts: FreshWords
	let policy: FilePolicy
	/// Whether the application carries its files: nothing is then asked, and iOS never wakes it.
	let isComplete: Bool
	private var files: LanguageFiles!
	private var next: Task<Void, Never>?
	private var tries = 0
	private var choice: LanguageFiles.Choice?

	init() throws {
		(texts, policy) = (try Store.freshWords(), try Store.filePolicy())
		served = Store.served(policy)
		isComplete = Store.isComplete(policy)
		files = LanguageFiles(
			folder: Store.languageFiles, carried: Store.carriedFiles, policy: policy, checks: SystemChecks(), site: WebSite(policy.transfer),
			charset: try Store.text("words/charset.txt"),
			changed: { [weak self] said in
				Task { @MainActor [weak self] in self?.said = said }
			})
	}

	/// Makes the files follow the settings; nothing is asked twice.
	func follow(_ choice: LanguageFiles.Choice) {
		if choice == self.choice { return }
		self.choice = choice
		tries = 0
		run(.idle)
	}

	/// The app is on the screen again, or the user asked.
	func look(_ why: LanguageFiles.Why) {
		tries = 0
		run(why)
	}

	private func run(_ why: LanguageFiles.Why) {
		next?.cancel()
		next = nil
		Task { await turn(why) }
	}

	private func turn(_ why: LanguageFiles.Why) async {
		guard let choice else { return }
		let hasChanged = await files.follow(choice, why)
		let now = Store.served(policy)
		if hasChanged || now != served {
			served = now
			version += 1
		}
		let said = await files.state
		self.said = said
		guard said.isMissing, !said.isBusy else { return }
		// A network that comes back is used soon, one that is gone costs little.
		let waits = policy.look.openRetrySeconds
		let wait = waits[min(tries, waits.count - 1)]
		tries += 1
		next = Task { [weak self] in
			try? await Task.sleep(nanoseconds: UInt64(Double(wait) * 1e9))
			if !Task.isCancelled { await self?.turn(.needed) }
		}
	}

	/// What to say of a need that nothing serves yet, or of a file on its way; nil when there is nothing to say.
	func status(_ slot: String) -> String? { texts.status(slot, said, serves: served[slot] != nil) }

	/// What the button says under its name, and of which day the words are.
	func looked(_ languages: [String]) -> String {
		[texts.looked(said), texts.day(of: languages, said)].compactMap { $0 }.joined(separator: "\n")
	}

	// ======= While nobody opens the app =======

	/// Asks iOS to wake the app in a week. It decides alone when, and whether.
	func askToWake() {
		if isComplete { return }
		let request = BGAppRefreshTaskRequest(identifier: LanguageDownloads.task)
		request.earliestBeginDate = Date(timeIntervalSinceNow: Double(policy.look.everySeconds))
		do { try BGTaskScheduler.shared.submit(request) } catch {
			// Turned off by the user, or not known by the simulator: the next opening looks.
			Store.log.notice("iOS will not wake the app: \(error)")
		}
	}

	/// The app was woken.
	func woken() async {
		askToWake()
		await turn(.idle)
	}
}

/// The languages the user writes: choosing one is all there is to do.
struct LanguageRows: View {
	@EnvironmentObject private var model: AppModel

	var body: some View {
		ForEach(model.catalog.languages, id: \.self) { language in
			let id = SettingsCatalog.writes(language)
			Toggle(isOn: .init(get: { model.settings.flag(id) }, set: { model.settings[id] = .flag($0) })) {
				VStack(alignment: .leading) {
					Text(LayoutList.name(ofLanguage: language))
					LanguageStatus(language: language)
				}
			}
			.accessibilityIdentifier(id)
		}
	}
}

/// How far the words of a language are, or what they wait for; nothing once they serve, or when it is not chosen.
struct LanguageStatus: View {
	let language: String
	@EnvironmentObject private var model: AppModel
	@EnvironmentObject private var downloads: LanguageDownloads

	var body: some View {
		if model.settings.flag(SettingsCatalog.writes(language)), let status = downloads.status("words.\(language)") {
			Text(status).font(.caption).foregroundStyle(Color.beside)
		}
	}
}

/// The button that looks for newer words now, with what came of it and the day of the words.
struct FreshWordsRow: View {
	@EnvironmentObject private var model: AppModel
	@EnvironmentObject private var downloads: LanguageDownloads

	var body: some View {
		VStack(alignment: .leading) {
			Button(downloads.texts.button) { downloads.look(.asked) }.disabled(downloads.said.isBusy).accessibilityIdentifier("fresh-words")
			Text(downloads.looked(model.settings.written(model.catalog))).font(.caption).foregroundStyle(Color.beside)
		}
	}
}
