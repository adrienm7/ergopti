// apps/ergoptia/src/ios/src/shared/GroundView.swift

import ImageIO
import KeyboardCore
import UIKit
import UniformTypeIdentifiers

/// What stands behind the keys: the colors of the theme, its picture, or the user's under a veil that darkens it. The latter
/// lies in the folder that the app and the keyboard share, already small: decoded, it takes four bytes for each of its
/// points.
final class GroundView: UIView {
	/// The longest side of the picture: at most 6.5 MB once decoded, whatever the photo was.
	private nonisolated static let longest = 1280
	private static let quality = 0.85

	/// The longest side a picture is drawn at, in points of the screen: at most 7 MB for the widest iPad.
	private nonisolated static let drawn = CGFloat(Tuning.Scene.longest)

	/// Which picture is drawn, and how.
	private struct Wanted: Equatable, Sendable {
		/// The text of the scene, or nothing for the photo.
		let scene: String?
		let date: Date?
		let veil: CGFloat
		let size: CGSize
		/// The points drawn for each point of the view.
		let scale: CGFloat
		/// How the picture of the wallpaper is laid, and on which screen; nil for a photo, which covers the keyboard alone.
		var wallpaper: Wallpaper?
		var screen = CGSize.zero
	}

	private struct Drawn: Sendable {
		let wanted: Wanted
		let picture: UIImage
		let behind: Behind
	}

	/// The picture of the last view, for the next one: iOS makes a keyboard anew at each opening.
	private static var kept: Drawn?

	private let shades = Shades()
	private let picture = UIImageView()
	private var ground = Look.Ground.colors
	private var veil: CGFloat = 0
	private var wanted: Wanted?

	/// The picture is drawn, or gone: the keys over it show as much of it as their letters allow.
	var onDrawn: ((Behind?) -> Void)?
	private(set) var backdrop: Behind?

	override init(frame: CGRect) {
		super.init(frame: frame)
		clipsToBounds = true
		isUserInteractionEnabled = false
		isAccessibilityElement = false
		picture.contentMode = .scaleAspectFill
		for part in [shades, picture] {
			part.frame = bounds
			part.autoresizingMask = [.flexibleWidth, .flexibleHeight]
			addSubview(part)
		}
	}

	@available(*, unavailable)
	required init?(coder: NSCoder) { fatalError("no storyboard here") }

	func show(_ look: Look) {
		let palette = look.palette
		isHidden = look.ground == .colors && palette.top == palette.back
		shades.show([palette.top, palette.back])
		if look.ground != ground { put(nil) }
		(ground, veil) = (look.ground, look.veil)
		fetch()
	}

	override func layoutSubviews() {
		super.layoutSubviews()
		fetch()
	}

	/// Releases the picture that no view shows.
	static func forget() { kept = nil }

	private func put(_ drawn: Drawn?) {
		wanted = drawn?.wanted
		picture.image = drawn?.picture
		backdrop = drawn?.behind
		onDrawn?(backdrop)
	}

	/// The picture that this view needs at its size, or nil while it has none.
	private func need() throws -> Wanted? {
		if ground == .colors || bounds.isEmpty { return nil }
		let scale = min(max(1, traitCollection.displayScale), GroundView.drawn / max(bounds.width, bounds.height))
		guard case .scene(let name) = ground else {
			var photo = Wanted(scene: nil, date: Store.date(Store.pictureFile), veil: veil, size: bounds.size, scale: scale)
			if case .wallpaper(let laid) = ground {
				let screen = UIScreen.main.bounds.size
				(photo.wallpaper, photo.screen) = (laid, CGSize(width: max(screen.width, bounds.width), height: max(screen.height, bounds.height)))
			}
			return photo
		}
		return Wanted(scene: try Store.text("scenes/\(name).txt"), date: nil, veil: 0, size: bounds.size, scale: scale)
	}

	/// Draws the picture aside: a busy Mac took 2.2 s for a photo before the first drawing, and iOS shows its own keyboard
	/// when ours is late. The colors of the theme stand there until then, and only the first keyboard of a process waits.
	private func fetch() {
		do {
			guard let next = try need(), next != wanted else { return }
			if let kept = GroundView.kept, kept.wanted == next { return put(kept) }
			wanted = next
			let file = Store.pictureFile
			Task { [weak self] in
				do {
					let drawn = try await Task.detached(priority: .userInitiated) { try GroundView.draw(next, file) }.value
					guard let drawn else { return }
					GroundView.kept = drawn
					// The user may have chosen something else meanwhile.
					if let self, wanted == next { put(drawn) }
				} catch { Store.log.error("the picture behind the keys is not drawn: \(error)") }
			}
		} catch { Store.log.error("the picture behind the keys is not read: \(error)") }
	}

