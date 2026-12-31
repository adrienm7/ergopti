package keyboard;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;

/** Where every key goes. Positions are in key units; the view scales them. */
final class Board {

	static final int CHAR = 0,
		TEXT = 1,
		SHIFT = 2,
		ALT = 3,
		PAGE = 4,
		SPACE = 5,
		BACK = 6,
		ENTER = 7,
		STAR = 8,
		GLOBE = 9,
		LEFT = 10,
		RIGHT = 11,
		HIDE = 12,
		TAB = 13,
		WORD = 14,
		EMOJI = 15,
		VOICE = 16,
		SPEAK = 17,
		CLIPS = 18,
		SETTINGS = 19,
		LAYOUTS = 20,
		UNDO = 21,
		ALL = 22,
		COPY = 23,
		PASTE = 24,
		DELETE = 25,
		DELETE_WORD = 26,
		ARROW_UP = 27,
		ARROW_DOWN = 28,
		HANDS = 29,
		CAPS = 30,
		CUT = 31,
		REDO = 32,
		WORD_LEFT = 33,
		WORD_RIGHT = 34,
		SELECT = 35,
		STAND = 36,
		CTRL = 37,
		META = 38,
		ESCAPE = 39;
	/** Before the place of a key in the layout, for « the key that stands there on a computer ». */
	static final String OF_LAYOUT = "layout=";

	static final class Key {

		int kind;
		String code, label;
		/** Small letters under a digit, as on a telephone. */
		String under;
		float x,
			y,
			w,
			h = 1,
			/** How much was left empty on its left. */
			freed;

		Key(int kind, String code, float x, float y, float w) {
			this.kind = kind;
			this.code = code;
			this.x = x;
			this.y = y;
			this.w = w;
		}
	}

	final List<Key> keys = new ArrayList<Key>();
	float width;
	int rows;
	/** The height in key units; 0 means `rows`. Column keyboards end between two rows. */
	float deep;
	private boolean skipLast;

	float height() {
		return deep > 0 ? deep : rows;
	}

	/**
	 * Puts the row of digits under all the others, so that the letters come up to the thumbs. Where some columns stand lower
	 * than others, the digits keep their steps there, and the keyboard is that much higher.
	 */
	void sinkDigits() {
		boolean digits = false;
		float up = height(),
			low = 0;
		for (Key k : keys)
			if (first(k)) {
				digits |= "Digit5".equals(k.code) || "5".equals(k.code);
				low = Math.max(low, k.y + k.h);
			} else up = Math.min(up, k.y);
		if (!digits) return;
		float under = height() - up;
		for (Key k : keys) k.y += first(k) ? under : -up;
		deep = under + low;
	}

	private static boolean first(Key k) {
		return k.y + k.h / 2 < 1;
	}

	private static final String[] R0 = Shared.Shapes.ROWS_DIGITS;
	private static final String[] R1 = Shared.Shapes.ROWS_UPPER;
	private static final String[] R2 = Shared.Shapes.ROWS_HOME;
	private static final String[] R3 = Shared.Shapes.ROWS_LOWER;
	private static final String[][] SYM = Shared.Shapes.SIGNS;

	/** How far the letters stand from the left when a column of other keys comes before them. */
	private float shifted;

	/** A key at a place of its own. */
	Key key(int kind, String code, float x, float y, float w) {
		Key k = put(kind, code, x, w);
		k.y = y;
		return k;
	}

	private Key put(int kind, String code, float x, float w) {
		x += shifted;
		Key k = new Key(kind, code, x, rows, w);
		keys.add(k);
		width = Math.max(width, x + w);
		return k;
	}

	/** Leaves this much of a key empty before each Backspace that has a key on its left, never more than half of it. */
	void free(float gap) {
		if (gap <= 0) return;
		for (Key back : keys) {
			if (back.kind != BACK) continue;
			for (Key k : keys)
				if (k.y == back.y && Math.abs(k.x + k.w - back.x) < TOUCHING) {
					back.freed = Math.min(gap, back.w / 2);
					break;
				}
			back.x += back.freed;
			back.w -= back.freed;
		}
	}

