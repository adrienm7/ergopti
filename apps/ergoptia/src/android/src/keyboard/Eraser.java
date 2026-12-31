package keyboard;

import android.content.SharedPreferences;
import android.view.inputmethod.InputConnection;

/**
 * Backspace beyond one letter: how fast it repeats, when it goes on by words, and the finger that slides from it, which
 * removes one word more at each step to the left and gives them back on its way to the right.
 */
final class Eraser {

	static final String SPEED = "backSpeed",
		WORDS = "backWords",
		SLIDE = "backSlide";
	/** How far a finger goes for each word, in dp. */
	static final int STEP = Shared.Tuning.ERASER_STEP;
	/** The wait between two letters, at first then once the finger clearly stays; after so many of them, words. */
	private static final int SLOW_MS = Shared.Tuning.ERASER_SLOW_MS,
		FAST_MS = 35,
		WORD_MS = 170,
		FAST_AFTER = 12,
		WORDS_AFTER = 30;
	/** What a slide may remove at most: nobody means more, and the application copies it all. */
	private static final int MOST = Shared.Tuning.ERASER_MOST;
	private static final int PERCENT = 100;

	private final Clavier k;
	/** The line before Backspace took its first letter, then all the text the slide started from. */
	private String line = "",
		text;
	/** How much of it is still in the field. */
	private int kept;

	Eraser(Clavier k) {
		this.k = k;
	}

	/** Whether a key that has already repeated n times removes a word this time. */
	static boolean words(SharedPreferences p, int kind, int n) {
		return kind == Board.BACK && n >= WORDS_AFTER && p.getBoolean(WORDS, Shared.Defaults.BACK_WORDS);
	}

	/** How long a key that is no Backspace waits before it acts again, in ms, when it already did n times. */
	static int wait(int n) {
		return n > FAST_AFTER ? FAST_MS : SLOW_MS;
	}

	/** The same for a key of any kind. */
	static int wait(SharedPreferences p, int kind, int n) {
		int ms = words(p, kind, n) ? WORD_MS : wait(n);
		return kind == Board.BACK ? (ms * PERCENT) / p.getInt(SPEED, Shared.Defaults.BACK_SPEED) : ms;
	}

	/** Where the word that ends here begins, with the spaces after it; signs in a row go together. */
	static int start(String t, int from) {
		int i = from;
		while (i > 0 && Character.isWhitespace(t.charAt(i - 1))) i--;
		int end = i;
		while (Words.letterBefore(t, i) < i) i = Words.letterBefore(t, i);
		if (i == end) while (
				i > 0 && !Character.isLetterOrDigit(t.codePointBefore(i)) && !Character.isWhitespace(t.charAt(i - 1))
			)
			i -= Character.charCount(t.codePointBefore(i));
		return i;
	}

	/** A finger lands on Backspace, which is about to remove one letter after this line. */
	void lands(String line) {
		this.line = line;
		text = null;
	}

	/** So many words are gone since the finger landed; none gives everything back, the first letter too. */
	void slides(int words) {
		InputConnection c = k.getCurrentInputConnection();
		if (c == null || k.secret()) return;
		if (text == null) {
			CharSequence s = c.getTextBeforeCursor(MOST, 0);
			if (s == null) return;
			String now = s.toString(),
				last = now.substring(now.lastIndexOf('\n') + 1);
			// The line read before was cut at some length: only its end is compared.
			String gone = "";
			for (int n = 1; n <= Math.min(line.length(), LETTER) && gone.isEmpty() && !last.endsWith(line); n++) {
				String rest = line.substring(0, line.length() - n);
				if (rest.isEmpty() ? last.isEmpty() : last.endsWith(rest)) gone = line.substring(rest.length());
			}
			text = now + gone;
			kept = text.length();
			// The letter comes back first, so that one Undo gives the whole text back.
			if (!gone.isEmpty()) c.commitText(gone, 1);
			k.changing();
		}
		int to = text.length();
		for (int i = 0; i < words && to > 0; i++) to = start(text, to);
		if (to == kept) return;
		c.beginBatchEdit();
		if (to < kept) c.deleteSurroundingText(kept - to, 0);
		else c.commitText(text.substring(kept, to), 1);
		c.endBatchEdit();
		kept = to;
		k.followed();
	}

	/** The longest thing Backspace removes at once, in characters: an emoji made of several. */
	private static final int LETTER = Shared.Tuning.ERASER_LETTER;
}
