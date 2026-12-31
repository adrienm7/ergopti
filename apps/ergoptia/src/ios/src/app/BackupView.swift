// apps/ergoptia/src/ios/src/app/BackupView.swift

import KeyboardCore
import SwiftUI
import UniformTypeIdentifiers

/// The ready-made profiles, the settings in one file, which the Android keyboard reads too, and the way back. Whatever
/// replaces many settings at once first shows the keyboard it gives and what it changes, and what was there is kept.
struct BackupView: View {
	/// The name both phones give it.
	private static let name = "reglages-clavier.json"
	/// iOS knows no type of its own for the files of the computers.
	private static let toml = UTType(filenameExtension: URL(fileURLWithPath: ConfigFile.name).pathExtension) ?? .plainText

	/// The file while iOS moves it.
	private struct Document: FileDocument {
		static let readableContentTypes = [UTType.json, BackupView.toml]
		let data: Data
		var (type, name) = (UTType.json, BackupView.name)

		init(_ data: Data) { self.data = data }

		init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }

		func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
	}

	let title: String
	@EnvironmentObject private var model: AppModel
	@State private var document: Document?
	@State private var isExporting = false
	@State private var isImporting = false

	var body: some View {
		List {
			if let notice = model.notice { Section { Text(notice) } }
			Section {
				ForEach(model.catalog.profiles) { profile in
					Button { model.ask(profile) } label: {
						VStack(alignment: .leading) {
							Text(profile.name)
							Text(profile.help).font(.footnote).foregroundStyle(Color.beside)
						}
					}
					.accessibilityIdentifier("profile-\(profile.id)")
				}
			} header: {
				Text("Profils").aroundRows()
			} footer: {
				Text(Texts.Backup.profiles).aroundRows()
			}
			if model.previous != nil {
				Section { Button(Texts.Backup.back) { model.goBack() }.accessibilityIdentifier("go-back") } footer: {
					Text(Texts.Backup.backHint).aroundRows()
				}
			}
			Section {
				Button(Texts.Backup.save) {
					do {
						document = Document(try model.backup())
						isExporting = true
					} catch {
						model.problem = "Sauvegarde non écrite : \(error.localizedDescription)"
					}
				}
				.accessibilityIdentifier("backup-write")
				Button(Texts.Backup.config) {
					do {
						var file = Document(try model.configFile())
						(file.type, file.name) = (BackupView.toml, ConfigFile.name)
						document = file
						isExporting = true
					} catch {
						model.problem = "Fichier non écrit : \(error.localizedDescription)"
					}
				}
				.accessibilityIdentifier("config-write")
				.accessibilityHint(Texts.Backup.configHint)
				Button(Texts.Backup.read) { isImporting = true }.accessibilityIdentifier("backup-read")
			} header: {
				Text("Fichier").aroundRows()
			} footer: {
				Text("""
					Le même fichier sert sur Android et sur iOS. Il contient les réglages, les hotstrings personnelles et les dispositions \
					importées, jamais les textes copiés ni les mots appris. Ce qu’un téléphone n’a pas reste dans le fichier suivant.
					""").aroundRows()
			}
			if let row = model.catalog.row(SystemBackup.row) {
				Section {
					Toggle(row.label, isOn: .init(get: { model.settings.flag(row.id) }, set: { model.settings[row.id] = .flag($0) }))
						.accessibilityIdentifier(row.id)
				} footer: {
					Text(row.help ?? "").aroundRows()
				}
			}
			Section { Button(Texts.Backup.reset, role: .destructive) { model.askReset() }.accessibilityIdentifier("reset") }
		}
		.pageFrame()
		.navigationTitle(title)
		.fileExporter(isPresented: $isExporting, document: document, contentType: document?.type ?? .json, defaultFilename: document?.name ?? BackupView.name) { result in
			switch result {
			case .success: model.notice = "Sauvegarde enregistrée."
			case .failure(let error): model.problem = "Sauvegarde non écrite : \(error.localizedDescription)"
			}
		}
		.fileImporter(isPresented: $isImporting, allowedContentTypes: [.json, BackupView.toml, .plainText]) { result in
			switch result {
			case .success(let file): read(file)
			case .failure(let error): model.problem = "Fichier non lu : \(error.localizedDescription)"
			}
		}
		.onDisappear { model.notice = nil }
	}

	private func read(_ file: URL) {
		do { model.ask(try model.read(file)) } catch { model.problem = "Fichier non lu : \(error.localizedDescription)" }
	}
}