	/** Two keys this near each other, in keys, stand side by side. */
	private static final float TOUCHING = .01f;

	/** Puts a key of the user's choice on this row; the two arrows share one place, one above the other. */
	private void put(Bottom.Cell c, float x, float w, float row) {
		if (c.id.equals(Bottom.UP_DOWN)) {
			Key up = put(ARROW_UP, null, x, w),
				down = put(ARROW_DOWN, null, x, w);
			up.y = down.y = row;
			halves(up, down, 1);
			return;
		}
		Key k = put(Bottom.kind(c.id), c.text, x, w);
		k.label = c.label;
		k.y = row;
	}

	/** A whole ISO keyboard, cut in two halves `gap` units apart (0: not cut). */
	static Board iso(Layout l, float gap, boolean digits, String bottom, boolean ansi, boolean hideLast) {
		Board b = new Board();
		float x = 0;
		if (digits) {
			for (int i = 0; i < 13; i++) {
				if (i == 6) x += gap;
				b.put(CHAR, R0[i], x++, 1);
			}
			b.put(BACK, null, x, 2);
			b.rows++;
		}
		b.put(TAB, null, 0, 1.5f);
		x = 1.5f;
		for (int i = 0; i < 12; i++) {
			if (i == 5) x += gap;
			if (i < 11 || !hideLast) b.put(CHAR, R1[i], x, 1);
			x++;
		}
		float edge = hideLast ? 12.5f : 13.5f;
		if (ansi) {
			if (digits && !hideLast) b.put(CHAR, "Backslash", 13.5f + gap, 1.5f);
			else b.put(BACK, null, edge + gap, 15 - edge);
		} else if (digits && hideLast) b.put(ENTER, null, 12.75f + gap, 2.25f).h = 2;
		else if (digits) b.put(ENTER, null, 13.75f + gap, 1.25f).h = 2;
		else b.put(BACK, null, edge + gap, 15 - edge);
		b.rows++;
		b.put(CAPS, null, 0, 1.75f);
		x = 1.75f;
		for (int i = 0; i < (ansi ? 11 : 12); i++) {
			if (i == 5) x += gap;
			if (i < 11 || !hideLast) b.put(CHAR, R2[i], x, 1);
			x++;
		}
		if (ansi) b.put(ENTER, null, x, 2.25f);
		else if (!digits) b.put(ENTER, null, hideLast ? x - 1 : x, hideLast ? 2.25f : 1.25f);
		b.rows++;
		b.put(SHIFT, null, 0, ansi ? 2.25f : 1.25f);
		x = ansi ? 2.25f : 1.25f;
		for (int i = ansi ? 1 : 0; i < 11; i++) {
			if (i == 6) x += gap;
			b.put(CHAR, R3[i], x++, 1);
		}
		b.put(SHIFT, null, x, 2.75f);
		b.rows++;
		b.skipLast = hideLast;
		b.extra(l, 15 + gap, true);
		List<Bottom.Cell> all = b.last(bottom, l, digits);
		int cutAt = -1;
		for (int i = 0; i < all.size(); i++) if (all.get(i).id.equals("|")) cutAt = i;
		if (gap > 0 && cutAt > 0 && cutAt < all.size() - 1) {
			b.even(bottom, Arrays.asList(all.subList(0, cutAt), all.subList(cutAt + 1, all.size())), 7.25f, 7.75f);
			b.bottom(all.subList(0, cutAt), 0, 7.25f);
			b.bottom(all.subList(cutAt + 1, all.size()), 7.25f + gap, 7.75f);
		} else {
			b.even(bottom, Arrays.asList(all), 15 + gap);
			b.bottom(all, 0, 15 + gap);
		}
		b.rows++;
		return b;
	}

