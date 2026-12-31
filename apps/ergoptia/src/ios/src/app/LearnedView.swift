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
			ValueRow(title: title, value: model.book.wordCount)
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
			ValueRow(title: title, value: model.book.addressCount)
		}
		.accessibilityIdentifier("known-addresses")
	}
}

/// The learned words: found by a few letters, added, written another way, forgotten, sent away, or put in a file.
private struct WordsView: View {
	/// The rows made at once: thousands of them would hold the page still.
	private static let shown = Tuning.Words.shown
	private static let file = Tuning.Learned.exportFile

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
		let book = model.book
		let learned = book.list
		let found = learned.found(search, order)
		List {
			if book.isDamaged { Section { Text(Texts.Words.damaged) } }
			if let done = model.done {
				Section {
					Text(done.said)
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
				if !book.isTold { Text(Texts.Words.needsAccess) }
				ForEach(found.prefix(shown)) { row($0) }
				if found.count > shown { Button(Texts.Keyboard.moreRows) { shown += WordsView.shown } }
			} header: {
				Text(LearnedBook.said(found.count, asked: search)).aroundRows()
			} footer: {
				Text(Texts.Words.later).aroundRows()
			}
			if !learned.banned.isEmpty {
				Section {
					ForEach(learned.banned, id: \.self) { word in
						Button("Proposer « \(word) »") { model.send(LearnedBook.offerAgain(word)) }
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
			Button("Enregistrer") { [edited] in model.send(book.write(edited ?? "", as: text, model.learnedRules)) }
			Button("Annuler", role: .cancel) {}
		}
		.fileExporter(isPresented: $isExporting, document: Document(learned.file(model.learnedRules)), contentType: .plainText, defaultFilename: WordsView.file) {
			if case .failure(let error) = $0 { model.problem = "Mots non exportés : \(error.localizedDescription)" }
		}
		.fileImporter(isPresented: $isImporting, allowedContentTypes: [.plainText]) { result in
			do { model.send(model.book.bring(try model.read(try result.get()), model.learnedRules)) } catch { model.problem = Texts.Learned.importFailed }
		}
		.onDisappear { model.done = nil }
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
			Button("Oublier", role: .destructive) { model.send(LearnedBook.forget(word)) }
			Button(Texts.Words.ban) { model.send(LearnedBook.ban(word)) }
		}
		.contextMenu {
			Button("Corriger") { edit(word) }
			Button("Oublier", role: .destructive) { model.send(LearnedBook.forget(word)) }
			Button(Texts.Words.ban) { model.send(LearnedBook.ban(word)) }
		}
	}
}

private struct AddressesView: View {
	let title: String
	@EnvironmentObject private var model: AppModel
	@State private var search = ""

	var body: some View {
		let shown = model.book.addresses(with: search)
		List {
			Section {
				if let notice = shown.notice { Text(notice) }
				ForEach(shown.found, id: \.self) { Text($0) }
					.onDelete { places in for place in places { model.wishes[shown.found[place]] = Wish(.forgotten) } }
			} footer: {
				Text(Texts.Words.longPress).aroundRows()
			}
		}
		.pageFrame()
		.searchable(text: $search, prompt: "Chercher")
		.navigationTitle(title)
	}
}

extension AppModel {
	/// What the keyboard knew when it last closed, with what was asked since.
	var book: LearnedBook { LearnedBook(known, wishes, settings, catalog) }

	/// Asks the keyboard for it when it opens, or says why nothing is asked.
	func send(_ answer: LearnedBook.Answer?) {
		switch answer {
		case .asks(let states, let said):
			done = book.done(states, said: said)
			wishes.merge(states.mapValues { Wish($0) }) { $1 }
		case .refused(let why): problem = why
		case nil: break
		}
	}

	func undo(_ last: LearnedBook.Done) {
		wishes.merge(last.before.mapValues { Wish($0) }) { $1 }
		done = nil
	}

	/// A file of another application, which is lent for the time of its reading.
	func read(_ file: URL) throws -> Data {
		let isLent = file.startAccessingSecurityScopedResource()
		defer { if isLent { file.stopAccessingSecurityScopedResource() } }
		// One byte more than a file may have tells that it is too big, without reading the rest.
		let handle = try FileHandle(forReadingFrom: file)
		defer { try? handle.close() }
		return try handle.read(upToCount: Tuning.Learned.importMostBytes + 1) ?? Data()
	}
}
