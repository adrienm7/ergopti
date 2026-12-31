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
		WORDS_AFTER = "backWordsAfter",
		SLIDE = "backSlide";
	/** How far a finger goes for each word, in dp. */
	static final int STEP = Shared.Tuning.ERASER_STEP;
	/** The wait before a held key acts again for the first time. */
	static final int FIRST_MS = Shared.Tuning.ERASER_FIRST_MS;
	/** The wait between two letters, at first then once the finger clearly stays, and between two words. */
	private static final int SLOW_MS = Shared.Tuning.ERASER_SLOW_MS,
		FAST_MS = Shared.Tuning.ERASER_FAST_MS,
		FAST_AFTER = Shared.Tuning.ERASER_FAST_AFTER,
		WORD_MS = Shared.Tuning.ERASER_WORD_MS;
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

	/** Whether a key held for so many ms removes a word this time. */
	static boolean words(SharedPreferences p, int kind, long held) {
		return kind == Board.BACK && p.getBoolean(WORDS, Shared.Defaults.BACK_WORDS) && held >= wordsAfter(p);
	}

	private static int wordsAfter(SharedPreferences p) {
		return p.getInt(WORDS_AFTER, Shared.Defaults.BACK_WORDS_AFTER);
	}

	/**
	 * How long a held key waits before it acts again, in ms.
	 *
	 * @param n How many times it already did.
	 * @param held For how many ms it is down.
	 * @param word Whether a word just went. A field that shows no text gives one letter instead, and keeps their pace.
	 */
	static long wait(SharedPreferences p, int kind, int n, long held, boolean word) {
		int ms = word ? WORD_MS : n > FAST_AFTER || words(p, kind, held) ? FAST_MS : SLOW_MS;
		if (kind != Board.BACK) return ms;
		long wait = (ms * PERCENT) / p.getInt(SPEED, Shared.Defaults.BACK_SPEED);
		// The words come when they were asked for, not at the letter after.
		long left = wordsAfter(p) - held;
		return left > 0 && p.getBoolean(WORDS, Shared.Defaults.BACK_WORDS) ? Math.min(wait, left) : wait;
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
