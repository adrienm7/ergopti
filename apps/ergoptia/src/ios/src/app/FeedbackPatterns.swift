// apps/ergoptia/src/ios/src/app/FeedbackPatterns.swift

import KeyboardCore
import SwiftUI
import UniformTypeIdentifiers

/// A vibration drawn: how long each stroke is, how strong, and the silence between.
struct RhythmDrawing: View {
	private static let size = CGSize(width: 88, height: 28)

	let rhythm: Rhythm
	/// The time, in milliseconds, that the drawing covers at least: a short one looks short.
	let least: Int

	var body: some View {
		Canvas { context, size in
			let whole = CGFloat(max(least, rhythm.lasts))
			var at: CGFloat = 0
			for stroke in rhythm.strokes {
				let height = size.height * CGFloat(stroke.force) / 100
				let width = max(1, size.width * CGFloat(stroke.length) / whole)
				context.fill(
					Path(CGRect(x: size.width * at / whole, y: (size.height - height) / 2, width: width, height: height)), with: .style(.tint))
				at += CGFloat(stroke.length + stroke.pause)
			}
		}
		.frame(width: RhythmDrawing.size.width, height: RhythmDrawing.size.height)
		.accessibilityLabel(
			(rhythm.strokes.count == 1 ? Texts.Feedback.drawnOne : Texts.Feedback.drawn).with("count", rhythm.strokes.count)
				.with("milliseconds", rhythm.lasts))
	}
}

/// The user's own vibrations, and the way to a new one.
struct OwnVibrations: View {
	@EnvironmentObject private var model: AppModel

	var body: some View {
		let own = FeedbackStyle.own(model.settings).keys.sorted()
		ForEach(own, id: \.self) { id in
			if let rhythm = model.desk.rhythm(id, model.settings) {
				NavigationLink {
					VibrationEditor(id: id, rhythm: rhythm)
				} label: {
					HStack {
						Text(rhythm.name)
						Spacer()
						RhythmDrawing(rhythm: rhythm, least: model.desk.catalog.limits.drawn)
					}
				}
			}
		}
		if own.count < model.desk.catalog.limits.patterns {
			NavigationLink {
				VibrationEditor(
					id: nil,
					rhythm: Rhythm(name: Texts.Feedback.unnamed.with("number", own.count + 1), strokes: [model.desk.catalog.firstStroke]))
			} label: {
				VStack(alignment: .leading) {
					Text(Texts.Feedback.new)
					Text(Texts.Feedback.newHint).font(.footnote).foregroundStyle(Color.beside)
				}
			}
			.accessibilityIdentifier("vibration-new")
		} else {
			Text(Texts.Feedback.most.with("count", own.count))
		}
	}
}

/// Makes a vibration stroke by stroke, or by tapping it.
private struct VibrationEditor: View {
	private static let pad = CGFloat(120)

	/// The name it is kept under, or nil for a new one.
	let id: String?
	@State var rhythm: Rhythm
	@EnvironmentObject private var model: AppModel
	@Environment(\.dismiss) private var dismiss
	/// When the finger went down and up on the pad, in milliseconds.
	@State private var downs: [Int] = []
	@State private var ups: [Int] = []
	@State private var isDown = false
	@State private var ending: Task<Void, Never>?

	private var limits: FeedbackCatalog.Limits { model.desk.catalog.limits }

	var body: some View {
		List {
			Section {
				TextField(Texts.Feedback.name, text: $rhythm.name)
				RhythmDrawing(rhythm: rhythm, least: limits.drawn)
				Button(Texts.Feedback.tryNow) { model.desk.feel(rhythm, model.settings) }
				if !isAllowed { Text(Texts.Feedback.tooLong.with("seconds", limits.mostTotal / 1000)) }
			}
			Section { pad } footer: { Text(Texts.Feedback.recordHint).aroundRows() }
			ForEach(rhythm.strokes.indices, id: \.self) { place in
				Section {
					Stepper(value: $rhythm.strokes[place].length, in: limits.leastLength...limits.mostLength, step: limits.step) {
						ValueRow(title: Texts.Feedback.length, value: "\(rhythm.strokes[place].length) ms")
					}
					if place < rhythm.strokes.count - 1 {
						Stepper(value: $rhythm.strokes[place].pause, in: 0...limits.mostPause, step: limits.leap) {
							ValueRow(title: Texts.Feedback.pause, value: "\(rhythm.strokes[place].pause) ms")
						}
					}
					Stepper(value: $rhythm.strokes[place].force, in: limits.leastForce...limits.mostForce, step: limits.leap) {
						ValueRow(title: Texts.Feedback.force, value: "\(rhythm.strokes[place].force) %")
					}
					if rhythm.strokes.count > 1 {
						Button(Texts.Feedback.remove.with("number", place + 1), role: .destructive) { remove(place) }
					}
				} header: {
					Text(Texts.Feedback.stroke.with("number", place + 1)).aroundRows()
				}
			}
			if rhythm.strokes.count < limits.strokes { Section { Button(Texts.Feedback.add, action: add) } }
			if let id {
				Section {
					Button(Texts.Feedback.delete, role: .destructive) {
						FeedbackStyle.keep(nil, as: id, &model.settings, model.desk.catalog)
						dismiss()
					}
				}
			}
		}
		.pageFrame()
		.navigationTitle(id == nil ? Texts.Feedback.new : rhythm.name)
		.navigationBarTitleDisplayMode(.inline)
		.toolbar {
			ToolbarItem(placement: .confirmationAction) {
				Button(Texts.Feedback.keep) {
					FeedbackStyle.keep(rhythm, as: id, &model.settings, model.desk.catalog)
					dismiss()
				}
				.disabled(!isAllowed)
			}
		}
	}

