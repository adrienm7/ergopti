// apps/ergoptia/src/ios/src/app/PictureRow.swift

import KeyboardCore
import PhotosUI
import SwiftUI

/// Chooses the picture behind the keys. iOS shows its own list of photos: the app sees none but the one chosen.
struct PictureRow: View {
	private static let kind = "image"
	/// How much of the keys is left once a picture stands behind them.
	private static let usualSolid = 60

	@EnvironmentObject private var model: AppModel
	@State private var chosen: PhotosPickerItem?

	private var hasPicture: Bool { !model.settings.text("back").isEmpty }

	var body: some View {
		PhotosPicker(hasPicture ? "Changer l’image" : "Choisir une image", selection: $chosen, matching: .images)
			.accessibilityIdentifier("picture-choose")
			.onChange(of: chosen) { item in
				guard let item else { return }
				Task { await take(item) }
			}
		if hasPicture {
			Button("Retirer l’image", role: .destructive) {
				model.settings.restore("back")
				do { try Store.files.save(picture: nil) } catch { model.problem = "Image non retirée : \(error.localizedDescription)" }
			}
			.accessibilityIdentifier("picture-remove")
		}
	}

	private func take(_ item: PhotosPickerItem) async {
		defer { chosen = nil }
		do {
			guard let photo = try await item.loadTransferable(type: Data.self), let picture = GroundView.prepared(photo) else {
				return model.problem = "Cette image ne se lit pas."
			}
			try Store.files.save(picture: picture)
			if model.settings.number("solid") == 100 { model.settings["solid"] = .number(PictureRow.usualSolid) }
			model.settings["back"] = .text(PictureRow.kind)
		} catch {
			model.problem = "Image non enregistrée : \(error.localizedDescription)"
		}
	}
}
