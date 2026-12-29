// apps/ergoptia/src/ios/src/core/FieldKeys.swift

/// The keys a field asks for: « / » and « .com » beside Space for the address of a site, « @ » and « .com » for that of a
/// person. Space, of no use there, gives them their place, so that no other key moves (FieldKeys.java).
public enum FieldKeys {
	static let end = ".com"
	private static let ends = [".fr", ".org", ".net", ".eu", ".be", ".ch", ".ca"]
	/// How wide each one is, in keys and as a share of Space, which keeps the larger half; none on a Space too narrow.
	static let (width, share): (Float, Float) = (1.1, 0.27)
	static let least: Float = 2

	/// What stands at the left of Space in this field, or nil for a text like another.
	static func first(_ field: FieldKind) -> String? {
		switch field {
		case .address: return "/"
		case .mail: return "@"
		case .text, .search, .numbers: return nil
		}
	}

	/// What a long press on a key that writes this text gives besides, its own text first; nothing for the others.
	static func choices(_ text: String) -> [String] { text == end ? [end] + ends : [] }
}