	/**
	 * A column keyboard of data/boards.json: « code x y » per key, the thumb keys left out since the user's row
	 * replaces them. The two halves stand `gap` units apart whatever the real keyboard leaves between them.
	 */
	static Board columns(Layout l, String[][] keys, float gap, boolean digits, String bottom, boolean hideLast) {
		Board b = new Board();
		b.skipLast = hideLast;
		boolean angle = l.rows.containsKey(R3[0]) && l.wanted(R3[0]);
		float left = 1e9f,
			top = 1e9f,
			end = 0,
			start = 1e9f,
			low = 0,
			middle = 0;
		boolean own = false;
		for (String[] k : keys) {
			if (k[0].startsWith("Digit")) own = true;
			if (k[0].equals("KeyT") || k[0].equals("KeyY")) middle += Float.parseFloat(k[1]) / 2;
		}
		List<String[]> use = new ArrayList<String[]>();
		for (String[] k : keys) {
			boolean number =
				k[0].startsWith("Digit") || k[0].equals("Backquote") || k[0].equals("Minus") || k[0].equals("Equal");
			if (own && number && Float.parseFloat(k[3]) < 2 && !digits) continue;
			if (function(k[0]) < 0 && !l.rows.containsKey(k[0])) continue;
			boolean taken = false; // Where a layout uses an outer key, it replaces the Shift drawn at its place.
			for (int i = 0; i < use.size(); i++) if (use.get(i)[1].equals(k[1]) && use.get(i)[2].equals(k[2])) {
				if (function(k[0]) < 0) use.set(i, k);
				taken = true;
			}
			if (taken) continue;
			use.add(k);
			float x = Float.parseFloat(k[1]),
				y = Float.parseFloat(k[2]);
			left = Math.min(left, x);
			top = Math.min(top, y);
			low = Math.max(low, y + 1);
			if (x < middle) end = Math.max(end, x + 1);
			else start = Math.min(start, x);
		}
		float down = digits && !own ? 1 : 0,
			close = start - end - gap;
		if (down > 0) {
			float w = end - left;
			for (int i = 0; i < 10; i++) {
				float u = w / 5;
				Key k = b.put(TEXT, SYM[0][i], i < 5 ? i * u : w + gap + (i - 5) * u, u);
				k.y = 0;
			}
		}
		for (String[] k : use) {
			float x = Float.parseFloat(k[1]),
				y = Float.parseFloat(k[2]) - top + down;
			int f = function(k[0]);
			// A layout that uses the key beside the left Shift types the lower row one key to the left: its letters keep their fingers.
			String code = k[0];
			if (angle) for (int i = 1; i < 6; i++) if (k[0].equals(R3[i])) {
				code = R3[i - 1];
				break;
			}
			Key q = b.put(f < 0 ? CHAR : f, f < 0 ? code : null, x - left - (x < middle ? 0 : close), 1);
			q.y = y;
		}
		b.deep = low - top + down;
		b.rows = (int) Math.ceil(b.deep);
		List<Bottom.Cell> all = b.last(bottom, l, digits);
		int cutAt = -1;
		float half = end - left,
			w = b.width;
		for (int i = 0; i < all.size(); i++) if (all.get(i).id.equals("|")) cutAt = i;
		int from = b.keys.size(),
			rows = b.rows;
		b.extra(l, w, true);
		if (gap > 0 && cutAt > 0 && cutAt < all.size() - 1) {
			b.even(bottom, Arrays.asList(all.subList(0, cutAt), all.subList(cutAt + 1, all.size())), half, w - half - gap);
			b.bottom(all.subList(0, cutAt), 0, half);
			b.bottom(all.subList(cutAt + 1, all.size()), half + gap, w - half - gap);
		} else {
			b.even(bottom, Arrays.asList(all), w);
			b.bottom(all, 0, w);
		}
		for (int i = from; i < b.keys.size(); i++) b.keys.get(i).y -= rows - b.deep;
		b.deep += b.rows - rows + 1;
		b.rows++;
		return b;
	}

