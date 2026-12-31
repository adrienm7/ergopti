// apps/ergoptia/src/ios/src/widgets/WidgetControls.swift

import AppIntents
import SwiftUI
import WidgetKit

/// The buttons of the Control Center, of the lock screen and of the button at the side of a phone.
@available(iOS 18, *)
struct WidgetControls: WidgetBundle {
	var body: some Widget {
		ThemeControl()
		NoteControl()
		ExerciseControl()
	}
}

@available(iOS 18, *)
private struct ThemeControl: ControlWidget {
	var body: some ControlWidgetConfiguration {
		StaticControlConfiguration(kind: "control_theme") {
			ControlWidgetButton(action: WearNextTheme()) {
				Label { Text("name.next_theme", tableName: "Widgets") } icon: { Image(systemName: "paintpalette") }
			}
		}
		.displayName(LocalizedStringResource("name.next_theme", table: "Widgets"))
		.description(LocalizedStringResource("about.next_theme", table: "Widgets"))
	}
}

@available(iOS 18, *)
private struct NoteControl: ControlWidget {
	var body: some ControlWidgetConfiguration {
		StaticControlConfiguration(kind: "control_note") {
			ControlWidgetButton(action: OpenFromWidget(.open("note"))) {
				Label { Text("name.note", tableName: "Widgets") } icon: { Image(systemName: "square.and.pencil") }
			}
		}
		.displayName(LocalizedStringResource("name.note", table: "Widgets"))
		.description(LocalizedStringResource("about.note", table: "Widgets"))
	}
}

@available(iOS 18, *)
private struct ExerciseControl: ControlWidget {
	var body: some ControlWidgetConfiguration {
		StaticControlConfiguration(kind: "control_exercise") {
			ControlWidgetButton(action: OpenFromWidget(.open("exercise"))) {
				Label { Text("shortcut.exercise", tableName: "Widgets") } icon: { Image(systemName: "figure.run") }
			}
		}
		.displayName(LocalizedStringResource("shortcut.exercise", table: "Widgets"))
		.description(LocalizedStringResource("about.exercise", table: "Widgets"))
	}
}
