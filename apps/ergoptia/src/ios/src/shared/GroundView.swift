// apps/ergoptia/src/ios/src/shared/GroundView.swift

import ImageIO
import KeyboardCore
import UIKit
import UniformTypeIdentifiers

/// What stands behind the keys: the colors of the theme, or the user's picture under a veil that darkens it. The picture
/// lies in the folder that the app and the keyboard share, already small: decoded, it takes four bytes for each of its
/// points.
final class GroundView: UIView {
	/// The longest side of the picture: at most 6.5 MB once decoded, whatever the photo was.
	private nonisolated static let longest = 1280
	private static let quality = 0.85

	/// The picture of the last view, for the next one: iOS makes a keyboard anew at each opening.
	private static var kept: (date: Date?, picture: UIImage)?

	private let shades = Shades()
	private let picture = UIImageView()
	private let veil = UIView()
	/// Whether the user has a picture behind the keys.
	private var hasPicture = false

	override init(frame: CGRect) {
		super.init(frame: frame)
		clipsToBounds = true
		isUserInteractionEnabled = false
		isAccessibilityElement = false
		picture.contentMode = .scaleAspectFill
		veil.backgroundColor = .black
		for part in [shades, picture, veil] {
			part.frame = bounds
			part.autoresizingMask = [.flexibleWidth, .flexibleHeight]
			addSubview(part)
		}
	}

	@available(*, unavailable)
	required init?(coder: NSCoder) { fatalError("no storyboard here") }

	func show(_ look: Look) {
		let palette = look.palette
		isHidden = !look.hasPicture && palette.top == palette.back
		shades.show([palette.top, palette.back])
		veil.alpha = look.veil
		hasPicture = look.hasPicture
		if !hasPicture { put(nil) } else if picture.image == nil { fetch() }
	}

	/// Releases the picture that no view shows.
	static func forget() { kept = nil }

	private func put(_ image: UIImage?) {
		picture.image = image
		// The colors alone are not darkened while the picture is read.
		veil.isHidden = image == nil
	}

	/// Reads the picture aside: a busy Mac took 2.2 s for it before the first drawing, and iOS shows its own keyboard when
	/// ours is late. The colors of the theme stand there until it is read, and only the first keyboard of a process waits.
	private func fetch() {
		let (file, date) = (Store.pictureFile, Store.date(Store.pictureFile))
		if let kept = GroundView.kept, kept.date == date { return put(kept.picture) }
		put(nil)
		Task { [weak self] in
			let image = await Task.detached(priority: .userInitiated) { GroundView.read(file) }.value
			guard let image else { return }
			GroundView.kept = (date, image)
			// The user may have taken the picture away meanwhile.
			if let self, hasPicture { put(image) }
		}
	}

	/// A color above that goes to another one below.
	private final class Shades: UIView {
		override class var layerClass: AnyClass { CAGradientLayer.self }

		func show(_ tones: [Tone]) { (layer as! CAGradientLayer).colors = tones.map { UIColor($0).cgColor } }
	}

	private nonisolated static func read(_ file: URL) -> UIImage? {
		guard let source = CGImageSourceCreateWithURL(file as CFURL, nil) else { return nil }
		return small(source).map { UIImage(cgImage: $0) }
	}

	/// Reads a picture no larger than needed: the whole of a photo would not fit in the memory of a keyboard.
	private nonisolated static func small(_ source: CGImageSource) -> CGImage? {
		let options: [CFString: Any] = [
			kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
			kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: longest
		]
		return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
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