	private static int function(String code) {
		return code.startsWith("Shift")
			? SHIFT
			: code.equals("Tab")
				? TAB
				: code.equals("CapsLock")
					? STAR
					: code.equals("Enter")
						? ENTER
						: code.equals("Backspace")
							? BACK
							: -1;
	}

	/** What becomes of the rightmost column of letters, ^ and ¨ on many layouts. */
	static final String[] LAST = Shared.Shapes.LAST_ID;
	/** « A » is the key of the second row, « B » the one above it; `lastNames` writes what they type instead. */
	private static final String[] LAST_NAMES = Shared.Shapes.LAST_NAME;

	/** The choices of LAST in words, with the signs of the layout. */
	static String[] lastNames(Layout l) {
		String[] names = LAST_NAMES.clone();
		String low = l.show(l.at(R2[11], 0)),
			up = l.show(l.at(R1[11], 0));
		if (!low.isEmpty() && !up.isEmpty()) for (int i = 2; i < names.length; i++) names[i] = names[i]
			.replaceAll("\\bA\\b", java.util.regex.Matcher.quoteReplacement("« " + low + " »"))
			.replaceAll("\\bB\\b", java.util.regex.Matcher.quoteReplacement("« " + up + " »"));
		return names;
	}

	/** What becomes of the key between the two hands, on the layouts that use the key beside the left Shift. */
	static final String[] MIDDLE = Shared.Shapes.MIDDLE_ID;
	static final String[] MIDDLE_NAMES = Shared.Shapes.MIDDLE_NAME;

	private static List<String> wanted(Layout l, String[] row, int from, int core, int to) {
		List<String> k = new ArrayList<String>();
		for (int i = from; i < to; i++) if (l.rows.containsKey(row[i]) && (i < core || l.wanted(row[i]))) k.add(row[i]);
		return k;
	}

	/**
	 * The letters only, each under the finger that types it on a full keyboard. With a `gap` the two hands stand apart:
	 * five columns on the left, the rest on the right.
	 */
	static Board compact(Layout l, float gap, boolean digits, String bottom, String last, String middle) {
		return compact(l, gap, digits, bottom, last, middle, "", "", "");
	}

