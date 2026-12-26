package keyboard;

import java.util.ArrayList;
import java.util.List;

/** The last row, as the user arranged it: « key:width » separated by commas, « | » where the open foldable cuts it. */
final class Bottom {

	/** Two hands: each thumb finds Space, and Enter ends the right hand. */
	static final String HANDS = "alt,shift,star,space:3,|,space:3,back,word,enter";
	/** The same while the keys between the hands already erase: what they leave free goes to emojis and dictation. */
	static final String HANDS_FREE = "alt,shift,star,space:3,|,space:3,emoji,voice,enter";
	/** The column at the left edge of a wide keyboard, from top to bottom. */
	static final String SIDE = "clips,cut,copy,paste";
	/** One keyboard across a wide screen: what removes after the cursor on the right, the arrows on the left. */
	static final String WIDE = "alt,shift,left,right,star,space:3,back,word,delete,deleteword,enter";
	static final String COMPACT = "alt:1.3,shift:1.5,star:1.2,space:3,back:1.6,word:1.2,enter:1.4";
	/** Put before a row, it gives its keys one width, Space aside. */
	static final String EVEN = "even,";
	/** Ready-made rows: name, why, row. */
	static final String[][] MODELS = {
		{ "A. Sous les pouces", "★ et Effacer touchent Espace, les rares sont aux bords", COMPACT },
		{
			"B. Majuscule à gauche",
			"Comme sur les autres claviers de téléphone",
			"shift:1.4,alt:1.3,star:1.1,space:3,back:1.5,word:1.1,enter:1.4",
		},
		{
			"C. Une Majuscule par main",
			"Comme sur un clavier d’ordinateur, sans « effacer un mot »",
			"shift:1.4,alt:1.3,star:1.2,space:3.2,back:1.5,enter:1.4,shift:1.4",
		},
		{
			"D. Grand Espace",
			"Deux touches de chaque côté ; sans AltGr ni « effacer un mot »",
			"shift,star,space:4,back,enter",
		},
		{
			"E. Emojis et dictée",
			"Le modèle A, avec une touche de plus de chaque côté",
			"alt,emoji,shift,star,space:3,back,word,voice,enter",
		},
		{ "F. Tout pour corriger", "Curseur à gauche, suppressions à droite ; pour un grand écran", WIDE },
	};
	/** A key of the user's own: « text=what it types=its label », both URL encoded. */
	static final String TEXT = "text";
	/** Two arrows in the height of one key. */
	static final String UP_DOWN = "updown";
	static final String[] IDS = {
		"space",
		"back",
		"word",
		"shift",
		"alt",
		"page",
		"emoji",
		"star",
		"enter",
		"globe",
		"left",
		"right",
		"hide",
		"tab",
		"voice",
		"speak",
		"clips",
		"settings",
		"layouts",
		"undo",
		"all",
		"copy",
		"paste",
		"delete",
		"deleteword",
		"up",
		"down",
		"hands",
		"caps",
		"cut",
		"redo",
		"wordleft",
		"wordright",
		"selectword",
		"stand",
		"ctrl",
		"altkey",
		"escape",
		UP_DOWN,
		"|",
		TEXT,
	};
	static final String[] NAMES = {
		"Espace",
		"Effacer",
		"Effacer un mot",
		"Majuscule",
		"AltGr",
		"Chiffres et signes (?123)",
		"Emojis",
		"Touche magique ★",
		"Entrée",
		"Changer de clavier",
		"Curseur à gauche",
		"Curseur à droite",
		"Fermer le clavier",
		"Tabulation",
		"Dictée",
		"Lire à voix haute",
		"Presse-papiers",
		"Réglages du clavier",
		"Choix de la disposition",
		"Annuler",
		"Tout sélectionner",
		"Copier",
		"Coller",
		"Supprimer après le curseur",
		"Supprimer le mot suivant",
		"Curseur en haut",
		"Curseur en bas",
		"Deux mains ou fusionné",
		"Verrouiller les majuscules",
		"Couper",
		"Rétablir",
		"Mot précédent",
		"Mot suivant",
		"Sélectionner le mot, puis la phrase",
		"À une main ou flottant",
		"Ctrl pour la touche suivante",
		"Alt pour la touche suivante",
		"Échap",
		"Haut et bas, une demi-touche chacun",
		"Coupure du pliable",
		"Bouton personnalisé",
	};
	private static final int[] KINDS = {
		Board.SPACE,
		Board.BACK,
		Board.WORD,
		Board.SHIFT,
		Board.ALT,
		Board.PAGE,
		Board.EMOJI,
		Board.STAR,
		Board.ENTER,
		Board.GLOBE,
		Board.LEFT,
		Board.RIGHT,
		Board.HIDE,
		Board.TAB,
		Board.VOICE,
		Board.SPEAK,
		Board.CLIPS,
		Board.SETTINGS,
		Board.LAYOUTS,
		Board.UNDO,
		Board.ALL,
		Board.COPY,
		Board.PASTE,
		Board.DELETE,
		Board.DELETE_WORD,
		Board.ARROW_UP,
		Board.ARROW_DOWN,
		Board.HANDS,
		Board.CAPS,
		Board.CUT,
		Board.REDO,
		Board.WORD_LEFT,
		Board.WORD_RIGHT,
		Board.SELECT,
		Board.STAND,
		Board.CTRL,
		Board.META,
		Board.ESCAPE,
		-1,
		-1,
		Board.TEXT,
	};

