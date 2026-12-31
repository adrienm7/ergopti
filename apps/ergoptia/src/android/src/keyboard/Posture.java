package keyboard;

import android.content.Context;

/** How the screen is held, each way with its own mode: upright, on its side, or unfolded, which a tablet always is. */
enum Posture {
	UPRIGHT,
	LYING,
	UNFOLDED;

	/** What ends the names of its settings. */
	final String end = Shared.Modes.POSTURES_END[ordinal()];

	/** The one whose choice it has until it has its own, or null. */
	Posture follows() {
		String id = Shared.Modes.POSTURES_FOLLOWS[ordinal()];
		return id.isEmpty() ? null : values()[java.util.Arrays.asList(Shared.Modes.POSTURES_ID).indexOf(id)];
	}

	boolean wide() {
		return this != UPRIGHT;
	}

	/**
	 * @param width What the keyboard may take across the screen, in dp.
	 * @param least The least side of the screen, which tells a phone on its side from an unfolded one.
	 */
	static Posture of(float width, float least) {
		return width < Store.WIDE ? UPRIGHT : least < Store.WIDE ? LYING : UNFOLDED;
	}

	static Posture of(Context c, float width) {
		return of(width, c.getResources().getConfiguration().smallestScreenWidthDp);
	}

	/** That of the whole screen. */
	static Posture of(Context c) {
		return of(c, c.getResources().getConfiguration().screenWidthDp);
	}
}