	/**
	 * The same, with a column of keys before the letters: `side`, a row of Bottom read from top to bottom. The keys of
	 * `zero` fill what the digits leave at their right, so that each digit is one key wide; none, and the digits widen.
	 * `beyond` is one more column, past the last letters.
	 */
	static Board compact(
		Layout l,
		float gap,
		boolean digits,
		String bottom,
		String last,
		String middle,
		String side,
		String zero,
		String beyond
	) {
		Board b = new Board();
		// The key of the layout that a computer has before its 1; the copied texts keep its place when there is none.
		String lead = "";
		if (side.startsWith(OF_LAYOUT)) {
			int cut = side.indexOf(',');
			lead = side.substring(OF_LAYOUT.length(), cut);
			side = "clips" + side.substring(cut);
		}
		List<Bottom.Cell> before = Bottom.keys(side);
		float edge = side.equals(AS_KEYBOARD) || !before.isEmpty() ? 1 : 0,
			far = beyond.isEmpty() ? 0 : 1;
		b.shifted = edge;
		List<String> r1 = wanted(l, R1, 0, 10, 11),
			r2 = wanted(l, R2, 0, 10, 11),
			end = new ArrayList<String>();
		String up = l.rows.containsKey(R1[11]) && l.wanted(R1[11]) ? R1[11] : null,
			low = l.rows.containsKey(R2[11]) && l.wanted(R2[11]) ? R2[11] : null;
		boolean angle = l.rows.containsKey(R3[0]) && l.wanted(R3[0]),
			split = gap > 0,
			apart = angle && middle.equals("center") && !split;
		List<String> left = wanted(l, R3, angle ? 0 : 1, 99, angle ? 5 : 6),
			right = wanted(l, R3, 6, 99, 11);
		String mid = angle && l.rows.containsKey("KeyB") && !middle.equals("hide") ? "KeyB" : null;
		int shift = apart ? 1 : 0;
		boolean show = last.equals("show") && (up != null || low != null);
		int cols = Math.max(Math.max(r1.size(), r2.size()), 5 + right.size()) + shift;
		if (mid != null && !middle.equals("center")) cols = Math.max(cols, 11 + shift);
		if (show) cols++;
		if (digits) {
			String own = zero.startsWith(OF_LAYOUT) ? zero.substring(OF_LAYOUT.length()) : "";
			boolean signs = l.rows.containsKey(own) && l.at(own, 0) != null;
			List<Bottom.Cell> then = Bottom.keys(own.isEmpty() ? zero : "");
			int spare = shift > 0 ? 0 : Math.min(cols - 10, signs ? 1 : then.size());
			float u = split || (signs && spare > 0) ? 1 : (float) (cols - spare) / 10,
				v = split && !(signs && spare > 0) ? (cols - spare - HAND) / 5f : u;
			if (signs && spare > 0) {
				// The digits stay over their letters; the next key of the row fills a second column.
				b.put(CHAR, own, 10 + gap, 1);
				if (cols > 11 && l.rows.containsKey(R0[12]) && l.at(R0[12], 0) != null) b.put(CHAR, R0[12], 11 + gap, 1);
			} else for (int i = 0; i < spare; i++) b.put(then.get(i), cols - spare + i + gap, 1, b.rows);
			for (int i = 0; i < 10; i++) b.put(TEXT, SYM[0][i], i < 5 ? i * u : 5 * u + gap + (i - 5) * v, i < 5 ? u : v);
			b.rows++;
		}
		for (int r = 0; r < 2; r++) {
			List<String> k = r == 0 ? r1 : r2;
			for (int i = 0; i < k.size(); i++) b.put(CHAR, k.get(i), i + (i >= 5 ? shift + gap : 0), 1);
			String e = r == 0 ? up : low;
			if (show && e != null) b.put(CHAR, e, cols - 1 + gap, 1);
			b.rows++;
		}
		List<String> all = new ArrayList<String>(left);
		if (mid != null && (middle.equals("inline") || middle.equals("center"))) all.add(mid);
		all.addAll(right);
		if (mid != null && all.size() == left.size() + right.size()) all.add(mid);
		if (!last.equals("show") && !last.equals("hide")) {
			boolean swapped = last.endsWith("-swapped");
			String first = swapped ? up : low,
				second = swapped ? low : up;
			if (last.startsWith("third")) {
				if (first != null) all.add(first);
			} else if (first != null) all.add(0, first);
			if (second != null) all.add(
				last.startsWith("left") && first != null ? 1 : last.startsWith("left") ? 0 : all.size(),
				second
			);
			if (split) {
				int cut = left.size() + (middle.equals("inline") || middle.equals("center") ? (mid == null ? 0 : 1) : 0);
				if (last.startsWith("left")) cut += (first == null ? 0 : 1) + (second == null ? 0 : 1);
				else if (last.startsWith("sides") && first != null) cut++;
				b.fit(all.subList(0, cut), 0, HAND, false);
				b.fit(all.subList(cut, all.size()), HAND + gap, cols - HAND, false);
			} else b.fit(all, 0, cols, true);
		} else if (split) {
			List<String> one = new ArrayList<String>(left),
				two = new ArrayList<String>(right);
			if (mid != null) (middle.equals("right") ? two : one).add(mid);
			b.fit(one, 0, HAND, false);
			b.fit(two, HAND + gap, cols - HAND, false);
		} else if (middle.equals("inline") && angle) {
			float x = (cols - all.size()) / 2f;
			for (String c : all) b.put(CHAR, c, x++, 1);
		} else {
			for (int i = 0; i < left.size(); i++) b.put(CHAR, left.get(i), i, 1);
			for (int i = 0; i < right.size(); i++) b.put(CHAR, right.get(i), 5 + shift + i, 1);
			if (mid != null) b.put(CHAR, mid, middle.equals("center") ? 5 : 10 + shift, 1);
		}
		b.shifted = 0;
		// The last ones stand beside the letters; the first waits for the row of digits.
		int height = b.rows + 1;
		for (int i = 0; i < Math.min(height, before.size()); i++) {
			Bottom.Cell c = before.get(before.size() - 1 - i);
			boolean first = !lead.isEmpty() && digits && height - 1 - i == 0;
			if (first && b.brings(l, lead)) b.put(CHAR, lead, 0, edge).y = 0;
			else b.put(c, 0, edge, height - 1 - i);
		}
		if (side.equals(AS_KEYBOARD)) b.column(l, digits, R0[0], new int[] { TAB, CAPS, SHIFT }, 0);
		float outside = cols + gap + edge;
		if (beyond.equals(AS_KEYBOARD)) b.column(
			l,
			digits,
			b.has(R0[12]) ? null : R0[12],
			new int[] { BACK, ENTER, DELETE },
			outside
		);
		else {
			List<Bottom.Cell> after = Bottom.keys(beyond);
			for (int i = 0; i < Math.min(height, after.size()); i++) b.put(
				after.get(after.size() - 1 - i),
				outside,
				1,
				height - 1 - i
			);
		}
		b.width = cols + gap + edge + far;
		b.rows++;
		b.extra(l, b.width, false);
		List<Bottom.Cell> thumbs = b.last(bottom, l, digits);
		int cut = -1;
		for (int i = 0; i < thumbs.size(); i++) if (thumbs.get(i).id.equals("|")) cut = i;
		if (split && cut > 0 && cut < thumbs.size() - 1) {
			List<Bottom.Cell> one = thumbs.subList(0, cut),
				two = thumbs.subList(cut + 1, thumbs.size());
			b.even(bottom, Arrays.asList(one, two), HAND + edge, cols - HAND + far);
			b.bottom(one, 0, HAND + edge);
			b.bottom(two, HAND + edge + gap, cols - HAND + far);
		} else {
			b.even(bottom, Arrays.asList(thumbs), b.width);
			b.bottom(thumbs, 0, b.width);
		}
		b.rows++;
		return b;
	}

