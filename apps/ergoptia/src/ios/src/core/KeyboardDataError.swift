// apps/ergoptia/src/ios/src/core/KeyboardDataError.swift

/// Data of the app that cannot be read: the message says which and why.
public struct KeyboardDataError: Error, CustomStringConvertible {
	public let description: String

	public init(_ description: String) { self.description = description }
}
