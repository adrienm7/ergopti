// apps/ergoptia/src/ios/src/core/EnterKey.swift

/// What Enter does in a field, with its sign and its name: nobody should send a message while asking for a new line
/// (Enter.java). Android writes a new line with a long press where the key sends; iOS gives a keyboard one character for
/// both, and the application decides what it does with it.
public enum EnterKey: String, CaseIterable, Sendable {
	case line, search, send, open, next, done

	/// The symbol of iOS that says it.
	public var symbol: String {
		switch self {
		case .line: return "return.left"
		case .search: return "magnifyingglass"
		case .send: return "paperplane"
		case .open: return "arrow.right.circle"
		case .next: return "arrow.right.to.line"
		case .done: return "checkmark"
		}
	}

	/// What a screen reader says.
	public var name: String {
		switch self {
		case .line: return "Entrée"
		case .search: return "Rechercher"
		case .send: return "Envoyer"
		case .open: return "Ouvrir"
		case .next: return "Champ suivant"
		case .done: return "Terminer"
		}
	}
}
