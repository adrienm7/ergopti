package keyboard;

import android.content.Context;
import android.content.SharedPreferences;
import android.text.InputType;
import android.view.inputmethod.EditorInfo;
import java.util.ArrayDeque;
import java.util.Deque;

/** What a dictation writes in the field: each piece said between two pauses, after the text it found there. */
final class Speech {

	/** Signs written as signs, and orders obeyed. */
	static final String SIGNS = "dictationSigns",
		ORDERS = "dictationOrders";
	private static final String ENDS = ".!?";
	/** The pieces that may be taken back one after the other. */
	private static final int MOST = 50;

	private final Context c;
	/** The line before the piece being said, and whether Shift waited for it: 1 for its first letter, 2 for all of it. */
	private String line = "";
	private int shift;
	private boolean lines, plain;
	private String tag;
	private Dictated heard;
	private final Deque<String> written = new ArrayDeque<String>();

	Speech(Context c) {
		this.c = c;
	}

	/** The field that takes the words: one line or several, sentences or an address. */
	void field(EditorInfo a) {
		lines = (a.inputType & InputType.TYPE_TEXT_FLAG_MULTI_LINE) != 0;
		plain = !Mails.field(a) && !Mails.site(a);
		written.clear();
	}

	void begins(String line, int shift) {
		this.line = line;
		// Android waits for the space after a period before it asks for a capital, and that space comes with the words.
		boolean ended =
			plain &&
			!line.isEmpty() &&
			ENDS.indexOf(line.charAt(line.length() - 1)) >= 0 &&
			prefs().getBoolean("caps", Shared.Defaults.CAPS);
		this.shift = ended ? Math.max(1, shift) : shift;
		String now = prefs().getString("dictationLanguage", Shared.Defaults.DICTATION_LANGUAGE);
		if (now.equals(tag)) return;
		tag = now;
		heard = new Dictated(now);
	}

	private SharedPreferences prefs() {
		return Store.prefs(c);
	}

	/** What these words are written as, for now. */
	String text(String said) {
		if (said.isEmpty()) return "";
		SharedPreferences p = prefs();
		String s = p.getBoolean(SIGNS, Shared.Defaults.DICTATION_SIGNS)
			? heard.signed(said, plain && p.getBoolean("caps", Shared.Defaults.CAPS))
			: said;
		// A field of one line would send, or lose, a new line.
		if (!lines) s = s.replaceAll("\\s*\n+", " ");
		if (s.trim().isEmpty() && !s.contains("\n")) return "";
		if (shift == 2) s = Hotstrings.upper(s);
		else if (shift == 1) s = Dictated.raised(s);
		return Dictated.after(line, s);
	}

	/** The piece as it stays, apart from a word that follows it. */
	String ends(String said, String next) {
		String s = text(said);
		if (!s.isEmpty() && !next.isEmpty() && Character.isLetterOrDigit(next.codePointAt(0)) && Apart.wanted(s, next)) s +=
			" ";
		if (!s.isEmpty()) written.push(s);
		if (written.size() > MOST) written.removeLast();
		return s;
	}

	Dictated.Order order(String said) {
		return prefs().getBoolean(ORDERS, Shared.Defaults.DICTATION_ORDERS) ? heard.order(said) : null;
	}

	/** How much « efface ça » removes at the end of this line: the last piece dictated, while it is still there. */
	int takesBack(String now) {
		if (written.isEmpty()) return 0;
		String s = written.pop(),
			end = s.substring(s.lastIndexOf('\n') + 1);
		return now.endsWith(end) ? s.length() : 0;
	}
}
