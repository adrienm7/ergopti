// apps/ergoptia/src/ios/src/app/LearnedView.swift

import KeyboardCore
import SwiftUI
import UniformTypeIdentifiers

/// The way to the words the keyboard learned. Only the keyboard holds them: it tells the app which ones they are when iOS
/// lets it, with full access, and does what the app asks when it opens.
struct WordsRow: View {
	let title: String
	@EnvironmentObject private var model: AppModel

	var body: some View {
		NavigationLink {
			WordsView(title: title)
		} label: {
			ValueRow(title: title, value: model.known == nil ? "" : "\(model.learned.words.count)")
		}
		.accessibilityIdentifier("known-words")
	}
}

/// The way to the addresses the user typed.
struct AddressesRow: View {
	let title: String
	@EnvironmentObject private var model: AppModel

	var body: some View {
		NavigationLink {
			AddressesView(title: title)
		} label: {
			ValueRow(title: title, value: model.addresses.map { "\($0.count)" } ?? "")
		}
		.accessibilityIdentifier("known-addresses")
	}
}

private let needsAccess = "iOS ne laisse le clavier donner cette liste à l’application qu’avec l’accès complet."

/// The learned words: found by a few letters, added, written another way, forgotten, sent away, or put in a file.
private struct WordsView: View {
	/// The rows made at once: thousands of them would hold the page still.
	private static let shown = 60
	private static let file = "mots-appris.txt"

	/// The file while iOS moves it.
	private struct Document: FileDocument {
		static let readableContentTypes = [UTType.plainText]
		let data: Data

		init(_ text: String) { data = Data(text.utf8) }

		init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }

