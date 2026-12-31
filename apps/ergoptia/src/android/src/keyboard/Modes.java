package keyboard;

import android.content.SharedPreferences;
import java.util.Arrays;

/** Which mode of the shared list (Shared.Modes) a posture shows, and what splitting a narrow keyboard asks of its keys. */
final class Modes {

	static final String STANDARD = Shared.Modes.MODES_ID[0],
		LEFT = Shared.Modes.MODES_ID[1],
		RIGHT = Shared.Modes.MODES_ID[2],
		THUMBS = Shared.Modes.MODES_ID[3],
		FLOAT = Shared.Modes.MODES_ID[4];

	private Modes() {}

	/** Whether the keyboard has the whole width, its two halves together or apart. */
	private static boolean across(String mode) {
		return mode.equals(STANDARD) || mode.equals(THUMBS);
	}

	/** The mode of a posture. One that chose none has that of the posture it follows, unless both take the whole width. */
	static String of(SharedPreferences p, Posture now) {
		String usual = now.wide()
			? p.getBoolean(Mode.WHOLE_SETTING, false)
				? STANDARD
				: THUMBS
			: p.getInt("gap" + now.end, 0) > 0
				? THUMBS
				: STANDARD;
		for (Posture q = now; q != null; q = q.follows()) {
			if (!p.contains(Stand.WHERE + q.end)) continue;
			String own = p.getString(Stand.WHERE + q.end, Stand.FULL);
			if (own.equals(Stand.FULL)) return usual;
			if (!Arrays.asList(Shared.Modes.MODES_ID).contains(own)) continue;
			return across(own) && q.wide() != now.wide() ? usual : own;
		}
		return usual;
	}

	/**
	 * The free columns between the halves of a narrow keyboard, or 0 when its keys would get too small.
	 *
	 * @param width What the keys share, in dp.
	 * @param columns How many the board has when it is whole.
	 * @param cut The part of the width the user leaves free, in percent, or 0 for the usual gap.
	 */
	static float gap(double width, double columns, int cut) {
		double most = width / Shared.Tuning.KEYBOARD_KEY_LEAST - columns,
			wanted = cut > 0 ? (columns * cut) / (100 - cut) : Shared.Modes.THUMBS_GAP;
		return most < Shared.Modes.THUMBS_LEAST ? 0 : (float) Math.max(Shared.Modes.THUMBS_LEAST, Math.min(most, wanted));
	}

	/** The part of the width the usual gap leaves free, in percent, on a board of so many columns. */
	static int cut(double columns) {
		return percent(Shared.Modes.THUMBS_GAP, columns);
	}

	/** The same for the thinnest gap. */
	static int leastCut(double columns) {
		return percent(Shared.Modes.THUMBS_LEAST, columns);
	}

	private static int percent(double gap, double columns) {
		return (int) Math.floor((100 * gap) / (columns + gap) + .5);
	}

	/** Whether keys that share this width are narrower than a finger hits well. */
	static boolean small(double width, double columns) {
		return width < columns * Shared.Tuning.KEYBOARD_KEY_LEAST;
	}
}
