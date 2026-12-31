package keyboard;

import org.junit.*;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.annotation.Config;

/** The rules that read a text, at their ends: nothing before, nothing after, a sign where a letter was expected. */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 34)
public class TextRulesLimitsTest {

	// ----- Lists, units and signs -----

	@Test
	public void anItemOfAnotherListSaysNothing() {
		Assert.assertEquals(true, Extras.item("- Un\n- "));
		Assert.assertEquals(false, Extras.item("1. un\n2) "));
		Assert.assertNull("another sign", Extras.item("- Un\n* "));
		Assert.assertNull("a number after a dash", Extras.item("- Un\n2. "));
		Assert.assertNull("a dash after a number", Extras.item("1. Un\n- "));
		Assert.assertNull("the item before is empty", Extras.item("- \n- "));
		Assert.assertNull("the line before is no item", Extras.item("Un\n- "));
		Assert.assertNull("the first line", Extras.item("- "));
		Assert.assertNull("this one has begun", Extras.item("- Un\n- d"));
		Assert.assertNull("a digit has no case", Extras.item("- 3 pommes\n- "));
	}

	@Test
	public void theSpaceOfASign() {
		String apart = Apart.FRENCH;
		Assert.assertEquals('\u00a0', Extras.tie("«", " ", apart));
		Assert.assertEquals(0, Extras.tie("", " ", apart));
		Assert.assertEquals("a sign of no list is parted by nothing", 0, Extras.tie("un ", "%", "%"));
		Assert.assertEquals(0, Extras.tie("oui", " ", apart));
		Assert.assertEquals('\u202f', Extras.tie("oui ", "?", apart));
		Assert.assertEquals('\u202f', Extras.tie("oui ", ";", apart));
		Assert.assertEquals('\u00a0', Extras.tie("oui ", ":", apart));
		Assert.assertEquals('\u00a0', Extras.tie("oui ", "»", apart));
		Assert.assertEquals("no space there", 0, Extras.tie("oui", "?", apart));
		Assert.assertEquals("two spaces", 0, Extras.tie("oui  ", "?", apart));
		Assert.assertEquals("nothing before", 0, Extras.tie(" ", "?", apart));
		Assert.assertEquals("no sign", 0, Extras.tie("oui ", "x", apart));
		Assert.assertEquals("Canada", 0, Extras.tie("oui ", "?", Apart.CANADIAN));
	}

	@Test
	public void aWordSpelledLetterByLetter() {
		long[] slow = { 0, 1000, 2000, 3000 };
		Assert.assertTrue(Extras.spelled(slow, 4, 4));
		Assert.assertTrue(Extras.spelled(slow, 3, 3));
		Assert.assertFalse("too short to tell", Extras.spelled(slow, 4, 2));
		Assert.assertFalse("typed in part", Extras.spelled(slow, 3, 4));
		Assert.assertFalse("longer than what is kept", Extras.spelled(slow, 9, 5));
		Assert.assertFalse(Extras.spelled(new long[] { 0, 100, 200 }, 3, 3));
	}

	// ----- Sums -----

	@Test
	public void whatIsNoSum() {
		for (String s : new String[] {
			"",
			"=",
			"3 =",
			"(3) =",
			"2)3 =",
			"2+(3 =",
			"2+ =",
			"1/0 =",
			"1,5+2.5 =",
			"x2+1 =",
			"99999999999999*99999999999999*999999999999999 =",
			"12.05.2024 =",
		})
			Assert.assertNull(s, Sum.of(s));
	}

	@Test
	public void theCommaOrThePoint() {
		java.util.Locale usual = java.util.Locale.getDefault();
		try {
			java.util.Locale.setDefault(java.util.Locale.FRANCE);
			Assert.assertEquals("0,5", Sum.of("1/2 ="));
			Assert.assertEquals("3.5", Sum.of("1.5+2 ="));
			java.util.Locale.setDefault(java.util.Locale.US);
			Assert.assertEquals("0.5", Sum.of("1/2 ="));
			Assert.assertEquals("3,5", Sum.of("1,5+2 ="));
			Assert.assertEquals("0", Sum.of("2\u00a0-\u202f2 ="));
		} finally {
			java.util.Locale.setDefault(usual);
		}
	}

