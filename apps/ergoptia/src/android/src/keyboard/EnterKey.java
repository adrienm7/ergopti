package keyboard;

import android.content.SharedPreferences;
import android.text.InputType;
import android.view.inputmethod.EditorInfo;

/** What Enter does in a field, as its key shows and says it: send, search, go to the next field, or a new line. */
final class EnterKey {

	/** Whether the key shows what it does; whether holding it where it sends writes a new line instead. */
	static final String SIGN = "enterSign",
		HOLD = "enterHold";
	static final EnterKey LINE = new EnterKey(Icons.ENTER, "Entrée", false);
	/** The signs that only this key has. */
	private static final String SEND = "M3.5 5L20.5 12L3.5 19L6.5 12ZM6.5 12H13",
		NEXT_FIELD = "M3 12H16M11 7L16 12L11 17M20 6V18",
		BEFORE_FIELD = "M21 12H8M13 7L8 12L13 17M4 6V18",
		DONE = "M5 12.5L10 17.5L19.5 7";

	final String icon, name;
	/** Whether a long press writes a new line, which the tap does not. */
	final boolean lines;

	private EnterKey(String icon, String name, boolean lines) {
		this.icon = icon;
		this.name = name;
		this.lines = lines;
	}

	/** The key for this field; the usual one where it writes a new line. */
	static EnterKey of(EditorInfo a, SharedPreferences p) {
		int act = a.imeOptions & EditorInfo.IME_MASK_ACTION;
		if ((a.imeOptions & EditorInfo.IME_FLAG_NO_ENTER_ACTION) != 0) return LINE;
		String icon, name;
		switch (act) {
			case EditorInfo.IME_ACTION_SEND:
				icon = SEND;
				name = "Envoyer";
				break;
			case EditorInfo.IME_ACTION_SEARCH:
				icon = Icons.SEARCH;
				name = "Rechercher";
				break;
			case EditorInfo.IME_ACTION_NEXT:
				icon = NEXT_FIELD;
				name = "Champ suivant";
				break;
			case EditorInfo.IME_ACTION_PREVIOUS:
				icon = BEFORE_FIELD;
				name = "Champ précédent";
				break;
			case EditorInfo.IME_ACTION_DONE:
				icon = DONE;
				name = "Terminer";
				break;
			case EditorInfo.IME_ACTION_GO:
				icon = Icons.RIGHT;
				name = "Aller";
				break;
			default:
				return LINE;
		}
		boolean lines = (a.inputType & InputType.TYPE_TEXT_FLAG_MULTI_LINE) != 0 && p.getBoolean(HOLD, true);
		return p.getBoolean(SIGN, true) ? new EnterKey(icon, name, lines) : new EnterKey(Icons.ENTER, LINE.name, lines);
	}
}
