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
		PhotosPicker(hasPicture ? Texts.Themes.pictureChange : Texts.Themes.pictureChoose, selection: $chosen, matching: .images)
			.accessibilityIdentifier("picture-choose")
			.onChange(of: chosen) { item in
				guard let item else { return }
				Task {
					defer { chosen = nil }
					_ = await PictureRow.take(item, model)
				}
			}
		if hasPicture {
			Button(Texts.Themes.pictureRemove, role: .destructive) {
				model.settings.restore("back")
				do { try Store.save(picture: nil) } catch { model.problem = Texts.Themes.pictureNotRemoved.with("reason", error.localizedDescription) }
			}
			.accessibilityIdentifier("picture-remove")
		}
	}

	/// Puts a photo behind the keys, and gives it as it is kept; nil when it is no picture.
	/// - Parameter isWallpaper: Whether it is that of the wallpaper, laid over the whole screen.
	static func take(_ item: PhotosPickerItem, _ model: AppModel, isWallpaper: Bool = false) async -> Data? {
		do {
			guard let photo = try await item.loadTransferable(type: Data.self), let picture = GroundView.prepared(photo) else {
				model.problem = Texts.Themes.pictureUnread
				return nil
			}
			try Store.save(picture: picture)
			if model.settings.number("solid") == 100 { model.settings["solid"] = .number(PictureRow.usualSolid) }
			if isWallpaper { model.settings.wearWallpaper() } else { model.settings["back"] = .text(PictureRow.kind) }
			return picture
		} catch {
			model.problem = Texts.Themes.pictureNotKept.with("reason", error.localizedDescription)
			return nil
		}
	}
}
