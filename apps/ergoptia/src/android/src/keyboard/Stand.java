package keyboard;

import android.content.SharedPreferences;

/**
 * Where the keyboard stands: across the screen, pushed to one side for one hand, or in a floating window. A narrow and a
 * wide screen each remember their own place; until the user chooses on the wide one, it does as the narrow one.
 */
final class Stand {

	/** The settings, each ended by NARROW or WIDE. */
	static final String WHERE = "stand",
		SIDE_WIDTH = "standWidth",
		FLOAT_WIDTH = "floatWidth",
		FLOAT_KEYS = "floatKeys",
		FLOAT_X = "floatX",
		FLOAT_Y = "floatY";
	static final String NARROW = "Fold",
		WIDE = "Open";
	static final String FULL = "full",
		LEFT = "left",
		RIGHT = "right",
		FLOAT = "float";
	static final String[] PLACES = { FULL, LEFT, RIGHT, FLOAT },
		NAMES = { "Toute la largeur", "À gauche", "À droite", "Flottant" };
	private static final String[] ALL = { WHERE, SIDE_WIDTH, FLOAT_WIDTH, FLOAT_KEYS, FLOAT_X, FLOAT_Y };
	/** Widths in dp: narrower, a key is too small for a finger; wider, it is the whole keyboard of a wide screen again. */
	static final int LEAST = 264,
		MOST = 560;
	/** The height of the keys of a floating keyboard, in percent of the usual one. */
	static final int KEYS_LEAST = 60,
		KEYS_MOST = 150;
	/** The place of a floating keyboard, from 0 at the left or at the top to this. */
	static final int END = 1000;
	/** What stays beside a keyboard for one hand: its buttons, wide enough for a finger, in dp. */
	static final int BESIDE = 56;
	private static final int SIDE_NARROW = 320,
		SIDE_WIDE = 380,
		FLOAT_NARROW = 300,
		FLOAT_OPEN = 360,
		KEYS_USUAL = 85,
		X_USUAL = 500,
		Y_USUAL = 850;

	private final SharedPreferences p;
	final boolean wide;

	Stand(SharedPreferences p, boolean wide) {
		this.p = p;
		this.wide = wide;
	}

	private String own(String name) {
		return name + (wide ? WIDE : NARROW);
	}

	/** The setting to read: that of this screen, or that of the narrow one until this one has its own. */
	private String from(String name) {
		return p.contains(own(name)) ? own(name) : name + NARROW;
	}

	private int number(String name, int usual, int least, int most) {
		return Math.max(least, Math.min(most, p.getInt(from(name), usual)));
	}

	String where() {
		String w = p.getString(from(WHERE), FULL);
		return java.util.Arrays.asList(PLACES).contains(w) ? w : FULL;
	}

	boolean floats() {
		return where().equals(FLOAT);
	}

	int sideWidth() {
		return number(SIDE_WIDTH, wide ? SIDE_WIDE : SIDE_NARROW, LEAST, MOST);
	}

	int floatWidth() {
		return number(FLOAT_WIDTH, wide ? FLOAT_OPEN : FLOAT_NARROW, LEAST, MOST);
	}

	int floatKeys() {
		return number(FLOAT_KEYS, KEYS_USUAL, KEYS_LEAST, KEYS_MOST);
	}

	int floatX() {
		return number(FLOAT_X, X_USUAL, 0, END);
	}

	int floatY() {
		return number(FLOAT_Y, Y_USUAL, 0, END);
	}

	void use(String where) {
		p.edit().putString(own(WHERE), where).apply();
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

	/** Whether this screen has a choice of its own. */
	boolean chosen() {
		for (String name : ALL) if (p.contains(own(name))) return true;
		return false;
	}

	/** Forgets the choices of this screen: the usual place on a narrow one, that of the narrow one on a wide one. */
	void forget() {
		SharedPreferences.Editor e = p.edit();
		for (String name : ALL) e.remove(own(name));
		e.apply();
	}

	/** The width of the keys on a screen this wide, both in the same unit, `dp` telling how many make one dp. */
	float width(float screen, float dp) {
		String where = where();
		if (where.equals(FULL)) return screen;
		if (where.equals(FLOAT)) return Math.min(screen, floatWidth() * dp);
		return Math.min(screen - BESIDE * dp, sideWidth() * dp);
	}
}
