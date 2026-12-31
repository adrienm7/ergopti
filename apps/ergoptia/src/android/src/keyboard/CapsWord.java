package keyboard;

import android.os.SystemClock;

/**
 * CapsWord, as on the computers: the letters of one word come in capitals, then it ends by itself on a delimiter or
 * after a pause (caps_word.json, the computers' defaults). The other signs of the word, a hyphen or a digit, pass as
 * they are and keep it on.
 */
final class CapsWord {

	private boolean on;
	private long at;

	boolean on() {
		if (on && SystemClock.uptimeMillis() - at >= Shared.CapsWord.IDLE_SECONDS * 1000L) on = false;
		return on;
	}

	void toggle() {
		on = !on();
		at = SystemClock.uptimeMillis();
	}

	void stop() {
		on = false;
	}

	/** What the key writes: in capitals while CapsWord holds; a delimiter ends it and passes as it is. */
	String apply(String v) {
		if (!on()) return v;
		for (String end : Shared.CapsWord.ENDS)
			if (v.contains(end)) {
				on = false;
				return v;
			}
		at = SystemClock.uptimeMillis();
		return Hotstrings.upper(v);
	}
}
