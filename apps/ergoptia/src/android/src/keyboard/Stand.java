package keyboard;

import android.content.SharedPreferences;

/**
 * Where the keyboard stands: across the screen, pushed to one side for one hand, or in a floating window. Each posture
 * remembers its own mode and widths; until the user chooses there, it does as the posture it follows.
 */
final class Stand {

	/** The settings, each ended as those of the posture. */
	static final String WHERE = "stand",
		SIDE_WIDTH = "standWidth",
		FLOAT_WIDTH = "floatWidth",
		FLOAT_KEYS = "floatKeys",
		FLOAT_X = "floatX",
		FLOAT_Y = "floatY";
	/** Where the keys stand; the last is also what a version before the modes stored for the whole width. */
	static final String LEFT = Modes.LEFT,
		RIGHT = Modes.RIGHT,
		FLOAT = Modes.FLOAT,
		THUMBS = Modes.THUMBS,
		FULL = "full";
	private static final String[] ALL = { WHERE, SIDE_WIDTH, FLOAT_WIDTH, FLOAT_KEYS, FLOAT_X, FLOAT_Y };
	/** Widths in dp: narrower, a key is too small for a finger; wider, it is the whole keyboard of a wide screen again. */
	static final int LEAST = Shared.Modes.SIZES_LEAST,
		MOST = Shared.Modes.SIZES_MOST;
	/** The height of the keys of a floating keyboard, in percent of the usual one. */
	static final int KEYS_LEAST = Shared.Modes.SIZES_KEYS_LEAST,
		KEYS_MOST = Shared.Modes.SIZES_KEYS_MOST;
	/** The place of a floating keyboard, from 0 at the left or at the top to this. */
	static final int END = Shared.Modes.SIZES_END;
	/** What stays beside a keyboard for one hand: its buttons, wide enough for a finger, in dp. */
	static final int BESIDE = Shared.Modes.SIZES_BESIDE;

	private final SharedPreferences p;
	final Posture posture;

	Stand(SharedPreferences p, Posture posture) {
		this.p = p;
		this.posture = posture;
	}

	private String own(String name) {
		return name + posture.end;
	}

	/** The setting to read: that of this posture, or that of the first one it follows which has its own. */
	private String from(String name) {
		Posture q = posture;
		while (!p.contains(name + q.end) && q.follows() != null) q = q.follows();
		return name + q.end;
	}

	private int number(String name, int usual, int least, int most) {
		return Math.max(least, Math.min(most, p.getInt(from(name), usual)));
	}

	String mode() {
		return Modes.of(p, posture);
	}

	/** The place of the panel. The halves of a wide screen are the mode of its keys (Mode): the panel is whole. */
	String where() {
		String m = mode();
		return m.equals(Modes.STANDARD) || (m.equals(THUMBS) && posture.wide()) ? FULL : m;
	}

	/** Whether a place takes the whole width. */
	static boolean across(String where) {
		return where.equals(FULL) || where.equals(THUMBS);
	}

	boolean floats() {
		return where().equals(FLOAT);
	}

	int sideWidth() {
		return number(
			SIDE_WIDTH,
			posture.wide() ? Shared.Modes.SIZES_SIDE_WIDE : Shared.Modes.SIZES_SIDE_NARROW,
			LEAST,
			MOST
		);
	}

	int floatWidth() {
		return number(
			FLOAT_WIDTH,
			posture.wide() ? Shared.Modes.SIZES_FLOAT_WIDE : Shared.Modes.SIZES_FLOAT_NARROW,
			LEAST,
			MOST
		);
	}

	int floatKeys() {
		return number(FLOAT_KEYS, Shared.Modes.SIZES_KEYS_USUAL, KEYS_LEAST, KEYS_MOST);
	}

	int floatX() {
		return number(FLOAT_X, Shared.Modes.SIZES_X, 0, END);
	}

	int floatY() {
		return number(FLOAT_Y, Shared.Modes.SIZES_Y, 0, END);
	}

	/** Chooses the mode of this posture. */
	void use(String mode) {
		p.edit().putString(own(WHERE), mode).apply();
	}

	void set(String name, int value) {
		p.edit().putInt(own(name), value).apply();
	}

	/** Keeps a floating keyboard where the finger left it, in one change. */
	void keep(int x, int y, int width, int keys) {
		p.edit()
			.putInt(own(FLOAT_X), x)
			.putInt(own(FLOAT_Y), y)
			.putInt(own(FLOAT_WIDTH), width)
			.putInt(own(FLOAT_KEYS), keys)
			.apply();
	}

	/** Whether this posture has a choice of its own. */
	boolean chosen() {
		for (String name : ALL) if (p.contains(own(name))) return true;
		return false;
	}

	/** Forgets the choices of this posture, which then does as the one it follows. */
	void forget() {
		SharedPreferences.Editor e = p.edit();
		for (String name : ALL) e.remove(own(name));
		e.apply();
	}

	/** The width of the keys on a screen this wide, both in the same unit, `dp` telling how many make one dp. */
	float width(float screen, float dp) {
		String where = where();
		if (across(where)) return screen;
		if (where.equals(FLOAT)) return Math.min(screen, floatWidth() * dp);
		return Math.min(screen - BESIDE * dp, sideWidth() * dp);
	}
}
