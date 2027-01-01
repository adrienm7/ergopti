package keyboard;

import java.util.*;
import org.junit.*;
import org.robolectric.*;

/** The rules that need no keyboard on the screen, each at its limits: copied texts, days, training, layouts, colors of the keys. */
public class RulesTest extends Bench {

	static Clips.Clip clip(String text, long at, String app) {
		Clips.Clip c = new Clips.Clip();
		c.text = text;
		c.at = at;
		c.app = app;
		return c;
	}

	static String repeated(char c, int n) {
		char[] a = new char[n];
		Arrays.fill(a, c);
		return new String(a);
	}

	/** A long address is still one until the length where only its text counts. */
	@Test
	public void longestLink() {
		String link = "https://ergopti.fr/";
		Assert.assertEquals(ClipKind.LINK, ClipKind.of(link + repeated('a', 2000 - link.length())));
		Assert.assertEquals(ClipKind.TEXT, ClipKind.of(link + repeated('a', 2001 - link.length())));
	}

	/** What typing the last character of `text` writes with these triggers, « - » for the character itself. */
	private static String written(Hotstrings h, String text) {
		Hotstrings.Edit e = h.match(text.substring(0, text.length() - 1), text.substring(text.length() - 1));
		return e == null ? "-" : e.trigger.length() + " " + e.insert;
	}

	/** A sign typed with the French Shift level, a no-break space before another sign, is the capital of the trigger's. */
	@Test
	public void shiftedSigns() {
		int at = Hotstrings.AUTO;
		Hotstrings h = new Hotstrings();
		Assert.assertEquals("no trigger holds a sign", "-", written(h, "\u202f;D"));
		h.add(",d", "ds", at, 0);
		h.add("ab'c.", "xy", at, 0);
		Assert.assertEquals("2 ds", written(h, ",d"));
		Assert.assertEquals("2 DS", written(h, ",D"));
		for (String comma : new String[] { "\u202f;", "\u202f:", "\u00a0;", "\u00a0:" }) {
			Assert.assertEquals("3 DS", written(h, comma + "D"));
			Assert.assertEquals("3 Ds", written(h, comma + "d"));
		}
		Assert.assertEquals("a plain space begins an emoticon", "-", written(h, "a :D"));
		Assert.assertEquals("a question is no comma", "-", written(h, "\u202f?D"));
		Assert.assertEquals("5 XY", written(h, "AB'C."));
		Assert.assertEquals("7 XY", written(h, "AB\u202f?C\u00a0:"));
		Assert.assertEquals("Shift released for the last sign", "6 XY", written(h, "AB\u202f?C."));
		Assert.assertEquals("Shift released for the first sign", "6 XY", written(h, "AB'C\u00a0:"));
		h.add("'z''''", "no", at, 0);
		String shifted = "\u202f?";
		Assert.assertEquals("too many signs", "-", written(h, shifted + "Z" + shifted + shifted + shifted + shifted));
		Assert.assertEquals("6 NO", written(h, "'Z''''"));
		Assert.assertEquals("small letters have plain signs", "-", written(h, "ab\u202f?c\u00a0:"));
		Assert.assertEquals("more signs than any trigger", "3 DS", written(h, "\u202f;\u202f;\u202f;\u202f;D"));
	}