	/// The picture of a theme for a small keyboard of this size, and what it is behind each key.
	static func scene(_ name: String, size: CGSize, scale: CGFloat) async throws -> (picture: UIImage, behind: Behind)? {
		let wanted = Wanted(scene: try Store.text("scenes/\(name).txt"), date: nil, veil: 0, size: size, scale: scale)
		let file = Store.pictureFile
		return try await Task.detached(priority: .userInitiated) { try GroundView.draw(wanted, file) }.value.map { ($0.picture, $0.behind) }
	}

	private nonisolated static func draw(_ wanted: Wanted, _ file: URL) throws -> Drawn? {
		let size = CGSize(
			width: (wanted.size.width * wanted.scale).rounded(.up), height: (wanted.size.height * wanted.scale).rounded(.up))
		let (width, height) = (Int(size.width), Int(size.height))
		guard
			let context = CGContext(
				data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
				space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
		else { return nil }
		if let text = wanted.scene {
			// The first line of a scene is at the top.
			context.translateBy(x: 0, y: size.height)
			context.scaleBy(x: 1, y: -1)
			SceneDrawing.draw(try ThemeScene(text, width: size.width, height: size.height), in: context, size: size)
		} else {
			guard let photo = read(file) else { return nil }
			context.draw(photo, in: place(photo, wanted, size))
			context.setFillColor(CGColor(gray: 0, alpha: wanted.veil))
			context.fill(CGRect(origin: .zero, size: size))
		}
		guard let image = context.makeImage(), let data = context.data else { return nil }
		let row = context.bytesPerRow
		let pixels = UnsafeBufferPointer(start: data.assumingMemoryBound(to: UInt8.self), count: row * height)
		let behind = Behind(pixels, width: width, height: height, row: row)
		return Drawn(wanted: wanted, picture: UIImage(cgImage: image, scale: wanted.scale, orientation: .up), behind: behind)
	}

	/// Where a photo is drawn, whose rows go up here: over the keyboard alone, or over the whole screen as a wallpaper.
	private nonisolated static func place(_ photo: CGImage, _ wanted: Wanted, _ size: CGSize) -> CGRect {
		let picture = Wallpaper.Size(Double(photo.width), Double(photo.height))
		let keys = Wallpaper.Size(Double(size.width), Double(size.height))
		guard let laid = wanted.wallpaper else {
			let scale = max(size.width / CGFloat(photo.width), size.height / CGFloat(photo.height))
			let whole = CGSize(width: CGFloat(photo.width) * scale, height: CGFloat(photo.height) * scale)
			return CGRect(
				x: (size.width - whole.width) / 2, y: (size.height - whole.height) / 2, width: whole.width, height: whole.height)
		}
		let screen = Wallpaper.Size(Double(wanted.screen.width * wanted.scale), Double(wanted.screen.height * wanted.scale))
		let place = laid.place(picture, screen: screen, keys: keys)
		return CGRect(
			x: place.left, y: keys.height - place.top - place.size.height, width: place.size.width, height: place.size.height)
	}

	/// A color above that goes to another one below.
	private final class Shades: UIView {
		override class var layerClass: AnyClass { CAGradientLayer.self }

		func show(_ tones: [Tone]) { (layer as! CAGradientLayer).colors = tones.map { UIColor($0).cgColor } }
	}

	private nonisolated static func read(_ file: URL) -> CGImage? {
		guard let source = CGImageSourceCreateWithURL(file as CFURL, nil) else { return nil }
		return small(source)
	}

	/// Reads a picture no larger than needed: the whole of a photo would not fit in the memory of a keyboard.
	private nonisolated static func small(_ source: CGImageSource) -> CGImage? {
		let options: [CFString: Any] = [
			kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
			kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: longest
		]
		return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
	}

	/// Some points of a picture, spread over all of it, for who makes a theme of it: four bytes each.
	static func points(_ picture: Data) -> [UInt8]? {
		let side = Tuning.Create.side
		var bytes = [UInt8](repeating: 0, count: side * side * 4)
		guard let source = CGImageSourceCreateWithData(picture as CFData, nil), let image = small(source) else { return nil }
		let isDrawn = bytes.withUnsafeMutableBytes { memory in
			guard
				let context = CGContext(
					data: memory.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
					space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
			else { return false }
			context.interpolationQuality = .high
			context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
			return true
		}
		return isDrawn ? bytes : nil
	}

	/// The picture the keyboard reads, made from a photo; nil when it is none. Nothing of the photo but its points stays:
	/// neither its place nor its date.
	static func prepared(_ photo: Data) -> Data? {
		guard let source = CGImageSourceCreateWithData(photo as CFData, nil), let image = small(source) else { return nil }
		let data = NSMutableData()
		guard let target = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
		CGImageDestinationAddImage(target, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
		return CGImageDestinationFinalize(target) ? data as Data : nil
	}
}
