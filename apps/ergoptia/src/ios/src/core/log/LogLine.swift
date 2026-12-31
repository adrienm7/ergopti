// apps/ergoptia/src/ios/src/core/log/LogLine.swift

import Foundation

/// One line of a file of logs: an object of JSON whose fields keep the order they are given in, the kind first. Android
/// writes the same ones (packages/features/touch-keyboard/docs/logs.md).
public struct LogLine: Sendable {
	private var text: String

	public init(_ kind: String) { text = "{\"k\":\(LogLine.quoted(kind))" }

	/// The line, with its end.
	public var written: String { text + "}\n" }

	private mutating func add(_ name: String, raw value: String) { text += ",\(LogLine.quoted(name)):\(value)" }

	public mutating func add(_ name: String, _ value: String) { add(name, raw: LogLine.quoted(value)) }
	public mutating func add(_ name: String, _ value: Int) { add(name, raw: String(value)) }
	public mutating func add(_ name: String, _ values: [Item]) { add(name, raw: Item.list(values).json) }
	public mutating func add(_ name: String, _ values: [(String, Item)]) {
		add(name, raw: "{" + values.map { "\(LogLine.quoted($0.0)):\($0.1.json)" }.joined(separator: ",") + "}")
	}

	/// What a list holds.
	public enum Item: Sendable {
		case text(String)
		case whole(Int)
		case flag(Bool)
		/// A measure, with so many decimals at most.
		case measure(Double, decimals: Int)
		case list([Item])

		fileprivate var json: String {
			switch self {
			case .text(let text): return LogLine.quoted(text)
			case .whole(let number): return String(number)
			case .flag(let flag): return String(flag)
			case .measure(let number, let decimals): return LogLine.rounded(number, decimals)
			case .list(let items): return "[" + items.map(\.json).joined(separator: ",") + "]"
			}
		}
	}

	/// A number without the zeros that end it. What is no number, as a pressure no screen measured, is 0.
	private static func rounded(_ number: Double, _ decimals: Int) -> String {
		guard number.isFinite else { return "0" }
		let scale = pow(10, Double(decimals))
		let near = (number * scale).rounded() / scale
		return near == near.rounded() ? String(Int(near)) : String(near)
	}

	private static func quoted(_ text: String) -> String {
		var out = "\""
		for scalar in text.unicodeScalars {
			switch scalar {
			case "\"": out += "\\\""
			case "\\": out += "\\\\"
			case "\n": out += "\\n"
			// The other controls, and the two ends of a line that a reader by lines would cut at.
			case _ where scalar.value < 0x20 || scalar.value == 0x2028 || scalar.value == 0x2029:
				out += "\\u" + String(repeating: "0", count: 4 - String(scalar.value, radix: 16).count) + String(scalar.value, radix: 16)
			default: out.unicodeScalars.append(scalar)
			}
		}
		return out + "\""
	}
}
