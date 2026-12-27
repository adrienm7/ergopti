package keyboard;

import android.os.SystemClock;

/**
 * When each step of the first opening began and ended, since the process of the keyboard started. A few numbers, kept once,
 * that tools/measure-opening.cjs reads from inside a real Android: a computer tells nothing of a cold phone.
 */
final class Opening {

	/** The steps, in the order they are met; those after DRAWN go on threads of their own. */
	static final int CREATED = 0,
		VIEW = 1,
		SHOWN = 2,
		DRAWN = 3,
		HOTSTRINGS = 4,
		LEARNED = 5,
		EMOJIS = 6,
		WORDS = 7;
	static final String[] NAMES = { "created", "view", "shown", "drawn", "hotstrings", "learned", "emojis", "words" };

	private static final long[] BEGAN = new long[NAMES.length],
		ENDED = new long[NAMES.length];

	private Opening() {}

	/** Only the first time counts: later ones are not an opening. */
	static void begins(int step) {
		if (BEGAN[step] == 0) BEGAN[step] = SystemClock.elapsedRealtimeNanos();
	}

	static void ends(int step) {
		if (ENDED[step] == 0) ENDED[step] = SystemClock.elapsedRealtimeNanos();
	}

	/** Each step that ended, « name began ended », in microseconds since the first one began. */
	static String told() {
		StringBuilder b = new StringBuilder();
		for (int i = 0; i < NAMES.length; i++) if (ENDED[i] != 0) b.append(b.length() == 0 ? "" : ";")
			.append(NAMES[i])
			.append(' ')
			.append((BEGAN[i] - BEGAN[CREATED]) / 1000)
			.append(' ')
			.append((ENDED[i] - BEGAN[CREATED]) / 1000);
		return b.toString();
	}
}
