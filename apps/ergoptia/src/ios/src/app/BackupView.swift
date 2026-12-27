// apps/ergoptia/src/ios/src/app/BackupView.swift

import KeyboardCore
import SwiftUI
import UniformTypeIdentifiers

/// The settings in one file, which the Android keyboard reads too.
struct BackupView: View {
	/// The name both phones give it.
	private static let name = "reglages-clavier.json"

	/// The file while iOS moves it.
	private struct Document: FileDocument {
		static let readableContentTypes = [UTType.json]
		let data: Data

		init(_ data: Data) { self.data = data }

		init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }

		func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
	}

	@EnvironmentObject private var model: AppModel
	@State private var document: Document?
	@State private var isExporting = false
	@State private var isImporting = false

	var body: some View {
		List {
			Section {
				Button("Enregistrer dans un fichier") {
					do {
						document = Document(try model.backup())
						isExporting = true
					} catch {
						model.problem = "Sauvegarde non écrite : \(error.localizedDescription)"
					}
				}
				.accessibilityIdentifier("backup-write")
				Button("Reprendre un fichier") { isImporting = true }.accessibilityIdentifier("backup-read")
			} footer: {
				Text("""
					Le même fichier sert sur Android et sur l’iPhone. Il contient les réglages, les hotstrings personnelles et les dispositions \
					importées, jamais les textes copiés ni les mots appris. Ce qu’un téléphone n’a pas reste dans le fichier suivant.
					""").aroundRows()
			}
			if let notice = model.notice { Section { Text(notice) } }
		}
		.pageFrame()
		.navigationTitle("Sauvegarde")
		.fileExporter(isPresented: $isExporting, document: document, contentType: .json, defaultFilename: BackupView.name) { result in
			switch result {
			case .success: model.notice = "Sauvegarde enregistrée."
			case .failure(let error): model.problem = "Sauvegarde non écrite : \(error.localizedDescription)"
			}
		}
		.fileImporter(isPresented: $isImporting, allowedContentTypes: [.json]) { result in
			switch result {
			case .success(let file): read(file)
			case .failure(let error): model.problem = "Fichier non lu : \(error.localizedDescription)"
			}
		}
		.onDisappear { model.notice = nil }
	}

	/// A file of another application is lent for the time of its reading.
	private func read(_ file: URL) {
		let isLent = file.startAccessingSecurityScopedResource()
		defer { if isLent { file.stopAccessingSecurityScopedResource() } }
		do { model.restore(try Data(contentsOf: file)) } catch { model.problem = "Fichier non lu : \(error.localizedDescription)" }
	}
}
