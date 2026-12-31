package keyboard;

import android.content.SharedPreferences;

/** The three ways to show the keyboard, each with its own settings: a narrow screen, then two for a wide one. */
enum Mode {
	NARROW("Fold", "Écran étroit", "compact", 0, Bottom.COMPACT),
	SPLIT("Open", "Deux mains", "compact", 14, Bottom.HANDS),
	WHOLE("Whole", "Fusionné", "compact", 0, Bottom.WIDE);

	/** What ends the names of its settings. */
	final String key;
	final String title;
	/** Its settings until the user changes them. */
	final String shape, row;
	final int gap;

	Mode(String key, String title, String shape, int gap, String row) {
		this.key = key;
		this.title = title;
		this.shape = shape;
		this.gap = gap;
		this.row = row;
	}

	/** A setting of a wide screen that follows the narrow one. */
	static final String AS_NARROW = "as-narrow";

	/** A setting of the shape: a wide screen has the choice of the narrow one until it makes its own. */
	private String read(SharedPreferences p, String name, String usual) {
		String own = p.getString(name + key, this == NARROW ? usual : AS_NARROW);
		return own.equals(AS_NARROW) ? NARROW.read(p, name, usual) : own;
	}

	/** Whether the row of digits is shown; a wide screen follows the narrow one until the user chooses. */
	boolean digits(SharedPreferences p) {
		return p.getBoolean("digits" + key, this == NARROW || NARROW.digits(p));
	}

	String middle(SharedPreferences p) {
		return read(p, "middle", Board.MIDDLE[0]);
	}

	/** The column past the last letters: nothing, or one of BEYONDS. */
	String beyond(SharedPreferences p) {
		return read(p, "beyond", BEYONDS[0]);
	}

	static final String[] BEYONDS = { "", Board.AS_KEYBOARD, "undo,back,word,delete", "undo,up,down,delete" },
		BEYOND_NAMES = {
			"Aucune",
			"Comme sur un clavier : la touche suivante, Effacer, Entrée, Supprimer",
			"Annuler et effacer : caractère, mot, à droite",
			"Annuler, flèches et Supprimer",
		};
	static final String[] EDGES = { "", Board.AS_KEYBOARD, Bottom.SIDE, Bottom.SIDE_CLIPS },
		EDGE_NAMES = {
			"Aucune",
			"Comme sur un clavier : la touche à gauche du 1, Tab, Verr. Maj, Maj",
			"La touche à gauche du 1, couper, copier, coller",
			"Presse-papiers, couper, copier, coller",
		};

	/** What is left at both sides of the keys, in dp: the space between two keys until the user chooses. */
	int side(SharedPreferences p) {
		return p.getInt("side" + key, p.getInt("space", Shared.Defaults.SPACE));
	}

	/** What is left at both sides of the keys between the hands, in dp: the space between two keys until the user chooses. */
	int apart(SharedPreferences p) {
		return p.getInt("apart" + key, p.getInt("space", Shared.Defaults.SPACE));
	}

	/** The setting that says which of the two a wide screen shows. */
	static final String WIDE = "whole";

	/** The one a screen shows. */
	static Mode now(SharedPreferences p, boolean wide) {
		return !wide ? NARROW : p.getBoolean(WIDE, false) ? WHOLE : SPLIT;
	}

	/** Makes this one the choice for wide screens. */
	void use(SharedPreferences p) {
		if (this != NARROW) p.edit()
			.putBoolean(WIDE, this == WHOLE)
			.apply();
	}

	/** The keys between the hands, and those of the left edge. */
	String center(SharedPreferences p) {
		return this == WHOLE ? "" : p.getString("center" + key, this == SPLIT ? Center.usual(digits(p)) : "");
	}

	/** The last row; until the user changes it, it leaves Backspace to the keys between the hands when they have it. */
	String row(SharedPreferences p) {
		return p.getString("row" + key, this == SPLIT && Center.erases(center(p)) ? Bottom.HANDS_FREE : row);
	}

	String edge(SharedPreferences p) {
		String s = this == SPLIT && !p.contains("edge" + key) ? Bottom.SIDE : read(p, "edge", "");
		// The copied texts stay in reach of who took their button out of the bar.
		boolean bar = p.getBoolean("bar", Shared.Defaults.BAR) && p.getBoolean("tool" + KeyboardView.CLIPS_TOOL, true);
		return s.equals(Bottom.SIDE) && !bar ? Bottom.SIDE_CLIPS : s;
	}

	/** The keys at the right of 0 (Bottom), and the choices for them; the one of the layout keeps the digits in their columns. */
	String zero(SharedPreferences p) {
		return read(p, "zero", ZEROS[1]);
	}

	static final String[] ZEROS = Shared.Arrangements.ZERO_KEYS,
		ZERO_NAMES = Shared.Arrangements.ZERO_NAME;

	String shape(SharedPreferences p) {
		return read(p, "shape", shape);
	}

	/** Where the rightmost column goes (Board.LAST): a letters-only keyboard starts without it. */
	String last(SharedPreferences p) {
		String own = p.getString("last" + key, AS_NARROW);
		if (!own.equals(AS_NARROW)) return own;
		if (this != NARROW && p.contains("last" + NARROW.key)) return NARROW.last(p);
		return !p.getBoolean("dead" + key, true) || compact(p) ? "hide" : "show";
	}

	boolean compact(SharedPreferences p) {
		return shape(p).equals("compact");
	}
}
