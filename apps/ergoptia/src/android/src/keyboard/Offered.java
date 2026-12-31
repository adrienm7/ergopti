package keyboard;

import android.content.SharedPreferences;

/**
 * How long the bar offers what was copied last, a text, a picture or a screenshot: until it is used, refused, replaced by
 * a newer one or too old, whatever closes the keyboard (offered.cases.json).
 */
final class Offered {

	/** The setting of how many minutes the last copy is offered. */
	static final String MINUTES = "offerMinutes";
	/** The moment of the last copy used or refused: neither it nor any before it is offered again. */
	static final String UNTIL = "offeredUntil";

	enum Form {
		NONE,
		FULL,
		/** A drawing alone, after the words. */
		SMALL,
	}

	private Offered() {}

	/** How long a copy is offered. */
	static long life(SharedPreferences p, boolean sensitive) {
		return sensitive
			? Shared.Clipboard.FRESH_MS
			: p.getInt(MINUTES, Shared.Defaults.OFFER_MINUTES) * (long) ClipLimits.MINUTE_MS;
	}

	/** Whether a copy of this moment is still to be offered. */
	static boolean lives(SharedPreferences p, long at, boolean sensitive) {
		return at > p.getLong(UNTIL, 0) && ClipTimes.now() - at < life(p, sensitive);
	}

	/**
	 * @param begun Whether a key wrote in this field since it was entered.
	 * @param empty Whether the field holds nothing.
	 */
	static Form form(boolean lives, boolean begun, boolean empty) {
		return !lives ? Form.NONE : begun && !empty ? Form.SMALL : Form.FULL;
	}

	/** The copy of this moment was used or refused. */
	static void close(SharedPreferences p, long at) {
		if (at > p.getLong(UNTIL, 0)) p.edit().putLong(UNTIL, at).apply();
	}
}