	/** A shifted « : » is a comma or a period; the longest trigger wins, then the priority, then the first one written. */
	@Test
	public void shiftedSignsInTurn() {
		int at = Hotstrings.AUTO;
		String colon = "\u202f:";
		Hotstrings h = new Hotstrings();
		h.add(",k", "comma", at, 0);
		h.add(".k", "period", at, 0);
		h.add(".l", "period", at, 0);
		h.add(",l", "comma", at, 0);
		h.add(",m", "comma", at, 0);
		h.add(".m", "period", at, 1);
		h.add(",u", "comma", at, 9);
		h.add("b.u", "period", at, 0);
		h.add("b,v", "comma", at, 0);
		h.add(".v", "period", at, 9);
		Assert.assertEquals("3 COMMA", written(h, colon + "K"));
		Assert.assertEquals("3 PERIOD", written(h, colon + "L"));
		Assert.assertEquals("3 PERIOD", written(h, colon + "M"));
		Assert.assertEquals("4 PERIOD", written(h, "B" + colon + "U"));
		Assert.assertEquals("4 COMMA", written(h, "B" + colon + "V"));
		// A trigger written with the no-break space itself, against the shifted form of another one.
		h.add(",w", "shifted", at, 0);
		h.add(colon + "W", "plain", at | Hotstrings.STRICT, 1);
		h.add(",x", "shifted", at, 1);
		h.add(colon + "X", "plain", at | Hotstrings.STRICT, 0);
		h.add(",y", "shifted", at, 0);
		h.add(colon + "Y", "plain", at | Hotstrings.STRICT, 0);
		h.add(",z", "shifted", at, 9);
		h.add("a" + colon + "z", "plain", at, 0);
		h.add(":g", "plain", at, 9);
		h.add(",g", "shifted", at, 0);
		Assert.assertEquals("3 plain", written(h, colon + "W"));
		Assert.assertEquals("3 SHIFTED", written(h, colon + "X"));
		Assert.assertEquals("3 SHIFTED", written(h, colon + "Y"));
		Assert.assertEquals("4 PLAIN", written(h, "A" + colon + "Z"));
		Assert.assertEquals("3 SHIFTED", written(h, colon + "G"));
		// In the middle of a word, and beside the triggers that fold their case or keep it.
		h.add(",q", "word", at | Hotstrings.WORD, 0);
		h.add(",r", "fold", at | Hotstrings.FOLD, 0);
		h.add(",s", "strict", at | Hotstrings.STRICT, 0);
		Assert.assertEquals("3 WORD", written(h, colon + "Q"));
		Assert.assertEquals("-", written(h, "a" + colon + "Q"));
		Assert.assertEquals("3 WORD", written(h, " " + colon + "Q"));
		Assert.assertEquals("-", written(h, colon + "R"));
		Assert.assertEquals("-", written(h, colon + "S"));
		Assert.assertEquals("-", written(h, colon + "T"));
	}

	/** Midnight belongs to the day it starts. */
	@Test
	public void midnights() {
		long now = System.currentTimeMillis(),
			today = ClipFilter.midnight(now, 0),
			yesterday = ClipFilter.midnight(now, -1);
		String zero = ClipTimes.hour(today);
		Assert.assertEquals(zero, ClipTimes.moment(today));
		Assert.assertEquals("Hier " + ClipTimes.hour(today - 1), ClipTimes.moment(today - 1));
		Assert.assertEquals("Hier " + zero, ClipTimes.moment(yesterday));
		Assert.assertFalse(ClipTimes.moment(yesterday - 1).startsWith("Hier"));
		ClipFilter f = new ClipFilter();
		f.days(0, 1);
		for (long at : new long[] { today, ClipFilter.midnight(now, 1) - 1 }) Assert.assertTrue(f.keeps(clip("a", at, "")));
		for (long at : new long[] { today - 1, ClipFilter.midnight(now, 1) })
			Assert.assertFalse(f.keeps(clip("a", at, "")));
	}

	/** The name of a day tells its year only when it is another one, whatever the day the tests run. */
	@Test
	public void namesOfDays() {
		ClipTimes.Clock real = ClipTimes.clock;
		long first = new GregorianCalendar(2027, Calendar.JANUARY, 1, 12, 0).getTimeInMillis(),
			later = new GregorianCalendar(2027, Calendar.JANUARY, 9, 12, 0).getTimeInMillis();
		try {
			ClipTimes.clock = () -> later;
			Assert.assertEquals("Vendredi 1 janvier", ClipTimes.day(first));
			Assert.assertEquals("Aujourd’hui", ClipTimes.day(later));
			ClipTimes.clock = () -> first;
			Assert.assertEquals("Hier", ClipTimes.day(ClipFilter.midnight(first, -1)));
			Assert.assertEquals("Mercredi 30 décembre 2026", ClipTimes.day(ClipFilter.midnight(first, -2)));
		} finally {
			ClipTimes.clock = real;
		}
	}

	@Test
	public void filters() {
		ClipFilter f = new ClipFilter();
		Assert.assertTrue(f.empty());
		Assert.assertFalse(f.asks(0, 1));
		f.days(6, 7);
		Assert.assertFalse(f.empty());
		Assert.assertTrue(f.asks(6, 7));
		Assert.assertFalse("the same start, another end", f.asks(6, 1));
		Assert.assertFalse("the same end, another start", f.asks(0, 1));
		f.everyDay();
		f.app = "org.mail";
		Assert.assertFalse(f.empty());
		f.app = null;
		f.typed("mot");
		Assert.assertFalse(f.empty());
	}

