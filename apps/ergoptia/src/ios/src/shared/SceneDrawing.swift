// apps/ergoptia/src/ios/src/shared/SceneDrawing.swift

import KeyboardCore
import UIKit

/// Draws the picture of a theme into a context whose top is its first line.
struct SceneDrawing {
	private let scene: ThemeScene
	private let context: CGContext
	private let space = CGColorSpace(name: CGColorSpace.sRGB)!

	private init(_ scene: ThemeScene, _ context: CGContext) { (self.scene, self.context) = (scene, context) }

	/// Covers this size whole.
	static func draw(_ scene: ThemeScene, in context: CGContext, size: CGSize) {
		let place = scene.covering(width: size.width, height: size.height)
		context.saveGState()
		context.translateBy(x: place.left, y: place.top)
		context.scaleBy(x: place.scale, y: place.scale)
		context.setLineCap(.round)
		context.setLineJoin(.round)
		var paint = ThemeScene.Paint.color(.init(tone: .black, alpha: 1))
		SceneDrawing(scene, context).draw(scene.marks, &paint)
		context.restoreGState()
	}

	private func draw(_ marks: [ThemeScene.Mark], _ paint: inout ThemeScene.Paint) {
		for mark in marks {
			switch mark {
			case .paint(let next): paint = next
			case .all: fill(CGPath(rect: CGRect(x: 0, y: 0, width: ThemeScene.width, height: scene.height), transform: nil), paint)
			case .fill(let steps): fill(path(steps), paint)
			case .stroke(let width, let steps):
				context.setLineWidth(width)
				context.addPath(path(steps))
				guard case .color(let shade) = paint else {
					// A gradient fills what the line covers.
					context.replacePathWithStrokedPath()
					fill(context.path!, paint)
					context.beginPath()
					continue
				}
				context.setStrokeColor(SceneDrawing.color(shade))
				context.strokePath()
			case .dots(let dots):
				// One by one, as on Android: two see-through dots that meet are darker there.
				for dot in dots {
					let box = CGRect(x: dot.center.x - dot.radius, y: dot.center.y - dot.radius, width: 2 * dot.radius, height: 2 * dot.radius)
					fill(CGPath(ellipseIn: box, transform: nil), paint)
				}
			case .symbol(let marks, let spots):
				for spot in spots {
					context.saveGState()
					context.translateBy(x: spot.point.x, y: spot.point.y)
					context.rotate(by: spot.angle * .pi / 180)
					context.scaleBy(x: spot.size, y: spot.size)
					var own = paint
					draw(marks, &own)
					context.restoreGState()
				}
			}
		}
	}

	private func fill(_ path: CGPath, _ paint: ThemeScene.Paint) {
		func shaded(_ stops: [ThemeScene.Stop], _ draw: (CGGradient) -> Void) {
			let colors = stops.map { SceneDrawing.color($0.shade) } as CFArray
			guard let gradient = CGGradient(colorsSpace: space, colors: colors, locations: stops.map { CGFloat($0.place) })
			else { return }
			context.saveGState()
			context.addPath(path)
			context.clip()
			draw(gradient)
			context.restoreGState()
		}
		let beyond: CGGradientDrawingOptions = [.drawsBeforeStartLocation, .drawsAfterEndLocation]
		switch paint {
		case .color(let shade):
			context.setFillColor(SceneDrawing.color(shade))
			context.addPath(path)
			context.fillPath()
		case .linear(let from, let to, let stops):
			shaded(stops) {
				context.drawLinearGradient($0, start: CGPoint(x: from.x, y: from.y), end: CGPoint(x: to.x, y: to.y), options: beyond)
			}
		case .radial(let center, let radius, let stops):
			let middle = CGPoint(x: center.x, y: center.y)
			shaded(stops) {
				context.drawRadialGradient($0, startCenter: middle, startRadius: 0, endCenter: middle, endRadius: radius, options: beyond)
			}
		}
	}

	private func path(_ steps: [ThemeScene.Step]) -> CGPath {
		func point(_ at: SIMD2<Double>) -> CGPoint { CGPoint(x: at.x, y: at.y) }
		let path = CGMutablePath()
		for step in steps {
			switch step {
			case .move(let to): path.move(to: point(to))
			case .line(let to): path.addLine(to: point(to))
			case .quad(let by, let to): path.addQuadCurve(to: point(to), control: point(by))
			case .cubic(let one, let two, let to): path.addCurve(to: point(to), control1: point(one), control2: point(two))
			case .close: path.closeSubpath()
			}
		}
		return path
	}

	private static func color(_ shade: ThemeScene.Shade) -> CGColor {
		CGColor(srgbRed: shade.tone.red, green: shade.tone.green, blue: shade.tone.blue, alpha: shade.alpha)
	}
}