	/** A side column with the keys a real keyboard has there. */
	static final String AS_KEYBOARD = "keyboard";

	/** Whether this key of the layout already stands somewhere. */
	private boolean has(String code) {
		for (Key k : keys) if (code.equals(k.code)) return true;
		return false;
	}

	/** Whether this key of the layout types a sign that no key of the board has yet. */
	private boolean brings(Layout l, String code) {
		String sign = l.rows.containsKey(code) ? l.at(code, 0) : null;
		if (sign == null || sign.trim().isEmpty()) return false;
		for (Key k : keys) if (sign.equals(k.kind == CHAR ? l.at(k.code, 0) : k.kind == TEXT ? k.code : null)) return false;
		return true;
	}

	/** One key of the layout beside the digits when it types something, then these three beside the letters. */
	private void column(Layout l, boolean digits, String code, int[] kinds, float x) {
		if (digits && code != null && l.rows.containsKey(code) && l.at(code, 0) != null) put(CHAR, code, x, 1).y = 0;
		for (int i = 0; i < kinds.length; i++) put(kinds[i], null, x, 1).y = i + (digits ? 1 : 0);
	}

	/** The columns of the left hand on a compact keyboard cut in two. */
	private static final int HAND = 5;

	/** Lays keys in `w` units, narrower when they are too many, from its left edge or centered. */
	private void fit(List<String> codes, float from, float w, boolean centered) {
		float u = Math.min(1, w / Math.max(1, codes.size())),
			x = from + (centered ? (w - u * codes.size()) / 2 : 0);
		for (String c : codes) {
			put(CHAR, c, x, u);
			x += u;
		}
	}