	/** The applications the texts come from, by how many each gave; the days, with how many each has. */
	@Test
	public void counts() {
		long now = System.currentTimeMillis(),
			today = ClipFilter.midnight(now, 0);
		List<Clips.Clip> all = new ArrayList<>();
		for (String app : new String[] { "one", "", "three", "two", "three", "two", "three", "", "" })
			all.add(clip("a", today, app));
		all.add(clip("b", today - 1, "one"));
		all.add(clip("b", today - 1, "three"));
		StringBuilder apps = new StringBuilder();
		for (Clips.Clip c : ClipFilter.apps(all)) apps.append(c.app).append(' ');
		Assert.assertEquals("three one two ", apps.toString());
		Assert.assertEquals("[9, 2]", ClipFilter.days(all).values().toString());
	}

	/** The cases both phones replay. */
	@Test
	public void everyLessonOfTheSharedCases() throws Exception {
		Hotstrings h = new Hotstrings();
		org.json.JSONArray all = ExtrasTest.shared("lessons_vectors.json", "hotstrings"),
			cases = ExtrasTest.shared("lessons_vectors.json", "cases");
		for (int i = 0; i < all.length(); i++) {
			org.json.JSONObject x = all.getJSONObject(i);
			h.add(x.getString("trigger"), x.getString("output"), 0, 0);
		}
		Assert.assertTrue(cases.length() > 11);
		Lessons l = new Lessons(h);
		for (int i = 0; i < cases.length(); i++) {
			org.json.JSONObject x = cases.getJSONObject(i);
			Hotstrings.Entry e = l.of(x.getString("text"));
			Assert.assertEquals(
				x.toString(),
				x.isNull("shown") ? null : x.getString("shown"),
				e == null ? null : Lessons.shown(e)
			);
		}
	}

	/** The text a hotstring writes triggers the next one, in one edit that gives back what was typed, as on a computer. */
	@Test
	public void everyChainOfTheSharedCases() throws Exception {
		org.json.JSONArray vectors = new org.json.JSONObject(
			new String(
				java.nio.file.Files.readAllBytes(
					java.nio.file.Paths.get(System.getProperty("ergopti.typing"), "cascade.cases.json")
				),
				"UTF-8"
			)
		).getJSONArray("vectors");
		int replayed = 0;
		for (int i = 0; i < vectors.length(); i++) {
			org.json.JSONObject x = vectors.getJSONObject(i);
			String id = x.getString("id"),
				end = x.getString("end_char");
			// On a phone only the magic key is taken out of the text.
			if (x.getBoolean("end_char_consumed") && !end.equals(Hotstrings.MAGIC)) continue;
			replayed++;
			Hotstrings h = new Hotstrings();
			h.links = x.getInt("max_arrows");
			org.json.JSONArray rules = x.getJSONArray("rules");
			for (int r = 0; r < rules.length(); r++) {
				org.json.JSONObject rule = rules.getJSONObject(r);
				int flags =
					(rule.getBoolean("auto") ? Hotstrings.AUTO : 0) |
					(rule.getBoolean("word_start") ? Hotstrings.WORD : 0) |
					(rule.optBoolean("case_sensitive") ? Hotstrings.STRICT : 0);
				h.add(rule.getString("trigger"), rule.getString("replacement"), flags, 0);
			}
			String text = "";
			int edits = 0;
			for (String key : (x.getString("typed") + end).split("")) {
				Hotstrings.Edit e = h.match(text, key);
				if (e == null) {
					text += key;
					continue;
				}
				edits++;
				String kept = text.substring(0, text.length() - e.remove);
				Assert.assertEquals(id, key.equals(Hotstrings.MAGIC) ? text : text + key, kept + e.restore);
				text = kept + e.insert;
			}
			Assert.assertEquals(id, x.getString("expect_buffer"), text);
			Assert.assertEquals(id, x.getInt("expect_expansions"), edits);
		}
		Assert.assertTrue(replayed > 13);
	}

	static Layout layout(String rows, String dead) throws Exception {
		return Layout.parse("x", "{\"name\":\"X\",\"rows\":{" + rows + "},\"dead\":{" + dead + "}}");
	}