	private var isAllowed: Bool { model.desk.catalog.allows(rhythm) }

	private func add() {
		rhythm.strokes[rhythm.strokes.count - 1].pause = limits.firstPause
		rhythm.strokes.append(model.desk.catalog.firstStroke)
	}

	private func remove(_ place: Int) {
		rhythm.strokes.remove(at: place)
		rhythm.strokes[rhythm.strokes.count - 1].pause = 0
	}

	/// Where the finger taps the rhythm; the buttons above do the same without it.
	private var pad: some View {
		Text(Texts.Feedback.record).frame(maxWidth: .infinity, minHeight: VibrationEditor.pad).contentShape(Rectangle())
			.gesture(
				DragGesture(minimumDistance: 0)
					.onChanged { _ in
						guard !isDown else { return }
						isDown = true
						ending?.cancel()
						downs.append(now)
					}
					.onEnded { _ in
						isDown = false
						ups.append(now)
						ending = Task {
							// The rhythm is over once nothing follows for longer than a pause may last.
							try? await Task.sleep(for: .milliseconds(2 * limits.mostPause))
							if !Task.isCancelled { settle() }
						}
					})
	}

	private var now: Int { Int(ProcessInfo.processInfo.systemUptime * 1000) }

	private func settle() {
		let strokes = Rhythm.tapped(down: downs, up: ups, force: rhythm.strokes[0].force, limits: limits)
		(downs, ups) = ([], [])
		guard !strokes.isEmpty else { return }
		rhythm.strokes = strokes
		model.desk.feel(rhythm, model.settings)
	}
}

/// Sends the style in force as a file, or wears one received.
struct FeedbackShare: View {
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
	@State private var notice: String?

	var body: some View {
		let catalog = model.desk.catalog
		Button {
			do {
				document = Document(try FeedbackStyle(now: model.settings, catalog).file(catalog))
				isExporting = true
			} catch { model.problem = Texts.Feedback.unwritten.with("why", error.localizedDescription) }
		} label: {
			VStack(alignment: .leading) {
				Text(Texts.Feedback.export)
				Text(Texts.Feedback.exportHint).font(.footnote).foregroundStyle(Color.beside)
			}
		}
		.accessibilityIdentifier("feel-export")
		.fileExporter(isPresented: $isExporting, document: document, contentType: .json, defaultFilename: Texts.Feedback.file) { result in
			switch result {
			case .success: notice = Texts.Feedback.exported
			case .failure(let error): model.problem = Texts.Feedback.unwritten.with("why", error.localizedDescription)
			}
		}
		Button(Texts.Feedback.openStyle) { isImporting = true }.accessibilityIdentifier("feel-import")
			.fileImporter(isPresented: $isImporting, allowedContentTypes: [.json]) { result in
				do {
					try FeedbackStyle(file: model.read(result.get()), model.settings, catalog).wear(&model.settings, catalog)
					notice = Texts.Feedback.imported
				} catch FeedbackStyle.Refusal.wrong {
					model.problem = Texts.Feedback.unread.with("why", Texts.Feedback.wrongFile)
				} catch FeedbackStyle.Refusal.tooMany {
					model.problem = Texts.Feedback.most.with("count", catalog.limits.patterns)
				} catch { model.problem = Texts.Feedback.unread.with("why", error.localizedDescription) }
			}
		if let notice { Text(notice).foregroundStyle(Color.beside) }
	}
}