	/** The page of digits and signs. */
	static Board signs() {
		Board b = new Board();
		for (String[] r : SYM) {
			float u = 11f / r.length;
			for (int i = 0; i < r.length; i++) b.put(TEXT, r[i], i * u, u);
			b.rows++;
		}
		String row = Bottom.EVEN + "page,emoji,space,word,back,enter";
		List<Bottom.Cell> thumbs = Bottom.parse(row);
		b.even(row, Arrays.asList(thumbs), 11);
		b.bottom(thumbs, 0, 11);
		b.rows++;
		return b;
	}

	/** The user's row, kept usable: ★, Enter and Backspace are always somewhere, digits stay in reach when their row is hidden, and a layout without AltGr gets the page of signs. */
	private List<Bottom.Cell> last(String bottom, Layout l, boolean digits) {
		List<Bottom.Cell> r = Bottom.parse(bottom);
		boolean page = false,
			any = false;
		for (Bottom.Cell c : r) {
			if (c.id.equals("alt") && !l.altgr) {
				c.id = page ? "tab" : "page";
			}
			page |= c.id.equals("page");
			any |= !c.id.equals("|");
		}
		if (!any) {
			r.clear();
			r.add(new Bottom.Cell("space", 4));
			r.add(new Bottom.Cell("back", 1));
		}
		boolean star = false,
			enter = false,
			back = Arrays.asList(bottom.split(",")).contains(Bottom.BETWEEN.substring(0, Bottom.BETWEEN.length() - 1));
		for (Bottom.Cell c : r) {
			star |= c.id.equals("star");
			enter |= c.id.equals("enter");
			back |= c.id.equals("back");
		}
		for (Key k : keys) {
			star |= k.kind == STAR;
			enter |= k.kind == ENTER;
			back |= k.kind == BACK;
		}
		if (!star) r.add(Math.min(1, r.size()), new Bottom.Cell("star", 1.2f));
		if (!back) r.add(beforeEnter(r), new Bottom.Cell("back", 1));
		if (!enter) r.add(new Bottom.Cell("enter", 1.4f));
		if (!digits && !page) r.add(0, new Bottom.Cell("page", 1.2f));
		return r;
	}

	/** Where Backspace goes in a row without it: before the Enter of the right hand, else at the end. */
	private static int beforeEnter(List<Bottom.Cell> r) {
		for (int i = r.size() - 1; i >= 0 && !r.get(i).id.equals("|"); i--) if (r.get(i).id.equals("enter")) return i;
		return r.size();
	}

	/** The one width of the keys of the last row, Space aside; 0 when each keeps its own. */
	private float same;
	/** Space is at least this many keys wide, and a key at most this many units, so that Space takes what is left. */
	private static final float SPACE_LEAST = 2,
		SAME_MOST = 1.3f;

	/** How many keys wide this one is when the row has one width: Space counts for none, it takes what is left. */
	private static float share(Bottom.Cell c) {
		return c.id.equals("|") || c.id.equals("space") ? 0 : 1;
	}

	private static int spaces(List<Bottom.Cell> l) {
		int n = 0;
		for (Bottom.Cell c : l) if (c.id.equals("space")) n++;
		return n;
	}

	private static float shares(List<Bottom.Cell> l) {
		float n = 0;
		for (Bottom.Cell c : l) n += share(c);
		return n;
	}