	static final class Cell {

		String id, text, label;
		float w;

		Cell(String id, float w) {
			this.id = id;
			this.w = w;
		}

		String title() {
			return id.equals(TEXT) ? "« " + (label.isEmpty() ? text : label) + " »" : name(id);
		}
	}

	private static String code(String s, boolean write) {
		try {
			return write ? java.net.URLEncoder.encode(s, "UTF-8") : java.net.URLDecoder.decode(s, "UTF-8");
		} catch (java.io.UnsupportedEncodingException e) {
			throw new IllegalStateException("UTF-8", e);
		}
	}

	private static int index(String id) {
		for (int i = 0; i < IDS.length; i++) if (IDS[i].equals(id)) return i;
		return -1;
	}

	static String name(String id) {
		return NAMES[index(id)];
	}

	static String named(int kind) {
		for (int i = 0; i < KINDS.length; i++) if (KINDS[i] == kind) return NAMES[i];
		throw new IllegalArgumentException("kind " + kind);
	}

	static boolean has(String id) {
		int i = index(id);
		return i >= 0 && KINDS[i] >= 0;
	}

	/** The name of a key in the row, or null for those the layout writes. */
	static String id(int kind) {
		for (int i = 0; i < KINDS.length; i++) if (KINDS[i] == kind) return IDS[i];
		return null;
	}

	static int kind(String id) {
		return KINDS[index(id)];
	}

	/** The keys of a place other than the last row: the cut between its two halves means nothing there, and is no key. */
	static List<Cell> keys(String s) {
		List<Cell> l = parse(s);
		for (int i = l.size() - 1; i >= 0; i--) if (l.get(i).id.equals("|")) l.remove(i);
		return l;
	}

	static List<Cell> parse(String s) {
		List<Cell> r = new ArrayList<Cell>();
		for (String c : s.split(",")) {
			String[] p = c.trim().split(":");
			String[] own = p[0].split("=", -1);
			if (index(own[0]) < 0 || own[0].equals(TEXT) != (own.length == 3)) continue;
			float w = 1;
			if (p.length > 1) try {
				w = Math.max(.6f, Math.min(9, Float.parseFloat(p[1])));
			} catch (NumberFormatException e) {
				w = 1;
			}
			Cell n = new Cell(own[0], w);
			if (own.length == 3) try {
				n.text = code(own[1], false);
				n.label = code(own[2], false);
			} catch (IllegalArgumentException e) {
				continue;
			}
			r.add(n);
		}
		return r;
	}

	private static final String[] FORWARD = { "delete", "deleteword" },
		ARROWS = { "left", "right" };

	static boolean forward(String row) {
		for (Cell c : parse(row)) if (c.id.startsWith("delete")) return true;
		return false;
	}

	/** Shows or hides the keys that remove after the cursor, and the arrows that balance them on the other side of Space. */
	static String forward(String row, boolean show) {
		List<Cell> l = parse(row);
		for (int i = l.size() - 1; i >= 0; i--) {
			String id = l.get(i).id;
			if (id.startsWith("delete") || (!show && (id.equals("left") || id.equals("right")))) l.remove(i);
		}
		if (!show) return write(l);
		int right = -1,
			space = -1;
		boolean arrows = false;
		for (int i = 0; i < l.size(); i++) {
			String id = l.get(i).id;
			if (id.equals("back") || id.equals("word")) right = i + 1;
			if (id.equals("space") && space < 0) space = i;
			arrows |= id.equals("left") || id.equals("right");
		}
		if (right < 0) right = l.size();
		for (int i = 0; i < 2; i++) l.add(right + i, new Cell(FORWARD[i], 1));
		int left = space > 0 && l.get(space - 1).id.equals("star") ? space - 1 : Math.max(0, space);
		if (!arrows) for (int i = 0; i < 2; i++) l.add(left + i, new Cell(ARROWS[i], 1));
		return write(l);
	}

	/** The row with two of its keys exchanged, or null when it lacks one of them. */
	static String swap(String row, String a, String b) {
		List<Cell> l = parse(row);
		Cell x = null,
			y = null;
		for (Cell c : l) {
			if (c.id.equals(a)) x = c;
			if (c.id.equals(b)) y = c;
		}
		if (x == null || y == null) return null;
		x.id = b;
		y.id = a;
		return write(l);
	}

	static String write(List<Cell> l) {
		StringBuilder b = new StringBuilder();
		for (Cell c : l) {
			if (b.length() > 0) b.append(',');
			b.append(c.id);
			if (c.id.equals(TEXT)) b.append('=').append(code(c.text, true)).append('=').append(code(c.label, true));
			if (!c.id.equals("|")) b.append(':').append(Math.round(c.w * 100) / 100f);
		}
		return b.toString();
	}
}
