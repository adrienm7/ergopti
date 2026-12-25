package keyboard;

import java.util.ArrayList;
import java.util.List;

/** The last row, as the user arranged it: « key:width » separated by commas, « | » where the open foldable cuts it. */
final class Bottom {

	static final String ISO = "alt:1.5,emoji:1.2,shift:1.3,space:3.25,|,space:2,back:1.7,word:1.5,alt:1.3,globe:1.25";
	static final String COMPACT = "alt:1.3,emoji:1,star:1.2,shift:1.5,space:2.9,back:1.6,word:1.1,enter:1.4";
	/** Put before a row, it gives its keys one width, Space aside. */
	static final String EVEN = "even,";
	/** Ready-made rows: name, why, row. */
	static final String[][] MODELS = {
		{
			"A. Sous les pouces",
			"Majuscule et Effacer touchent Espace, les rares sont aux bords",
			"alt:1.3,emoji:1,star:1.2,shift:1.5,space:2.9,back:1.6,word:1.1,enter:1.4",
		},
		{
			"B. Majuscule à gauche",
			"Majuscule, AltGr, emojis, ★ à gauche ; effacer et Entrée à droite",
			"shift:1.4,alt:1.3,emoji:1,star:1.1,space:2.9,back:1.5,word:1.1,enter:1.4",
		},
		{
			"C. Une Majuscule par main",
			"Comme sur un clavier d’ordinateur, sans emojis ni « effacer un mot »",
			"shift:1.4,alt:1.3,star:1.2,space:3.2,back:1.5,enter:1.4,shift:1.4",
		},
		{
			"D. Grand Espace",
			"Moins de touches, plus larges ; sans emojis ni « effacer un mot »",
			"alt:1.4,shift:1.6,star:1.2,space:4,back:1.7,enter:1.5",
		},
	};
	/** A key of the user's own: « text=what it types=its label », both URL encoded. */
	static final String TEXT = "text";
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

	static int kind(String id) {
		return KINDS[index(id)];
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