	/** What stands on each side of the only Space of a whole row, or null when Space is not to be centered. */
	private static float[] sides(List<Bottom.Cell> l) {
		if (spaces(l) != 1) return null;
		float[] n = { 0, 0 };
		int side = 0;
		for (Bottom.Cell c : l)
			if (c.id.equals("space")) side = 1;
			else n[side] += share(c);
		return n[0] == 0 || n[1] == 0 ? null : n;
	}

	/** Finds the width that suits every part of the last row: a list of cells and the units it fills. */
	private void even(String row, List<List<Bottom.Cell>> parts, float... widths) {
		if (!row.startsWith(Bottom.EVEN)) return;
		same = SAME_MOST;
		for (int i = 0; i < widths.length; i++) {
			int spaces = spaces(parts.get(i));
			float[] sides = widths.length == 1 ? sides(parts.get(i)) : null;
			float shares = sides == null ? shares(parts.get(i)) : 2 * Math.max(sides[0], sides[1]);
			if (spaces > 0) same = Math.min(same, widths[i] / (shares + SPACE_LEAST * spaces));
		}
		centered = widths.length == 1;
	}

	/**
	 * Puts side by side the two arrows that share one key where the rows are too low for a finger, as on a phone on its
	 * side: each is then narrower but as high as the others.
	 * @param unit The width of a key.
	 * @param row The height of a row.
	 * @param least The least a finger needs, in the same unit.
	 */
	void parted(float unit, float row, float least) {
		for (Key up : keys)
			if (up.kind == ARROW_UP) for (Key down : keys)
				if (
					down.kind == ARROW_DOWN && down.x == up.x && Math.abs(up.y + up.h - down.y) < TOUCHING && up.h * row < least
				) {
					if ((up.w * unit) / 2 < least) continue;
					up.h = down.h = 2 * up.h;
					down.y = up.y;
					up.w = down.w = up.w / 2;
					down.x += up.w;
				}
	}

	/** Two keys that share the height of one, as the arrows of a laptop. */
	static void halves(Key up, Key down, float h) {
		up.h = down.h = h / 2;
		down.y += h / 2;
	}

	/** Whether Space stands in the middle: the side with fewer keys then has wider ones. */
	private boolean centered;

	private void bottom(List<Bottom.Cell> l, float from, float w) {
		float sum = 0,
			x = from,
			shares = shares(l);
		int spaces = spaces(l),
			side = 0;
		float[] sides = centered ? sides(l) : null;
		float most = sides == null ? 0 : Math.max(sides[0], sides[1]) * same;
		for (Bottom.Cell c : l) if (!c.id.equals("|")) sum += c.w;
		for (Bottom.Cell c : l) {
			if (c.id.equals("|")) continue;
			boolean space = c.id.equals("space");
			float wide = (c.w * w) / sum;
			if (same > 0) wide =
				sides != null
					? space
						? w - 2 * most
						: (share(c) * most) / sides[side]
					: space
						? (w - shares * same) / spaces
						: share(c) * (spaces == 0 ? w / shares : same);
			if (space) side = 1;
			put(c, x, wide, rows);
			x += wide;
		}
	}

	/** The letters whose key the drawn keyboard lacks: under the thumbs of a split one, or beyond its columns. */
	private void extra(Layout l, float w, boolean whole) {
		List<String> k = new ArrayList<String>();
		for (String c : l.rows.keySet()) {
			boolean known = c.equals("Space");
			if (!whole) for (String[] r : new String[][] { R0, R1, R2, R3 }) for (String x : r) known |= x.equals(c);
			for (Key q : keys) known |= c.equals(q.code);
			if (skipLast && (c.equals(R1[11]) || c.equals(R2[11]))) known = true;
			if (!known && l.wanted(c)) k.add(c);
		}
		if (k.isEmpty()) return;
		float u = Math.min(2, w / k.size()),
			x = (w - u * k.size()) / 2;
		for (String c : k) {
			put(CHAR, c, x, u);
			x += u;
		}
		rows++;
	}
}
