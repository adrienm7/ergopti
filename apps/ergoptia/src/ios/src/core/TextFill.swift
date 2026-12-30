// apps/ergoptia/src/ios/src/core/TextFill.swift

import Foundation

extension String {
	/// A shared text with its word in braces filled: « {word} » (texts.json).
	public func with(_ name: String, _ value: some CustomStringConvertible) -> String {
		replacingOccurrences(of: "{\(name)}", with: value.description)
	}
}
