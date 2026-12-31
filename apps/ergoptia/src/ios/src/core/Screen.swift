// apps/ergoptia/src/ios/src/core/Screen.swift

/// The whole screen as it stands now, in points. Its size alone says what it is: a model of iPhone is never named, so
/// that the next ones are right too. The rules are those of the Android keyboard, held to it by the same cases.
public struct Screen: Equatable, Sendable {
	public let width, height: Double

	public init(width: Double, height: Double) { (self.width, self.height) = (width, height) }

	/// Whether it is on its side.
	public var isLying: Bool { width > height }

	/// Whether it is wide whichever way it is held, as the inner one of a foldable or that of an iPad. A phone on its side
	/// is as wide as an open one held upright: the least side tells them apart.
	public var isUnfolded: Bool { min(width, height) >= KeyboardModel.wide }

	/// How the keyboard shows on it, across its whole width.
	public func mode(isSplit: Bool) -> Mode { width < KeyboardModel.wide ? .narrow : isSplit ? .split : .whole }

	/// The same as the settings say: a mode that takes the whole width decides, else the switch of before the modes.
	public func mode(_ settings: Settings) -> Mode {
		let mode = KeyboardMode(settings, Posture(width: width, least: min(width, height)))
		return self.mode(isSplit: mode.isAcross ? mode == .thumbs : settings.flag("split"))
	}
}