	// ----- Dictation -----

	@Test
	public void signsSaidAloud() {
		Dictated f = new Dictated("fr-FR");
		Assert.assertEquals("le mot, et", f.signed("le mot virgule et", true));
		Assert.assertEquals("an article makes it a word", "la virgule et", f.signed("la virgule et", true));
		Assert.assertEquals("d’ virgule", f.signed("d’ virgule", true));
		Assert.assertEquals("5’, et", f.signed("5’ virgule et", true));
		Assert.assertEquals("’, et", f.signed("’ virgule et", true));
		Assert.assertEquals("5, et", f.signed("5 virgule et", true));
		Assert.assertEquals("3,5", f.signed("3 virgule 5", true));
		Assert.assertEquals("3, a", f.signed("3 virgule a", true));
		Assert.assertEquals("mot, 5", f.signed("mot virgule 5", true));
		Assert.assertEquals(", 5", f.signed("virgule 5", true));
	}

	/** « point » is a sign only at an end. */
	@Test
	public void aPointAtTheEnd() {
		Dictated f = new Dictated("fr-FR");
		Assert.assertEquals("fini.", f.signed("fini point", true));
		Assert.assertEquals("fini point merci", f.signed("fini point merci", true));
		Assert.assertEquals("fini point.", f.signed("fini point point", true));
		Assert.assertEquals("fini.\nEt", f.signed("fini point à la ligne et", true));
		Assert.assertEquals("fini.\net", f.signed("fini point à la ligne et", false));
	}

	@Test
	public void theSpacesOfSigns() {
		Dictated f = new Dictated("fr-FR"),
			e = new Dictated("en-US");
		Assert.assertEquals("(oui)", f.signed("ouvrir la parenthèse oui fermer la parenthèse", true));
		Assert.assertEquals("dit (oui)", f.signed("dit ouvrir la parenthèse oui fermer la parenthèse", true));
		Assert.assertEquals("dit «\u00a0(oui", f.signed("dit ouvrir les guillemets ouvrir la parenthèse oui", true));
		Assert.assertEquals("a@b", f.signed("a arobase b", true));
		Assert.assertEquals("why?", e.signed("why question mark", true));
		Assert.assertEquals("pourquoi\u00a0?", f.signed("pourquoi point d'interrogation", true));
	}

	@Test
	public void afterTheLine() {
		String n = "\u00a0";
		Assert.assertEquals("", Dictated.after("oui", ""));
		Assert.assertEquals("a line does not end with a space", "\n", Dictated.after("oui", "\n"));
		Assert.assertEquals(" non", Dictated.after("oui", "non"));
		Assert.assertEquals("non", Dictated.after("oui ", "non"));
		Assert.assertEquals("?", Dictated.after("oui ", n + "?"));
		Assert.assertEquals("?", Dictated.after("", n + "?"));
		Assert.assertEquals(n + "?", Dictated.after("oui", n + "?"));
		Assert.assertEquals("a quote just opened", "non", Dictated.after("dit \"", "non"));
		Assert.assertEquals("a quote closed", " non", Dictated.after("dit \"oui\"", "non"));
	}

	// ----- Links -----

	@Test
	public void theLinksOfACopy() {
		String long_ =
			"https://a.org/?utm_source=x" + new String(new char[Shared.Clipboard.PARTS_UP_TO]).replace('\0', 'a');
		Assert.assertEquals("too long to be read", long_, ClipLinks.clean(long_));
		Assert.assertEquals("www.a.org", ClipLinks.clean("www.a.org?utm_source=x"));
		Assert.assertEquals("nothing", ClipLinks.clean("nothing"));
		// Asked nothing, and named nothing: these signs were the site's own.
		Assert.assertEquals("https://a.org/?#x", ClipLinks.clean("https://a.org/?#x"));
		Assert.assertEquals("https://a.org/#/", ClipLinks.clean("https://a.org/#/"));
		Assert.assertEquals("https://a.org/", ClipLinks.clean("https://a.org/#utm_source=x"));
		Assert.assertEquals("https://a.org/#b=1", ClipLinks.clean("https://a.org/?fbclid=2#b=1&utm_source=x"));
		// A sign that ends a line for some programs ends no link.
		String odd = "https://a.org/#a\u0085b=1&utm_source=x";
		Assert.assertEquals(odd, ClipLinks.clean(odd));
	}

