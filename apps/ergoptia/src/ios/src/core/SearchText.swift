// apps/ergoptia/src/ios/src/core/SearchText.swift

/// What is typed in a field of a page, its search most often: the keys write there instead of the application.
public final class SearchText: TextTarget {
	public private(set) var before = ""
	public private(set) var after = ""
	public let selected: String? = nil
	/// Called with each change of the text.
	public var onChange: ((String) -> Void)?
	/// Called by Enter, which ends no line here.
	public var onEnter: (() -> Void)?

	/// Whether it is a text and no search: the hotstrings write in it, and Enter begins a line.
	public let isText: Bool

	public init(isText: Bool = false) { self.isText = isText }

	public var text: String { before + after }

	/// The text as a drawn field shows it: the bar of a cursor tells where the keys write now.
	public func shown(isLive: Bool) -> String { isLive ? "\(before)|\(after)" : text }

	/// Takes the place of all there was.
	public func set(_ text: String) {
		(before, after) = (text, "")
		onChange?(text)
	}

	public func insert(_ text: String) {
		if isText {
			before += text
			onChange?(self.text)
			return
		}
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
