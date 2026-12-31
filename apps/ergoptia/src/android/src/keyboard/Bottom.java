package keyboard;

import java.util.ArrayList;
import java.util.List;

/** The last row, as the user arranged it: « key:width » separated by commas, « | » where the open foldable cuts it. */
final class Bottom {

	/** Two hands: each thumb finds Space, and Enter ends the right hand. */
	static final String HANDS = Shared.Arrangements.ROWS_HANDS;
	/** The same while the keys between the hands already erase: what they leave free goes to emojis and dictation. */
	static final String HANDS_FREE = Shared.Arrangements.ROWS_HANDS_FREE;
	/** The column at the left edge of a wide keyboard, from top to bottom. */
	/** The column at the left of a wide keyboard: under the key that a computer has before its 1, or under the copied texts. */
	static final String SIDE = Shared.Arrangements.ROWS_SIDE_KEY,
		SIDE_CLIPS = Shared.Arrangements.ROWS_SIDE;
	/** One keyboard across a wide screen: what removes after the cursor on the right, the arrows on the left. */
	static final String WIDE = Shared.Arrangements.ROWS_WIDE;
	static final String COMPACT = Shared.Arrangements.ROWS_COMPACT;
	/** Put before a row, it gives its keys one width, Space aside. */
	static final String EVEN = "even,";
	/** Put before a row, it says that Backspace stands between the hands, where the row need not repeat it. */
	static final String BETWEEN = "between,";
	/** Ready-made rows: name, why, row. */
	static final String[][] MODELS = models(
		Shared.Arrangements.BOTTOM_NAME,
		Shared.Arrangements.BOTTOM_WHY,
		Shared.Arrangements.BOTTOM_KEYS
	);

	static String[][] models(String[] names, String[] whys, String[] keys) {
		String[][] l = new String[names.length][];
		for (int i = 0; i < l.length; i++) l[i] = new String[] { names[i], whys[i], keys[i] };
		return l;
	}

	/** A key of the user's own: « text=what it types=its label », both URL encoded. */
	static final String TEXT = "text";
	/** Two arrows in the height of one key. */
	static final String UP_DOWN = "updown";
	static final String[] IDS = Shared.Arrangements.ACTIONS_ID;
	static final String[] NAMES = Shared.Arrangements.ACTIONS_NAME;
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
			// Every part, the empty ones too: a file written by hand may hold « : » alone.
			String[] p = c.trim().split(":", -1);
			String[] own = p[0].split("=", -1);
			if (index(own[0]) < 0 || own[0].equals(TEXT) != (own.length == 3)) continue;
			float w = 1;
			if (p.length > 1) try {
				float asked = Float.parseFloat(p[1]);
				if (!Float.isNaN(asked)) w = Math.max(.6f, Math.min(9, asked));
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
			// A key that writes nothing is none.
			if (own.length == 3 && n.text.isEmpty()) continue;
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
