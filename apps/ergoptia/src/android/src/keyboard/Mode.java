package keyboard;

import android.content.SharedPreferences;

/** The three ways to show the keyboard, each with its own settings: a narrow screen, then two for a wide one. */
enum Mode {
	NARROW("Fold", "Écran étroit", "compact", 0, 3, Bottom.COMPACT),
	SPLIT("Open", "Deux mains", "compact", 14, 8, Bottom.HANDS),
	WHOLE("Whole", "Fusionné", "compact", 0, 8, Bottom.WIDE);

	/** What ends the names of its settings. */
	final String key;
	final String title;
	/** Its settings until the user changes them. */
	final String shape, row;
	final int gap, side;

	Mode(String key, String title, String shape, int gap, int side, String row) {
		this.key = key;
		this.title = title;
		this.shape = shape;
		this.gap = gap;
		this.side = side;
		this.row = row;
	}

	/** The one a screen shows. */
	static Mode now(SharedPreferences p, boolean wide) {
		return !wide ? NARROW : p.getBoolean("whole", false) ? WHOLE : SPLIT;
	}

	/** Makes this one the choice for wide screens. */
	void use(SharedPreferences p) {
		if (this != NARROW) p.edit()
			.putBoolean("whole", this == WHOLE)
			.apply();
	}

	/** The keys between the hands, and those of the left edge. */
	String center(SharedPreferences p) {
		return this == WHOLE
			? ""
			: p.getString("center" + key, this == SPLIT ? Center.usual(p.getBoolean("digits" + key, true)) : "");
	}

	/** The last row; until the user changes it, it leaves Backspace to the keys between the hands when they have it. */
	String row(SharedPreferences p) {
		return p.getString("row" + key, this == SPLIT && Center.erases(center(p)) ? Bottom.HANDS_FREE : row);
	}

	String edge(SharedPreferences p) {
		return p.getString("edge" + key, this == SPLIT ? Bottom.SIDE : "");
	}

	/** The keys at the right of 0 (Bottom), and the choices for them; between two halves, one keeps the digits in their columns. */
	String zero(SharedPreferences p) {
		return p.getString("zero" + key, zero());
	}

	/** What stands there until the user chooses. */
	String zero() {
		return this == SPLIT ? ZEROS[1] : ZEROS[0];
	}

	static final String[] ZEROS = {
			"",
			Board.OF_LAYOUT + "Minus",
			Board.OF_LAYOUT + "Backquote",
			"selectword",
			"undo,redo",
			"clips,paste",
			"emoji,voice",
		},
		ZERO_NAMES = {
			"Rien, les chiffres s’élargissent",
			"La touche de la disposition à droite du 0",
			"La touche de la disposition à gauche du 1",
			"Sélectionner le mot, puis la phrase",
			"Annuler",
			"Presse-papiers",
			"Emojis",
		};

	String shape(SharedPreferences p) {
		return p.getString("shape" + key, shape);
	}

	/** Where the rightmost column goes (Board.LAST): a letters-only keyboard starts without it. */
	String last(SharedPreferences p) {
		return p.getString("last" + key, !p.getBoolean("dead" + key, true) || compact(p) ? "hide" : "show");
	}

	boolean compact(SharedPreferences p) {
		return shape(p).equals("compact");
	}
}