	/** A key with fewer or more values than levels, without any, or that writes nothing. */
	@Test
	public void layoutKeys() throws Exception {
		Layout l = layout(
			"\"A\":[\"a\"],\"B\":[\"b\",\"B\",null,\"4\",\"5\"],\"C\":[\"\"],\"Space\":[\" \",\" \",\"_\"]",
			""
		);
		Assert.assertEquals("A", l.at("A", 1));
		Assert.assertNull(l.at("A", 2));
		Assert.assertEquals("4", l.at("B", 3));
		Assert.assertEquals("", l.at("C", 1));
		Assert.assertNull(l.at("none", 0));
		Assert.assertFalse(Layout.isDead(l.at("C", 0)));
		Assert.assertFalse("what Space writes with AltGr asks for no key", l.altgr);
		Assert.assertTrue(layout("\"A\":[\"a\",\"A\",\"@\"]", "").altgr);
		l = layout("\"D\":[\"\\u0001acute\"],\"E\":[\"é\",null,\"€\"]", "");
		Assert.assertNull("a dead key has no capital", l.at("D", 1));
		Assert.assertEquals("É", l.at("E", 1));
	}

	/** A dead key that puts three marks or more on letters is a layer, unless it bears the name of one mark. */
	@Test
	public void layers() throws Exception {
		String two = "\"a\":\"á\",\"e\":\"è\",\"x\":\"y\"",
			three = two + ",\"o\":\"ô\"";
		Layout l = layout("", "\"two\":{" + two + "},\"three\":{" + three + "},\"acute\":{" + three + "}");
		for (int again = 0; again < 2; again++) {
			Assert.assertFalse(l.layer("two"));
			Assert.assertTrue(l.layer("three"));
			Assert.assertFalse(l.layer("acute"));
			Assert.assertFalse(l.layer("none"));
		}
		Assert.assertEquals("★", l.show("\u0001three"));
	}

	/** A dead key is drawn as what it gives with Space, or as a circle when that shows nothing. */
	@Test
	public void deadKeys() throws Exception {
		Layout l = layout("", "\"a\":{\" \":\"´\"},\"b\":{\" \":\" \"},\"c\":{\" \":\"\\u0001a\"},\"d\":{\"e\":\"é\"}");
		Assert.assertEquals("´", l.show("\u0001a"));
		for (String s : new String[] { "b", "c", "d", "none" }) Assert.assertEquals(s, "◌", l.show("\u0001" + s));
		Assert.assertEquals("é", l.after("d", "e"));
		Assert.assertNull(l.after("d", "x"));
		Assert.assertNull(l.after("none", "e"));
		Assert.assertNull(l.after(null, "e"));
		Assert.assertNull(l.after("d", null));
	}

	/** A layout file of one byte, or cut anywhere, is refused as any other that is none. */
	@Test
	public void shortestFile() throws Exception {
		for (byte[] b : new byte[][] { {}, { -1 }, { -2 }, { -1, -2 }, "<".getBytes(), "<keyboard name='".getBytes() })
			try {
				Keylayout.read(b);
				Assert.fail(b.length + " bytes");
			} catch (java.io.IOException e) {
				Assert.assertNotNull(e.getMessage());
			}
	}

	static String mac(String select, String sets) {
		return (
			"<keyboard name='Mac'><layouts><layout first='0' last='17' modifiers='m' mapSet='s0'/></layouts>" +
			"<modifierMap id='m' defaultIndex='9'>" +
			select +
			"</modifierMap>" +
			sets +
			"</keyboard>"
		);
	}

	static org.json.JSONObject rows(String mac) throws Exception {
		return Keylayout.read(mac.getBytes("UTF-8")).getJSONObject("rows");
	}

	/** However many levels a file has, it is read tag by tag: it never fills the stack, nor hides its keys. */
	@Test
	public void levels() throws Exception {
		String deep = new String(new char[100000]).replace("\0", "<x a='1'>");
		Assert.assertEquals(
			"a",
			rows(mac("", deep + "<keyMapSet id='s0'><keyMap index='9'><key code='0' output='a'/></keyMap></keyMapSet>"))
				.getJSONArray("KeyA")
				.getString(0)
		);
		try {
			Keylayout.read(("<keyboard>" + deep).getBytes("UTF-8"));
			Assert.fail("no layout in it");
		} catch (java.io.IOException e) {
			Assert.assertTrue(e.getMessage(), e.getMessage().contains("aucune disposition"));
		}
		for (String q : new String[] { "'", "\"" }) {
			StringBuilder keys = new StringBuilder();
			for (int i = 0; i < 40; i++) keys
				.append("<key code='")
				.append(i)
				.append("' output=")
				.append(q)
				.append("a>")
				.append(q)
				.append("/>");
			Assert.assertEquals(
				"a>",
				rows(mac("", "<keyMapSet id='s0'><keyMap index='9'>" + keys + "</keyMap></keyMapSet>"))
					.getJSONArray("KeyA")
					.getString(0)
			);
		}
	}

