// apps/ergoptia/src/ios/src/core/Happening.swift

/// What may be felt and heard, by the name feedback.json gives it; those that iOS never tells a keyboard are left out.
public enum Happening: String, CaseIterable, Sendable {
	case impossible
	case signRefused = "sign_refused"
	case correctionUndone = "correction_undone"
	case correctionMade = "correction_made"
	case correctionAccepted = "correction_accepted"
	case magicNothing = "magic_nothing"
	case hotstringPersonal = "hotstring_personal"
	case hotstringBuiltin = "hotstring_builtin"
	case completionChosen = "completion_chosen"
	case wordDrawn = "word_drawn"
	case layoutChanged = "layout_changed"
	case copied, pasted
	case layerChanged = "layer_changed"
	case gestureDone = "gesture_done"
	case holdOpened = "hold_opened"
	case holdChosen = "hold_chosen"
	case keySlid = "key_slid"
	case wordStep = "word_step"
	case cursorMoved = "cursor_moved"
	case signWritten = "sign_written"
	case backHeld = "back_held"
	case magic, enter, space, back, shift, sign, bar, letter
}

extension KeyKind {
	/// What a key of this kind is when it goes down.
	/// - Parameter text: What it writes, nil when that is not known yet.
	public func happening(writing text: String?) -> Happening {
		switch self {
		case .space: return .space
		case .back, .word, .delete, .deleteWord: return .back
		case .enter: return .enter
		case .star: return .magic
		case .text: return .sign
		case .character: return text?.unicodeScalars.first?.isLetter ?? true ? .letter : .sign
		default: return .shift
		}
	}
}
