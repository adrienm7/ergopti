// apps/ergoptia/src/ios/src/app/Readable.swift

import KeyboardCore
import SwiftUI

extension Color {
	/// For the text beside a title: the gray of iOS is under the contrast of WCAG AAA, this one is over it.
	static let beside = Color.primary.opacity(0.78)
}

/// A title, its value, and what explains them, in colors that reach WCAG AAA.
struct ValueRow: View {
	let title: String
	let value: String

	var body: some View {
		LabeledContent {
			Text(value).foregroundStyle(Color.beside)
		} label: {
			Text(title)
		}
	}
}

extension Text {
	/// The text above or under a group of rows.
	func aroundRows() -> some View { foregroundStyle(Color.beside) }
}

/// Whether the keyboard's preview ends the page, where the screen is too low for both.
private struct EndsWithPreview: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
	fileprivate var endsWithPreview: Bool {
		get { self[EndsWithPreview.self] }
		set { self[EndsWithPreview.self] = newValue }
	}
}

/// The last row of every page: the preview, when it has no other room.
struct PreviewRow: View {
	fileprivate static let place = "preview-row"
	@EnvironmentObject private var model: AppModel
	@Environment(\.endsWithPreview) private var isHere

	var body: some View {
		if isHere {
			Section {
				PreviewView(settings: model.settings, mode: model.mode, screen: model.screen).listRowInsets(EdgeInsets())
					.id(PreviewRow.place)
			}
		}
	}
}

/// Gives the pages an accent that reads well, and the keyboard's preview when the button of the top bar asks for it.
/// A button that floated over the page hid the end of its texts and of its values. The preview never stands with the real
/// keyboard: its button closes that one first, and a field that is touched closes the preview. Where it would leave too
/// little of the page, it ends it and scrolls with it.
private struct PageFrame: ViewModifier {
	@EnvironmentObject private var model: AppModel
	@Environment(\.colorScheme) private var scheme
	/// Whether the preview is asked for, and whether the real keyboard is still there: its place is taken once it left.
	@State private var isAsked = false
	@State private var isTyping = false
	/// The height of the page with nothing under it, and that of the preview once it was laid out there.
	@State private var room: CGFloat = 0
	@State private var drawn: CGFloat = 0

	private var showsPreview: Bool { isAsked && !isTyping }
	private var fits: Bool { room - drawn >= CGFloat(Tuning.Pages.leastRoom) }

	func body(content: Content) -> some View {
		ScrollViewReader { scroll in
			content
				.environment(\.endsWithPreview, showsPreview && !fits)
				.tint(Color(UIColor(Palette.pageAccent(isDark: scheme == .dark))))
				.toolbar {
					ToolbarItem(placement: .primaryAction) {
						Button(action: toggle) {
							Image(systemName: showsPreview ? "keyboard.chevron.compact.down" : "keyboard")
						}
						.accessibilityLabel(showsPreview ? Texts.Drawing.hide : Texts.Drawing.show)
						.accessibilityIdentifier("preview")
					}
				}
				.safeAreaInset(edge: .bottom, spacing: 0) {
					if showsPreview && fits {
						PreviewView(settings: model.settings, mode: model.mode, screen: model.screen).background(height { drawn = $0 })
					}
				}
				// Another height asks again whether both have room.
				.background(height { (room, drawn) = ($0, 0) })
				.onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
					(isAsked, isTyping) = (false, true)
				}
				.onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidHideNotification)) { _ in isTyping = false }
				.onChange(of: showsPreview && !fits) { isLast in
					guard isLast else { return }
					// The list first has to hold the row.
					DispatchQueue.main.async { withAnimation { scroll.scrollTo(PreviewRow.place, anchor: .bottom) } }
				}
		}
	}

	private func toggle() {
		if !isAsked {
			UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
		}
		isAsked.toggle()
	}

	/// Tells the height of what stands before it, at first and at each change.
	private func height(_ tell: @escaping (CGFloat) -> Void) -> some View {
		GeometryReader { space in
			Color.clear.onAppear { tell(space.size.height) }.onChange(of: space.size.height) { tell($0) }
		}
	}
}

extension View {
	/// A page of the app: its accent, and the button that shows the keyboard.
	func pageFrame() -> some View { modifier(PageFrame()) }
}
