// apps/ergoptia/src/ios/src/core/Wallpaper.swift

/// Where the picture of the wallpaper stands behind the keys. No application reads the wallpaper: the user chooses its
/// picture once, then moves it to where the wallpaper is.
public struct Wallpaper: Equatable, Sendable {
	/// The kind of background it is, beside the photo.
	public static let kind = "wallpaper"

	/// A size, or the place of a picture from the corner of the keyboard, in points.
	public struct Size: Equatable, Sendable {
		public let width, height: Double

		public init(_ width: Double, _ height: Double) { (self.width, self.height) = (width, height) }
	}

	public struct Place: Equatable, Sendable {
		public let left, top: Double
		public let size: Size
	}

	let zoom, across, down: Int

	init(zoom: Int, across: Int, down: Int) { (self.zoom, self.across, self.down) = (zoom, across, down) }

	public init(_ settings: Settings) {
		self.init(zoom: settings.number("wallZoom"), across: settings.number("wallAcross"), down: settings.number("wallDown"))
	}

	/// The picture covers the screen as a wallpaper does, and the keyboard is at the bottom of the screen. The same cases
	/// judge it on Android (wallpaper_vectors.json).
	public func place(_ picture: Size, screen: Size, keys: Size) -> Place {
		let share = max(screen.width / picture.width, screen.height / picture.height) * Double(zoom) / 100
		let whole = Size(picture.width * share, picture.height * share)
		func start(_ long: Double, _ seen: Double, _ moved: Int) -> Double { -(long - seen) * Double(100 - moved) / 200 }
		return Place(
			left: start(whole.width, screen.width, across) - (screen.width - keys.width) / 2,
			top: start(whole.height, screen.height, down) - (screen.height - keys.height), size: whole)
	}
}

extension Settings {
	public var hasWallpaper: Bool { text("back") == Wallpaper.kind }

	/// Another theme takes the place of the picture; gives whether there was one, whose file has to go too.
	@discardableResult
	public mutating func leaveWallpaper() -> Bool {
		guard hasWallpaper else { return false }
		restore("back")
		return true
	}

	/// Puts the picture behind the keys, laid anew: it has nothing of the place of the former one.
	public mutating func wearWallpaper() {
		for id in ["wallZoom", "wallAcross", "wallDown"] { restore(id) }
		self["back"] = .text(Wallpaper.kind)
	}
}
