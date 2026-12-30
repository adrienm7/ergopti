package keyboard;

import android.text.InputType;
import android.view.inputmethod.EditorInfo;

/** What Enter does in a field, with its sign and its name: nobody should send a message while asking for a new line. */
final class Enter {

	static final String ON = "enterSign";
	/** A new line, or the plain key. */
	static final Enter LINE = new Enter(Icons.ENTER, "Entrée", false);

	final String icon, name;
	/** Whether a long press writes a new line, that the key alone does not. */
	final boolean lineHeld;

	private Enter(String icon, String name, boolean lineHeld) {
		this.icon = icon;
		this.name = name;
		this.lineHeld = lineHeld;
	}

	/** The action of the field that Enter does instead of a new line, or 0. */
	static int action(EditorInfo a) {
		if (a == null || (a.imeOptions & EditorInfo.IME_FLAG_NO_ENTER_ACTION) != 0) return 0;
		int act = a.imeOptions & EditorInfo.IME_MASK_ACTION;
		return act == EditorInfo.IME_ACTION_NONE ? 0 : act;
	}

	static Enter of(EditorInfo a) {
		boolean lines =
			a != null &&
			(a.inputType & InputType.TYPE_MASK_CLASS) == InputType.TYPE_CLASS_TEXT &&
			(a.inputType & InputType.TYPE_TEXT_FLAG_MULTI_LINE) != 0;
		switch (action(a)) {
			case EditorInfo.IME_ACTION_SEARCH:
				return new Enter(Icons.SEARCH, "Rechercher", lines);
			case EditorInfo.IME_ACTION_SEND:
				return new Enter(Icons.SEND, "Envoyer", lines);
			case EditorInfo.IME_ACTION_GO:
				return new Enter(Icons.GO, "Ouvrir", lines);
			case EditorInfo.IME_ACTION_NEXT:
				return new Enter(Icons.TO_END, "Champ suivant", lines);
			case EditorInfo.IME_ACTION_PREVIOUS:
				return new Enter(Icons.TO_START, "Champ précédent", lines);
			case EditorInfo.IME_ACTION_DONE:
				return new Enter(Icons.DONE, "Terminer", lines);
			default:
				return LINE;
		}
	}
}