	@Test
	public void aPageThatOnlyLeadsElsewhere() {
		String to = "https%3A%2F%2Fb.org%2F";
		Assert.assertEquals("https://b.org/", ClipLinks.clean("https://www.google.com/url?sa=t&q=" + to));
		Assert.assertEquals("https://b.org/", ClipLinks.clean("https://www.google.com/url?q&url=" + to));
		String none = "https://www.google.com/url?q=%25&sa=t",
			broken = "https://www.google.com/url?q=%zz";
		Assert.assertEquals(none, ClipLinks.clean(none));
		Assert.assertEquals(broken, ClipLinks.clean(broken));
		// Page after page, it stops: further, it is a trap.
		String deep = "https://b.org/";
		for (int i = 0; i < 5; i++) deep = "https://www.google.com/url?q=" + enc(deep);
		String left = ClipLinks.clean(deep);
		Assert.assertTrue(left, left.startsWith("https://www.google.com/url?q=") && left.endsWith("b.org%252F"));
	}

	private static String enc(String s) {
		try {
			return java.net.URLEncoder.encode(s, "UTF-8");
		} catch (java.io.UnsupportedEncodingException e) {
			throw new AssertionError(e);
		}
	}

	// ----- Hotstrings -----

	private static Hotstrings hot(Object... all) {
		Hotstrings h = new Hotstrings();
		for (int i = 0; i < all.length; i += 4) h.add(
			(String) all[i],
			(String) all[i + 1],
			(Integer) all[i + 2],
			(Integer) all[i + 3]
		);
		return h;
	}

	private static String typed(Hotstrings h, String before, String key) {
		Hotstrings.Edit e = h.match(before, key);
		return e == null ? null : before.substring(0, before.length() - e.remove) + e.insert;
	}

	/** Two hotstrings end at once: the longer one, then the one that comes first. */
	@Test
	public void whichHotstringOfTwo() {
		int auto = Hotstrings.AUTO | Hotstrings.FOLD,
			end = Hotstrings.FOLD;
		Assert.assertEquals("LONG ", typed(hot("ab ", "short", auto, 0, "yxab", "LONG", end, 0), "yxab", " "));
		Assert.assertEquals("xshort", typed(hot("ab ", "short", auto, 0, "ab", "end", end, 0), "xab", " "));
		Assert.assertEquals("aauto", typed(hot("b ", "auto", auto, 0, "ab", "end", end, 0), "ab", " "));
		Assert.assertEquals("aauto", typed(hot("b ", "auto", auto, 5, "b", "end", end, 0), "ab", " "));
		Assert.assertEquals("aend ", typed(hot("b.", "auto", auto, 0, "bb", "end", end, 5), "abb", " "));
		// The same length, the later one asked to come first.
		Assert.assertEquals("end ", typed(hot("b ", "auto", auto, 0, "ab", "end", end, 5), "ab", " "));
		Assert.assertEquals("auto", typed(hot("ab ", "auto", auto, 9, "ab ", "end", end, 5), "ab", " "));
	}

	@Test
	public void aHotstringWithoutATrigger() {
		Hotstrings h = hot("", "never", Hotstrings.FOLD, 0, "ab", "yes", Hotstrings.FOLD, 0);
		Assert.assertNull(typed(h, "", " "));
		Assert.assertNull(typed(h, "x", " "));
		Assert.assertEquals("yes ", typed(h, "ab", " "));
		Assert.assertEquals("", Hotstrings.title(""));
	}

