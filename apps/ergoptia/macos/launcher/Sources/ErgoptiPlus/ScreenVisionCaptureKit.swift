// Sources/ErgoptiPlus/ScreenVisionCaptureKit.swift

// ==============================================================================
// MODULE: Screen Vision ScreenCaptureKit Capture
// DESCRIPTION:
// The macOS 14+ capture of the screen vision worker (ScreenVisionWorker.swift):
// one window or one screen rectangle through SCScreenshotManager. From macOS 15
// CGWindowListCreateImage is obsoleted, so the worker takes this path from macOS
// 14 and keeps the CoreGraphics capture only below it.
//
// FEATURES & RATIONALE:
// 1. Same contract as the CoreGraphics capture: a window without its shadow, or
//    a rectangle of its display, at the display's pixel density, no cursor.
// 2. Guarded: everything is `@available(macOS 14.0, *)`; the caller checks
//    ScreenVisionCaptureKit.isAvailable. The launcher still loads on macOS 11.
// 3. Fail visibly: a refusal, a missing window or a timeout answers nil and the
//    worker reports capture_refused; a failure never falls back to the
//    obsoleted API on macOS 14 and later.
// 4. One-shot worker: the asynchronous API is awaited on a semaphore, which is
//    safe because SCK completes on its own queue, never on the waiting thread.
// ==============================================================================

import CoreGraphics
import Foundation
import ScreenCaptureKit

enum ScreenVisionCaptureKit {
	/// Longest wait for the shareable content and the screenshot together.
	static let timeoutSeconds: Double = 5

	/// True where SCScreenshotManager exists.
	static var isAvailable: Bool {
		if #available(macOS 14.0, *) { return true }
		return false
	}

	/// Captures a window (by CGWindowID) or a rectangle in global points.
	/// - Returns: the image, or nil when ScreenCaptureKit refused or timed out.
	static func capture(windowID: CGWindowID?, rect: CGRect?) -> CGImage? {
		guard #available(macOS 14.0, *) else { return nil }
		return captureImage(windowID: windowID, rect: rect)
	}

	@available(macOS 14.0, *)
	private static func captureImage(windowID: CGWindowID?, rect: CGRect?) -> CGImage? {
		let done = DispatchSemaphore(value: 0)
		var result: CGImage?
		SCShareableContent.getExcludingDesktopWindows(false, onScreenWindowsOnly: true) { content, error in
			guard error == nil, let content = content,
				let (filter, configuration) = target(content, windowID: windowID, rect: rect)
			else {
				done.signal()
				return
			}
			configuration.showsCursor = false
			SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration) { image, _ in
				result = image
				done.signal()
			}
		}
		guard done.wait(timeout: .now() + timeoutSeconds) == .success else { return nil }
		return result
	}

	/// The content filter and its configuration for a window or a rectangle.
	@available(macOS 14.0, *)
	private static func target(_ content: SCShareableContent, windowID: CGWindowID?, rect: CGRect?)
		-> (SCContentFilter, SCStreamConfiguration)?
	{
		let configuration = SCStreamConfiguration()
		if let id = windowID {
			guard let window = content.windows.first(where: { $0.windowID == id }) else { return nil }
			let filter = SCContentFilter(desktopIndependentWindow: window)
			let density = CGFloat(filter.pointPixelScale)
			configuration.width = Int((filter.contentRect.width * density).rounded())
			configuration.height = Int((filter.contentRect.height * density).rounded())
			return (filter, configuration)
		}
		guard let rect = rect, let display = content.displays.first(where: { $0.frame.intersects(rect) })
		else { return nil }
		let filter = SCContentFilter(display: display, excludingWindows: [])
		let density = CGFloat(filter.pointPixelScale)
		// sourceRect is in the display's own point space, top-left origin.
		configuration.sourceRect = CGRect(x: rect.origin.x - display.frame.origin.x,
			y: rect.origin.y - display.frame.origin.y, width: rect.width, height: rect.height)
		configuration.width = Int((rect.width * density).rounded())
		configuration.height = Int((rect.height * density).rounded())
		return (filter, configuration)
	}
}
