// apps/ergoptia/src/ios/src/app/LogsView.swift

import KeyboardCore
import SwiftUI

/// The logs: what is kept, the button that gives them, and the one that erases them. The app sees no file of the keyboard:
/// it asks for them, and the keyboard types them in a field of the app.
struct LogsRows: View {
	@EnvironmentObject private var model: AppModel
	@State private var isAsking = false
	@State private var asksToForget = false

	var body: some View {
		if let until = model.settings.detailedUntil(Date()) {
			Label(Texts.Logs.on.with("day", until.formatted(.dateTime.weekday(.wide).day().month(.wide))), systemImage: "record.circle")
				.accessibilityIdentifier("logs-on")
		}
		Button(Texts.Logs.send) {
			if Store.isShared { isAsking = true } else { model.problem = Texts.Logs.noGroup }
		}
		.accessibilityIdentifier("logs-send")
		.sheet(isPresented: $isAsking) { LogsAsked() }
		Button(Texts.Logs.forget, role: .destructive) { asksToForget = true }
			.accessibilityIdentifier("logs-forget")
			.confirmationDialog("\(Texts.Logs.forget) ?", isPresented: $asksToForget, titleVisibility: .visible) {
				Button(Texts.Logs.forget, role: .destructive) { model.forgetLogs() }
				Button("Annuler", role: .cancel) {}
			}
		ForEach([Texts.Logs.plain.with("days", Tuning.Logs.days), Texts.Logs.detailed, Texts.Logs.stays], id: \.self) {
			Text($0).foregroundStyle(Color.beside)
		}
	}
}

extension AppModel {
	/// Erases the logs of the app now, and asks the keyboard to erase its own when it opens.
	func forgetLogs() {
		settings.forgottenLogs = Date()
		Log.files.forget()
	}
}

/// Waits for the logs of the keyboard, then gives them to whom the user picks.
private struct LogsAsked: View {
	@Environment(\.dismiss) private var dismiss
	@State private var share = 0.0
	@State private var file: URL?
	@State private var failure: String?

	var body: some View {
		NavigationStack {
			List {
				if let file {
					Section { Text(Texts.Logs.ready) } footer: { Text(Texts.Logs.warning).aroundRows() }
					ShareLink(Texts.Logs.share, item: file).accessibilityIdentifier("logs-share")
				} else {
					Section {
						Text(failure ?? Texts.Logs.hand.with("app", Bundle.appName))
						if share > 0 {
							ProgressView(value: share) { Text(Texts.Logs.handing.with("percent", Int(share * 100))) }
						}
						OrderField(onShare: { share = $0 }, onFile: receive)
							.accessibilityIdentifier("logs-field")
					}
				}
			}
			.pageFrame()
			.navigationTitle(Texts.Logs.send)
			.navigationBarTitleDisplayMode(.inline)
			.toolbar { Button("Fermer") { dismiss() } }
		}
		.onDisappear {
			// They leave the phone by the hand of the user, and stay nowhere else.
			guard let file else { return }
			do { try FileManager.default.removeItem(at: file) } catch { Log.error("logs", "The file given stays in the folder of what is temporary.", error) }
		}
	}

	/// - Parameter logs: Those of the keyboard, or nil when nothing could be asked.
	private func receive(_ logs: Data?) {
		do {
			guard let logs else { throw CocoaError(.fileWriteUnknown) }
			let name = "Ergopti-logs_\(LogFiles.stamp(Date()).prefix(19).replacingOccurrences(of: ":", with: "-").replacingOccurrences(of: " ", with: "_")).jsonl.gz"
			let place = FileManager.default.temporaryDirectory.appendingPathComponent(name)
			// What the app itself noted comes last: a file of several streams is one file.
			try Log.files.gather(header: nil, into: place)
			try (logs + Data(contentsOf: place)).write(to: place, options: [.atomic, .completeFileProtection])
			file = place
		} catch {
			Log.error("logs", "The file of the logs cannot be prepared.", error)
			failure = Texts.Logs.failed
		}
	}
}

/// The field where the keyboard types the logs: each piece is taken as it comes, and none is shown.
private struct OrderField: UIViewRepresentable {
	let onShare: @MainActor (Double) -> Void
	let onFile: @MainActor (Data?) -> Void

	@MainActor
	final class Taker: NSObject, UITextFieldDelegate {
		let order = Parcel.Order()
		lazy var parcel = Parcel(for: order)
		var onShare: (@MainActor (Double) -> Void)?
		var onFile: (@MainActor (Data?) -> Void)?

		func textField(_ field: UITextField, shouldChangeCharactersIn range: NSRange, replacementString text: String) -> Bool {
			guard parcel.take(text) else { return false }
			onShare?(parcel.share)
			if let whole = parcel.whole {
				field.resignFirstResponder()
				onFile?(whole)
			}
			return false
		}
	}

	/// A field that types as soon as it is on the screen.
	final class Field: UITextField {
		override func didMoveToWindow() {
			super.didMoveToWindow()
			if window != nil { becomeFirstResponder() }
		}
	}

	func makeCoordinator() -> Taker { Taker() }

	func makeUIView(context: Context) -> Field {
		let (field, taker) = (Field(), context.coordinator)
		do { try Store.save(taker.order) } catch {
			Log.error("logs", "The keyboard cannot be asked for its logs.", error)
			let onFile = onFile
			Task { onFile(nil) }
		}
		field.text = taker.order.code
		field.delegate = taker
		field.autocorrectionType = .no
		field.spellCheckingType = .no
		// The code tells the user nothing.
		field.textColor = .clear
		field.tintColor = .clear
		field.accessibilityLabel = Texts.Logs.send
		return field
	}

	func updateUIView(_ field: Field, context: Context) {
		(context.coordinator.onShare, context.coordinator.onFile) = (onShare, onFile)
	}

	static func dismantleUIView(_ field: Field, coordinator: Taker) {
		do { try Store.save(nil as Parcel.Order?) } catch { Log.error("logs", "The order of the logs is not removed.", error) }
	}
}