	/** The map of each level: the modifiers wanted, those allowed, and none at all. */
	@Test
	public void modifiersOfMac() throws Exception {
		StringBuilder maps = new StringBuilder("<keyMapSet id='s0'>");
		for (int i = 0; i < 10; i++) maps.append(
			"<keyMap index='" + i + "'><key code='0' output='" + i + "'/><key code='200' output='x'/></keyMap>"
		);
		maps.append("</keyMapSet>");
		String[][] wanted = {
			{ "0:|1:anyShift|2:anyOption|3:anyShift anyOption", "[\"0\",\"1\",\"2\",\"3\"]" },
			{ "1:anyShift? caps?", "[\"1\",\"1\",\"9\",\"9\"]" },
			{ "2:anyOption?", "[\"2\",\"9\",\"2\",\"9\"]" },
			{ "3:shift option?", "[\"9\",\"3\",\"9\",\"3\"]" },
			{ "4:command", "[\"9\",\"9\",\"9\",\"9\"]" },
			{ "5:rightShift? option", "[\"9\",\"9\",\"5\",\"5\"]" },
		};
		for (String[] w : wanted) {
			StringBuilder select = new StringBuilder();
			for (String one : w[0].split("\\|"))
				select
					.append("<keyMapSelect mapIndex='" + one.charAt(0) + "'><modifier keys='")
					.append(one.substring(2))
					.append("'/></keyMapSelect>");
			Assert.assertEquals(
				w[0],
				w[1],
				rows(mac("" + select, "" + maps))
					.getJSONArray("KeyA")
					.toString()
			);
		}
	}

	/** A map borrows from another, eight in a row at most, so that two that borrow from each other end. */
	@Test
	public void borrowedMaps() throws Exception {
		for (int n : new int[] { 7, 8 }) {
			StringBuilder sets = new StringBuilder();
			for (int i = 0; i <= n; i++) sets
				.append(
					"<keyMapSet id='s" +
						i +
						"'><keyMap index='9'" +
						(i < n ? " baseMapSet='s" + (i + 1) + "' baseIndex='9'" : "") +
						">"
				)
				.append(i < n ? "<key code='1' output='s'/>" : "<key code='0' output='a'/>")
				.append("</keyMap></keyMapSet>");
			Assert.assertEquals(n + " borrowed", n < 8, rows(mac("", "" + sets)).has("KeyA"));
		}
	}

	/** On plain keys the star wears the accent, Enter its own color, Space that of the letters, the others theirs. */
	@Test
	public void plainKeys() {
		Palette p = Palette.of(RuntimeEnvironment.getApplication(), "petrol");
		Assert.assertEquals(4, new HashSet<>(Arrays.asList(p.accent, p.enter, p.key, p.special)).size());
		int[][] wanted = {
			{ Board.STAR, p.accent },
			{ Board.ENTER, p.enter },
			{ Board.SPACE, p.key },
			{ Board.SHIFT, p.special },
		};
		for (int[] w : wanted) {
			Assert.assertEquals(w[1], Dress.of("plain", p, w[0], .5f, false).fill);
			Assert.assertEquals(p.ink, Dress.of("plain", p, w[0], .5f, true).fill);
		}
	}

	/** A hotstring that writes its own trigger ends a chain, and one that waits for the end of its word may win over another. */
	@Test
	public void whereAChainEnds() {
		Hotstrings h = new Hotstrings();
		h.links = 5;
		h.add("un", "deux", 0, 0);
		h.add("deux", "deux", 0, 0);
		Assert.assertEquals("deux ", h.match("un", " ").insert);
		h.add("trois", "a quatre", 0, 0);
		h.add("quatre", "cinq", 0, 0);
		h.add("re ", "x", Hotstrings.AUTO, 0);
		Assert.assertEquals("a cinq ", h.match("trois", " ").insert);
		h.add("six", "a sept", 0, 0);
		h.add("pt", "huit", 0, 0);
		h.add("sept ", "neuf", Hotstrings.AUTO, 0);
		Assert.assertEquals("the immediate one is longer", "a sept ", h.match("six", " ").insert);
	}
}
