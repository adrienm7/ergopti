// apps/ergoptia/src/ios/src/app/OwnFileRows.swift

import ErgoptiHotstrings
import KeyboardCore
import SwiftUI
import UniformTypeIdentifiers

/// The file of hotstrings that comes from a computer, and the one that goes to it.
struct OwnFileRows: View {
	/// The file while iOS moves it.
	private struct Document: FileDocument {
		static let readableContentTypes = [UTType.data]
		let data: Data

		init(_ data: Data) { self.data = data }

		init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }

		func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
	}

	@EnvironmentObject private var model: AppModel
	@State private var brought: Brought?
	@State private var document: Document?
	@State private var isExporting = false
	@State private var isImporting = false

	var body: some View {
		Section { Button(Texts.Own.read) { isImporting = true }.accessibilityIdentifier("own-read") } footer: {
			Text(Texts.Own.readHint).aroundRows()
		}
		.fileImporter(isPresented: $isImporting, allowedContentTypes: [.data]) { result in
			do { try read(result.get()) } catch {
				model.problem = Texts.Own.unread.with("why", error.localizedDescription)
			}
		}
		.sheet(item: $brought) { BroughtView(brought: $0) }
		if !model.settings.hotstrings.isEmpty {
			Section {
				Button(Texts.Own.write) {
					document = Document(Data(Exchange.file(model.settings.hotstrings).utf8))
					isExporting = true
				}
				.accessibilityIdentifier("own-write")
			} footer: {
				Text(Texts.Own.writeHint).aroundRows()
			}
			.fileExporter(isPresented: $isExporting, document: document, contentType: .data, defaultFilename: Tuning.Exchange.file) { result in
				switch result {
				case .success: model.notice = Texts.Own.written
				case .failure(let error): model.problem = Texts.Own.unwritten.with("why", error.localizedDescription)
				}
			}
		}
	}

	private func read(_ file: URL) throws {
		do {
			let exchange = try Exchange(file: try model.read(file))
			brought = Brought(merge: Merge(model.settings.hotstrings, exchange.entries), left: exchange.left)
		} catch let damaged as PersonalFile.Damaged {
			model.problem = Texts.Own.damaged.with("line", damaged.line)
		}
	}
}

/// What the file of a computer brings, before anything changes.
struct Brought: Identifiable {
	let id = UUID()
	let merge: Merge
	let left: [Exchange.Left]
}

/// Shows what the file brings and what it leaves, and asks about what both have.
struct BroughtView: View {
	let brought: Brought
	@EnvironmentObject private var model: AppModel
	@Environment(\.dismiss) private var dismiss
	/// The answers given, by the place of their question; the hotstring of the phone stays without one.
	@State private var answers: [Int: Merge.Choice] = [:]

	private var merge: Merge { brought.merge }
	private var changes: Bool { !merge.added.isEmpty || !merge.asked.isEmpty }

	var body: some View {
		NavigationStack {
			List {
				Section {
					Text(merge.added.isEmpty ? Texts.Own.addedNone : counted(merge.added.count, Texts.Own.addedOne, Texts.Own.added))
					if merge.same > 0 { Text(counted(merge.same, Texts.Own.sameOne, Texts.Own.same)) }
				}
				if !merge.asked.isEmpty { questions }
				if !brought.left.isEmpty {
					Section { ForEach(Array(brought.left.enumerated()), id: \.offset) { Text($1.said) } } header: {
						Text(Texts.Own.left).aroundRows()
					}
				}
			}
			.navigationTitle(Texts.Own.readTitle)
			.navigationBarTitleDisplayMode(.inline)
			.toolbar {
				ToolbarItem(placement: .cancellationAction) { Button(changes ? "Annuler" : "Fermer") { dismiss() } }
				if changes {
					ToolbarItem(placement: .confirmationAction) {
						Button(Texts.Own.take) {
							model.settings.hotstrings = merge.result(merge.asked.indices.map { answers[$0] ?? .keep })
							model.notice = Texts.Own.done
							dismiss()
						}
						.accessibilityIdentifier("own-take")
					}
				}
			}
		}
	}

	private var questions: some View {
		Section {
			if merge.asked.count > 1 {
				Menu(Texts.Own.all) {
					ForEach(Merge.Choice.allCases, id: \.self) { choice in
						Button(choice.said) { for place in merge.asked.indices { answers[place] = choice } }
					}
				}
			}
			ForEach(merge.asked.indices, id: \.self) { place in
				let clash = merge.asked[place]
				VStack(alignment: .leading) {
					Picker(clash.mine.trigger, selection: .init(get: { answers[place] ?? .keep }, set: { answers[place] = $0 })) {
						ForEach(Merge.Choice.allCases, id: \.self) { Text($0.said) }
					}
					Text(told(clash)).font(.footnote).foregroundStyle(Color.beside)
				}
			}
		} header: {
			Text(Texts.Own.asked).aroundRows()
		} footer: {
			Text(Texts.Own.askedHint).aroundRows()
		}
	}

	private func told(_ clash: Merge.Clash) -> String {
		if clash.mine.output == clash.theirs.output { return Texts.Own.bothAlike }
		return Texts.Own.onPhone.with("text", clash.mine.output) + "\n" + Texts.Own.onComputer.with("text", clash.theirs.output)
	}

	private func counted(_ count: Int, _ one: String, _ several: String) -> String { count == 1 ? one : several.with("count", count) }
}

extension Merge.Choice {
	fileprivate var said: String {
		switch self {
		case .keep: return Texts.Own.keep
		case .replace: return Texts.Own.replace
		case .neither: return Texts.Own.neither
		}
	}
}
