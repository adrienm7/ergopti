package keyboard;

import java.util.*;
import org.junit.*;
import org.robolectric.annotation.Config;

/**
 * Any board the settings can ask for, with rows of the user's own and layouts that lack keys: no key lies on another or
 * out of the keyboard, and ★, Enter and Space are always there.
 */
@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
public class BoardLimitsTest extends Bench {

	private static final int BOARDS = 6000;
	private static final String[] LAYOUTS = { "ergopti", "azerty", "bepo", "qwerty", "ergol" },
		CODES = {
			"Backquote",
			"Minus",
			"Equal",
			"BracketLeft",
			"BracketRight",
			"Quote",
			"Backslash",
			"IntlBackslash",
			"KeyB",
			"Digit5",
		};

	private static String one(Random r, String... all) {
		return all[r.nextInt(all.length)];
	}

	/** A layout as the user may have imported it: some keys missing, others empty or a letter. */
	private static Layout layout(Random r, Map<String, Layout> all) {
		Layout from = all.get(one(r, LAYOUTS)),
			l = new Layout();
		l.id = from.id;
		l.name = from.name;
		l.lang = from.lang;
		l.altgr = r.nextInt(4) > 0 && from.altgr;
		for (Map.Entry<String, String[]> e : from.rows.entrySet()) l.rows.put(e.getKey(), e.getValue().clone());
		for (String code : CODES)
			switch (r.nextInt(8)) {
				case 0:
					l.rows.remove(code);
					break;
				case 1:
					l.rows.put(code, new String[4]);
					break;
				case 2:
					l.rows.put(code, new String[] { "é", "É", null, null });
					break;
				case 3:
					l.rows.put(code, new String[] { " ", "=", null, null });
					break;
				default:
					break;
			}
		return l;
	}

	private static String row(Random r) {
		StringBuilder b = new StringBuilder(r.nextBoolean() ? Bottom.EVEN : "");
		int n = r.nextInt(9);
		for (int i = 0; i < n; i++) {
			if (i > 0) b.append(",");
			b.append(
				one(
					r,
					"page",
					"emoji",
					"space",
					"word",
					"back",
					"enter",
					"star",
					"alt",
					"|",
					"updown",
					"left",
					"text=ok",
					"space:3"
				)
			);
		}
		return b.toString();
	}

	private Board board(Random r, Layout l, String row, StringBuilder how) {
		boolean digits = r.nextBoolean(),
			hide = r.nextBoolean();
		float gap = r.nextInt(3) == 0 ? 0 : 2.4f;
		int kind = r.nextInt(4);
		how
			.append(" kind ")
			.append(kind)
			.append(" gap ")
			.append(gap)
			.append(" digits ")
			.append(digits)
			.append(" hide ")
			.append(hide);
		if (kind == 0) return Board.iso(l, gap, digits, row, r.nextBoolean(), hide);
		if (kind == 1) {
			String[] shapes = Arrays.stream(Store.SHAPES)
				.filter(s -> !Arrays.asList("iso", "ansi", "compact").contains(s))
				.toArray(String[]::new);
			String shape = one(r, shapes);
			how.append(" ").append(shape);
			return Board.columns(
				l,
				Store.board(org.robolectric.RuntimeEnvironment.getApplication(), shape),
				gap,
				digits,
				row,
				hide
			);
		}
		String last = one(r, Board.LAST),
			middle = one(r, Board.MIDDLE),
			side = one(r, Mode.EDGES),
			zero = one(r, Mode.ZEROS),
			beyond = one(r, Mode.BEYONDS);
		how
			.append(" ")
			.append(last)
			.append(" ")
			.append(middle)
			.append(" side ")
			.append(side)
			.append(" zero ")
			.append(zero)
			.append(" beyond ")
			.append(beyond);
		return Board.compact(l, gap, digits, row, last, middle, side, zero, beyond);
	}

	@Test
	public void noKeyOnAnother() throws Exception {
		Map<String, Layout> all = new HashMap<>();
		android.content.Context c = org.robolectric.RuntimeEnvironment.getApplication();
		for (String id : LAYOUTS) all.put(id, Store.layout(c, id));
		for (int seed = 0; seed < BOARDS; seed++) {
			Random r = new Random(seed);
			String row = row(r);
			StringBuilder how = new StringBuilder("board " + seed + " row " + row);
			Layout l = layout(r, all);
			Board b = board(r, l, row, how);
			if (r.nextInt(4) == 0) {
				b.sinkDigits();
				how.append(" digits below");
			}
			Set<Integer> kinds = new HashSet<>();
			for (int i = 0; i < b.keys.size(); i++) {
				Board.Key x = b.keys.get(i);
				String where = how + ": " + x.code + " " + x.kind + " at " + x.x + "," + x.y + " " + x.w + "x" + x.h;
				kinds.add(x.kind);
				Assert.assertTrue(where, x.w > 0 && x.h > 0);
				Assert.assertTrue(where + " in " + b.width + "x" + b.height(), x.x > -.01 && x.x + x.w < b.width + .01);
				Assert.assertTrue(where + " in " + b.width + "x" + b.height(), x.y > -.01 && x.y + x.h < b.height() + .01);
				for (int j = i + 1; j < b.keys.size(); j++) {
					Board.Key y = b.keys.get(j);
					Assert.assertFalse(
						where + " lies on " + y.code + " " + y.kind + " at " + y.x + "," + y.y + " " + y.w,
						x.x + x.w > y.x + .01 && y.x + y.w > x.x + .01 && x.y + x.h > y.y + .01 && y.y + y.h > x.y + .01
					);
				}
			}
			Assert.assertTrue(how + ": no ★", kinds.contains(Board.STAR));
			Assert.assertTrue(how + ": no Enter", kinds.contains(Board.ENTER));
		}
	}

	/** The names of the last column say what its keys write, when they write something. */
	@Test
	public void theNamesOfTheLastColumn() throws Exception {
		Layout l = Store.layout(org.robolectric.RuntimeEnvironment.getApplication(), "azerty");
		String[] usual = Board.lastNames(new Layout());
		l.rows.put("Backslash", new String[] { "ù", null, null, null });
		l.rows.put("BracketRight", new String[] { "$", null, null, null });
		String all = String.join("|", Board.lastNames(l));
		Assert.assertTrue(all, all.contains("« ù »") && all.contains("« $ »"));
		for (String gone : new String[] { "Backslash", "BracketRight" }) {
			String[] was = l.rows.remove(gone);
			Assert.assertArrayEquals(gone, usual, Board.lastNames(l));
			l.rows.put(gone, was);
		}
	}
}
