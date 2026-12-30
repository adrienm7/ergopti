// apps/ergoptia/src/ios/src/core/SearchText.swift

/// What is typed in the search of a page: the keys write there instead of the application.
public final class SearchText: TextTarget {
	public private(set) var before = ""
	public private(set) var after = ""
	public let selected: String? = nil
	/// Called with each change of the text.
	public var onChange: ((String) -> Void)?
	/// Called by Enter, which ends no line here.
	public var onEnter: (() -> Void)?

	public init() {}

	public var text: String { before + after }

	public func insert(_ text: String) {
		let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
		before += lines.joined()
		if lines.count > 1 { onEnter?() } else { onChange?(self.text) }
	}

	public func deleteBackward() {
		if before.popLast() != nil { onChange?(text) }
	}

	public func move(_ characters: Int) {
		let text = text
		let at = text.index(text.startIndex, offsetBy: min(max(before.count + characters, 0), text.count))
		(before, after) = (String(text[..<at]), String(text[at...]))
		onChange?(text)
	}
}