		func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
	}

	let title: String
	@EnvironmentObject private var model: AppModel
	@State private var search = ""
	@State private var order = LearnedList.Order.frequent
	@State private var shown = WordsView.shown
	/// The word being written, « » for a new one, nil for none.
	@State private var edited: String?
	@State private var text = ""
	@State private var isExporting = false
	@State private var isImporting = false

	var body: some View {
		let learned = model.learned
		let found = learned.found(search, order)
		List {
			if let done = model.done {
				Section {
					Text(done.what)
					Button("Annuler") { model.undo(done) }.accessibilityIdentifier("word-undo")
				}
			}
			Section {
				Button("Ajouter un mot") { edit("") }.accessibilityIdentifier("word-add")
				Picker("Ordre", selection: $order) { ForEach(LearnedList.Order.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
					.pickerStyle(.segmented)
			} footer: {
				Text(model.settings.flag("learn")
					? "Ce qui est tapé souvent est proposé ensuite. Cette liste reste sur l’appareil."
					: "L’apprentissage est désactivé dans la page Suggestions : ces mots ne servent plus.").aroundRows()
			}
			Section {
				if model.known == nil { Text(needsAccess) }
				ForEach(found.prefix(shown)) { row($0) }
				if found.count > shown { Button("Montrer la suite") { shown += WordsView.shown } }
			} header: {
				Text(said(found.count)).aroundRows()
			} footer: {
				Text("Le clavier fait ces changements quand il s’ouvre.").aroundRows()
			}
			if !learned.banned.isEmpty {
				Section {
					ForEach(learned.banned, id: \.self) { word in
						Button("Proposer « \(word) »") { model.wish([word: .forgotten], "« \(word) » est proposé de nouveau") }
					}
				} header: {
					Text("Jamais proposés").aroundRows()
				} footer: {
					Text("Ni proposés, ni écrits par la correction. Un appui les propose de nouveau.").aroundRows()
				}
			}
			Section {
				if !learned.words.isEmpty { Button("Exporter les mots") { isExporting = true } }
				Button("Ajouter les mots d’un fichier") { isImporting = true }
			} header: {
				Text("Fichier").aroundRows()
			} footer: {
				Text("Un mot par ligne, suivi du nombre de fois où il a été écrit. Les mots déjà connus restent.").aroundRows()
			}
		}
		.pageFrame()
		.searchable(text: $search, prompt: "Chercher un mot appris")
		.onChange(of: search) { _ in shown = WordsView.shown }
		.navigationTitle(title)
		.alert(
			edited == "" ? "Ajouter un mot" : "Corriger « \(edited ?? "") »",
			isPresented: .init(get: { edited != nil }, set: { if !$0 { edited = nil } })
		) {
			TextField("Un nom, un terme de métier…", text: $text).autocorrectionDisabled().textInputAutocapitalization(.never)
				.accessibilityIdentifier("word-text")
			Button("Enregistrer") { [edited] in model.write(edited ?? "", as: text) }
			Button("Annuler", role: .cancel) {}
		}
		.fileExporter(isPresented: $isExporting, document: Document(learned.file), contentType: .plainText, defaultFilename: WordsView.file) {
			if case .failure(let error) = $0 { model.problem = "Mots non exportés : \(error.localizedDescription)" }
		}
		.fileImporter(isPresented: $isImporting, allowedContentTypes: [.plainText]) { result in
			do { model.bring(try model.read(try result.get())) } catch { model.problem = "Fichier non lu : \(error.localizedDescription)" }
		}
		.onDisappear { model.done = nil }
	}

	private func said(_ count: Int) -> String {
		let asked = search.trimmingCharacters(in: .whitespaces)
		if count == 0 { return asked.isEmpty ? "Aucun mot appris pour l’instant." : "Aucun mot appris ne contient « \(asked) »." }
		return count == 1 ? "1 mot" : "\(count) mots"
	}

	private func edit(_ word: String) { (edited, text) = (word, word) }

	private func row(_ known: LearnedWord) -> some View {
		let word = known.word
		return Button { edit(word) } label: {
			VStack(alignment: .leading) {
				Text(word).foregroundStyle(Color.primary)
				Text(known.used(least: model.settings.number("learnTimes"))).font(.footnote).foregroundStyle(Color.beside)
			}
		}
		.accessibilityIdentifier("word-\(word)")
		.swipeActions {
			Button("Oublier", role: .destructive) { model.wish([word: .forgotten], "« \(word) » est oublié") }
			Button("Ne plus proposer") { model.wish([word: .banned], "« \(word) » ne sera plus proposé") }
		}
		.contextMenu {
			Button("Corriger") { edit(word) }
			Button("Oublier", role: .destructive) { model.wish([word: .forgotten], "« \(word) » est oublié") }
			Button("Ne plus proposer") { model.wish([word: .banned], "« \(word) » ne sera plus proposé") }
		}
	}
}

private struct AddressesView: View {
	let title: String
	@EnvironmentObject private var model: AppModel
	@State private var search = ""

	var body: some View {
		let known = model.addresses
		let found = (known ?? []).filter { search.isEmpty || $0.localizedStandardContains(search) }
		List {
			Section {
				if known == nil { Text(needsAccess) } else if found.isEmpty {
					Text(search.isEmpty ? "Rien pour l’instant." : "Rien ne correspond.")
				}
				ForEach(found, id: \.self) { Text($0) }
					.onDelete { places in for place in places { model.wishes[found[place]] = Wish(.forgotten) } }
			} footer: {
				Text("Dans le clavier, un appui long sur une suggestion propose aussi de l’oublier.").aroundRows()
			}
		}
		.pageFrame()
		.searchable(text: $search, prompt: "Chercher")
		.navigationTitle(title)
	}
}

/// What was just asked of the words, and how to take it back.
struct Done {
	let what: String
	/// What each word was before.
	let before: [String: Wish.State]
}

extension AppModel {
	/// The words the keyboard knew when it last closed, with what was asked since.
	var learned: LearnedList {
		let isForgotten = known.map { known in settings.forgotten.map { $0 >= known.date } ?? false } ?? true
		let left = Wish.left(wishes, since: known?.date, forgotten: settings.forgotten)
		return LearnedList(
			words: isForgotten ? [] : known?.known.words ?? [], banned: isForgotten ? [] : known?.known.banned ?? [], wishes: left)
	}

	/// The addresses typed, without those the user asked to forget since; nil when the keyboard could not tell.
	var addresses: [String]? {
		guard let known else { return nil }
		if let date = settings.forgottenAddresses, date >= known.date { return [] }
		return known.known.addresses.filter { (wishes[$0]?.date ?? .distantPast) < known.date }
	}

	/// Asks the keyboard to make these words so when it opens.
	func wish(_ states: [String: Wish.State], _ what: String) {
		let before = learned
		done = Done(what: what, before: Dictionary(uniqueKeysWithValues: states.keys.map { ($0, before.state($0)) }))
		wishes.merge(states.mapValues { Wish($0) }) { $1 }
	}

	func undo(_ last: Done) {
		wishes.merge(last.before.mapValues { Wish($0) }) { $1 }
		done = nil
	}

	/// How many times a word added by hand counts as typed: enough to be offered, whatever the user chooses.
	private var added: Int {
		let numbers = (catalog.row("learnTimes")?.values ?? []).compactMap { if case .number(let number) = $0 { return number } else { return nil } }
		return numbers.max() ?? settings.number("learnTimes")
	}

	/// Adds a word, or writes one another way; the uses of both add up when the new one was known.
	/// - Parameter word: The one to write another way, or « » for a new one.
	func write(_ word: String, as text: String) {
		let now = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
		if let why = learnedRules.refusal(now) {
			problem = why
			return
		}
		if now == word { return }
		let words = learned.words
		func times(_ word: String) -> Int { words.first { $0.word == word }?.times ?? 0 }
		if word.isEmpty {
			wish([now: .known(times: max(times(now), added), isKept: true)], "« \(now) » est ajouté")
		} else {
			wish([word: .forgotten, now: .known(times: max(1, times(word) + times(now)), isKept: true)], "« \(word) » s’écrit « \(now) »")
		}
	}

	/// Adds the words of a file.
	func bring(_ data: Data) {
		let (words, left) = learnedRules.read(String(decoding: data, as: UTF8.self), added: added)
		if words.isEmpty {
			problem = "Aucun mot à ajouter dans ce fichier"
			return
		}
		let known = Dictionary(uniqueKeysWithValues: learned.words.map { ($0.word, $0.times) })
		let lines = left == 0 ? "" : left == 1 ? ", 1 ligne laissée" : ", \(left) lignes laissées"
		wish(
			Dictionary(uniqueKeysWithValues: words.map { ($0.key, .known(times: max(known[$0.key] ?? 0, $0.value), isKept: true)) }),
			"\(words.count) \(words.count == 1 ? "mot ajouté" : "mots ajoutés")\(lines)")
	}

	/// A file of another application, which is lent for the time of its reading.
	func read(_ file: URL) throws -> Data {
		let isLent = file.startAccessingSecurityScopedResource()
		defer { if isLent { file.stopAccessingSecurityScopedResource() } }
		return try Data(contentsOf: file)
	}
}
