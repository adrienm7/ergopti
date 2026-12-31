// apps/ergoptia/src/ios/src/core/widgets/WidgetChoice.swift

/// A widget and what the user chose for it in the menu of iOS; at first what the shared data gives (`defaults`).
public struct WidgetChoice: Equatable, Sendable {
	public enum Metric: String, CaseIterable, Sendable { case speed, words, time, accuracy, saved, streak }
	/// What makes a day count in a row of days.
	public enum Row: String, CaseIterable, Sendable { case typed, goal }
	public enum Layer: String, CaseIterable, Sendable { case base, shift, altgr }
	public enum Emojis: String, CaseIterable, Sendable { case usual, mine }
	public enum Color: String, CaseIterable, Sendable { case theme, system, light, dark }

	public let widget: String
	public var metric = Metric.speed
	public var period = 30
	public var goal = 500
	public var streak = Row.typed
	public var layer = Layer.base
	public var emojis = Emojis.usual
	public var color = Color.theme
	/// The share of what stays readable, in percent.
	public var transparency = 0

	public init(_ widget: String) { self.widget = widget }
}
