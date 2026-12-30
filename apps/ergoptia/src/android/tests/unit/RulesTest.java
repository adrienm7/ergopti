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

	/** Training shows what saves two keys at least, on the whole words of what a hotstring writes. */
	@Test
	public void lessons() {
		Hotstrings h = new Hotstrings();
		h.add("bjr", "bonjour", 0, 0);
		h.add("jour", "bonjour", 0, 0);
		h.add("ab", "abc", 0, 0);
		h.add("xy", "wxyz", 0, 0);
		h.add("td", "tu dis", 0, 0);
		h.add("pt", "!!!!!!", 0, 0);
		Lessons l = new Lessons(h);
		Assert.assertEquals("bjr", l.of("Bonjour").trigger);
		Assert.assertEquals("bjr", l.of("et bonjour").trigger);
		h.add("bjo", "bonjour", 0, 0);
		Assert.assertEquals("the first of two that save as much", "bjr", new Lessons(h).of("bonjour").trigger);
		Assert.assertNull("one key is not worth it", l.of("abc"));
		Assert.assertEquals("two are", "xy", l.of("wxyz").trigger);
		Assert.assertEquals("td", l.of("Tu dis").trigger);
		Assert.assertEquals("td", l.of("que tu dis").trigger);
		Assert.assertNull("the end of another word", l.of("battu dis"));
		Assert.assertNull("not all of it", l.of("elle dis"));
		Assert.assertNull("no word", l.of("!!!!!!"));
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
}