	/** Half of an emoji is never taken for a trigger. */
	@Test
	public void halfAnEmojiIsNoTrigger() {
		String half = "\ude00";
		Hotstrings h = hot(half, "half", Hotstrings.FOLD, 0);
		Assert.assertNull(typed(h, "\ud83d\ude00", " "));
		Assert.assertEquals("half ", typed(h, half, " "));
		Assert.assertEquals("ahalf ", typed(h, "a" + half, " "));
	}

	@Test
	public void whatABarShowsOfATrigger() {
		Hotstrings h = hot("abc", "output", 0, 0, "abstrict", "o", Hotstrings.STRICT, 0);
		Hotstrings.Entry e = h.all.get(0);
		Assert.assertEquals("ABC", Hotstrings.shown(e, "AB"));
		Assert.assertEquals("one capital may be that of a sentence", "Abc", Hotstrings.shown(e, "A"));
		Assert.assertEquals("abc", Hotstrings.shown(e, "ab"));
		Assert.assertEquals("abcd", Hotstrings.shown(e, "abcd"));
		Assert.assertEquals("[]", h.suggest("a", 3).toString());
		Assert.assertEquals(2, h.suggest("ab", 3).size());
		Assert.assertEquals(1, h.suggest("AB", 3).size());
	}

	// ----- Boards -----

	@Test
	public void theActionsOfALayer() {
		Assert.assertTrue(Layers.ends("enter"));
		Assert.assertTrue(Layers.ends(Bottom.TEXT + "=a=b"));
		Assert.assertFalse(Layers.ends("left"));
		Assert.assertEquals(Board.CAPS, Layers.kind("lock"));
		Assert.assertEquals(Board.ENTER, Layers.kind("newline"));
		Assert.assertEquals(-1, Layers.kind("selectup"));
		java.util.Map<String, String> signs = new java.util.LinkedHashMap<>();
		signs.put("start", Icons.TO_START);
		signs.put("backtab", Icons.TO_START);
		signs.put("end", Icons.TO_END);
		signs.put("selectleft", Icons.SELECT_LEFT);
		signs.put("selectright", Icons.SELECT_RIGHT);
		signs.put("selectup", Icons.SELECT_UP);
		signs.put("selectdown", Icons.SELECT_DOWN);
		signs.put("lastlayout", Icons.GRID);
		signs.put("cut", Icons.TYPE);
		for (String a : signs.keySet()) Assert.assertSame(a, signs.get(a), Layers.icon(a));
	}

	// ----- Mails -----

	@Test
	public void anAddressAtItsEnds() {
		Assert.assertEquals("", Mails.small(""));
		Assert.assertEquals("marie", Mails.small("Marie"));
		Assert.assertEquals("McDo", Mails.small("McDo"));
		android.content.SharedPreferences p = Store.prefs(org.robolectric.RuntimeEnvironment.getApplication());
		java.util.List<String> many = new java.util.ArrayList<>();
		for (int i = 0; i < 500; i++) many.add("a" + i + "@b.fr");
		Mails.keep(p, many);
		int kept = Mails.known(p).size();
		Assert.assertTrue("" + kept, kept > 0 && kept < 500);
		Mails.learn(p, "a0@b.fr");
		Assert.assertEquals(kept, Mails.known(p).size());
		p.edit().putBoolean(Mails.LEARN, false).commit();
		Mails.learn(p, "new@b.fr");
		p.edit().putBoolean(Mails.LEARN, true).putBoolean(Mails.ON, false).commit();
		Mails.learn(p, "new@b.fr");
		Assert.assertEquals("a0@b.fr", Mails.known(p).get(0));
		p.edit().putBoolean(Mails.ON, true).commit();
		Mails.learn(p, "none");
		Assert.assertEquals("a0@b.fr", Mails.known(p).get(0));
		Mails.learn(p, "new@b.fr");
		Assert.assertEquals("new@b.fr", Mails.known(p).get(0));
		Assert.assertEquals(kept, Mails.known(p).size());
	}
}
