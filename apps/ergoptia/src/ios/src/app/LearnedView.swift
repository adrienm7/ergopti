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

private let needsAccess = Texts.Words.needsAccess

/// The learned words: found by a few letters, added, written another way, forgotten, sent away, or put in a file.
private struct WordsView: View {
	/// The rows made at once: thousands of them would hold the page still.
	private static let shown = Tuning.Words.shown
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
				Button(Texts.Words.add) { edit("") }.accessibilityIdentifier("word-add")
				Picker("Ordre", selection: $order) { ForEach(LearnedList.Order.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
					.pickerStyle(.segmented)
			} footer: {
				Text(model.settings.flag("learn")
					? Texts.Words.intro
					: Texts.Words.off).aroundRows()
			}
			Section {
				if model.known == nil { Text(needsAccess) }
				ForEach(found.prefix(shown)) { row($0) }
				if found.count > shown { Button(Texts.Keyboard.moreRows) { shown += WordsView.shown } }
			} header: {
				Text(said(found.count)).aroundRows()
			} footer: {
				Text(Texts.Words.later).aroundRows()
			}
			if !learned.banned.isEmpty {
				Section {
					ForEach(learned.banned, id: \.self) { word in
						Button("Proposer « \(word) »") { model.wish([word: .forgotten], Texts.Words.back.with("word", word)) }
					}
				} header: {
					Text("Jamais proposés").aroundRows()
				} footer: {
					Text(Texts.Words.bannedHint).aroundRows()
				}
			}
			Section {
				if !learned.words.isEmpty { Button(Texts.Words.export) { isExporting = true } }
				Button(Texts.Words.read) { isImporting = true }
			} header: {
				Text("Fichier").aroundRows()
			} footer: {
				Text(Texts.Words.readHint).aroundRows()
			}
		}
		.pageFrame()
		.searchable(text: $search, prompt: Texts.Words.search)
		.onChange(of: search) { _ in shown = WordsView.shown }
		.navigationTitle(title)
		.alert(
			edited == "" ? Texts.Words.add : "Corriger « \(edited ?? "") »",
			isPresented: .init(get: { edited != nil }, set: { if !$0 { edited = nil } })
		) {
			TextField(Texts.Words.hint, text: $text).autocorrectionDisabled().textInputAutocapitalization(.never)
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
		if count == 0 { return asked.isEmpty ? Texts.Words.none : Texts.Words.noneWith.with("asked", asked) }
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
			Button("Oublier", role: .destructive) { model.wish([word: .forgotten], Texts.Words.forgotten.with("word", word)) }
			Button(Texts.Words.ban) { model.wish([word: .banned], Texts.Words.banned.with("word", word)) }
		}
		.contextMenu {
			Button("Corriger") { edit(word) }
			Button("Oublier", role: .destructive) { model.wish([word: .forgotten], Texts.Words.forgotten.with("word", word)) }
			Button(Texts.Words.ban) { model.wish([word: .banned], Texts.Words.banned.with("word", word)) }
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
			if kind == .words, model.known?.known.isDamaged == true {
				Text(Texts.Words.damaged)
			}
			Section {
				if known == nil { Text(needsAccess) } else if found.isEmpty {
					Text(search.isEmpty ? Texts.Words.nothingYet : Texts.Words.nothingFound)
				}
				ForEach(found, id: \.self) { Text($0) }
					.onDelete { places in for place in places { model.wishes[found[place]] = Wish(.forgotten) } }
			} footer: {
				Text(Texts.Words.longPress).aroundRows()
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
			wish([now: .known(times: max(times(now), added), isKept: true)], Texts.Words.added.with("word", now))
		} else {
			wish([word: .forgotten, now: .known(times: max(1, times(word) + times(now)), isKept: true)], Texts.Words.changed.with("word", word).with("now", now))
		}
	}

	/// Adds the words of a file.
	func bring(_ data: Data) {
		let (words, left) = learnedRules.read(String(decoding: data, as: UTF8.self), added: added)
		if words.isEmpty {
			problem = Texts.Words.readNone
			return
		}
		let known = Dictionary(uniqueKeysWithValues: learned.words.map { ($0.word, $0.times) })
		let lines = left == 0 ? "" : left == 1 ? Texts.Words.oneLeft : Texts.Words.left.with("count", left)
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
