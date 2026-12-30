package keyboard;

import android.content.Context;
import android.content.SharedPreferences;
import android.graphics.Bitmap;
import android.graphics.Rect;
import android.text.InputType;
import android.view.View;
import android.view.accessibility.AccessibilityNodeInfo;
import java.io.File;
import java.util.*;
import org.junit.*;
import org.robolectric.RuntimeEnvironment;

/** Parts of the keyboard taken alone, on the cases a whole keyboard seldom meets. */
public class SmallPartsTest extends Bench {

	private final Context c = RuntimeEnvironment.getApplication();

	private SharedPreferences prefs() {
		return Store.prefs(c);
	}

	private static Board of(Object... keys) {
		Board b = new Board();
		for (int i = 0; i < keys.length; i += 3) b.key(
			(int) keys[i],
			null,
			((Number) keys[i + 1]).floatValue(),
			0,
			((Number) keys[i + 2]).floatValue()
		);
		b.width = 10;
		b.rows = 4;
		return b;
	}

	private static String drawn(Board b) {
		StringBuilder s = new StringBuilder();
		for (Board.Key k : b.keys)
			s.append(k.kind == Board.TEXT ? k.code : "" + k.kind)
				.append('@')
				.append(k.x)
				.append('+')
				.append(k.w)
				.append(' ');
		return s.toString();
	}

	// ----- Boards -----

	/** The ends of an address stand at both sides of Space, or of the two halves of a cut keyboard, whatever their order. */
	@Test
	public void theKeysOfAnAddress() {
		Board one = of(Board.SPACE, 2, 5);
		FieldKeys.fit(one, FieldKeys.Kind.MAIL);
		Assert.assertEquals(3, one.keys.size());
		Assert.assertEquals("a key on the left", 2, one.keys.get(1).x, 0);
		Assert.assertEquals("a key on the right", 7, one.keys.get(2).x + one.keys.get(2).w, .001);
		for (boolean turned : new boolean[] { false, true }) {
			Board two = turned ? of(Board.SPACE, 6, 3, Board.SPACE, 1, 3) : of(Board.SPACE, 1, 3, Board.SPACE, 6, 3);
			FieldKeys.fit(two, FieldKeys.Kind.SITE);
			Assert.assertEquals(1, two.keys.get(2).x, 0);
			Assert.assertEquals(9, two.keys.get(3).x + two.keys.get(3).w, .001);
		}
		Board three = of(Board.SPACE, 4, 2, Board.SPACE, 1, 2, Board.SPACE, 7, 2, Board.SPACE, 5, 2);
		FieldKeys.fit(three, FieldKeys.Kind.SITE);
		Assert.assertEquals(1, three.keys.get(4).x, 0);
		Assert.assertEquals(9, three.keys.get(5).x + three.keys.get(5).w, .001);
		Board narrow = of(Board.SPACE, 2, 1, Board.BACK, 4, 3);
		FieldKeys.fit(narrow, FieldKeys.Kind.MAIL);
		Assert.assertEquals("no room", 2, narrow.keys.size());
	}

	/** What a long press adds on the pads, sign by sign. */
	@Test
	public void theSignsBehindADigit() {
		Object[][] all = {
			{ Pad.Kind.PHONE, "*", "[,, ;]" },
			{ Pad.Kind.PHONE, "0", "[+]" },
			{ Pad.Kind.PHONE, "/", "[]" },
			{ Pad.Kind.AMOUNT, "0", "[00, 000]" },
			{ Pad.Kind.AMOUNT, "-", "[+]" },
			{ Pad.Kind.AMOUNT, "5", "[]" },
			{ Pad.Kind.DATE, "/", "[-, .]" },
			{ Pad.Kind.DATE, "-", "[]" },
			{ Pad.Kind.DIGITS, "0", "[]" },
			{ null, "0", "[]" },
		};
		for (Object[] one : all)
			Assert.assertEquals(one[0] + " " + one[1], one[2], FieldKeys.more((String) one[1], (Pad.Kind) one[0]).toString());
	}

	/** Letters under the digits: for a telephone, always, or never; tools on a side, the other one, or nowhere. */
	@Test
	public void theLettersAndToolsOfAPad() {
		Object[][] all = {
			{ "phone", Pad.Kind.PHONE, true },
			{ "phone", Pad.Kind.DIGITS, false },
			{ "always", Pad.Kind.DIGITS, true },
			{ "never", Pad.Kind.PHONE, false },
		};
		for (Object[] one : all) {
			prefs()
				.edit()
				.putString(Pad.LETTERS, (String) one[0])
				.commit();
			Board b = Pad.board(prefs(), (Pad.Kind) one[1], Pad.order(prefs(), (Pad.Kind) one[1]));
			boolean under = false;
			for (Board.Key k : b.keys) under |= k.under != null && !k.under.isEmpty();
			Assert.assertEquals(one[0] + " " + one[1], one[2], under);
		}
		String[][] sides = {
			{ "left", "0.0", "7" },
			{ "right", "7", "0.0" },
			{ "none", "", "" },
		};
		Set<Integer> widths = new TreeSet<>();
		for (String[] one : sides) {
			prefs().edit().putString(Pad.SIDES, one[0]).commit();
			Board b = Pad.board(prefs(), Pad.Kind.DIGITS, Pad.order(prefs(), Pad.Kind.DIGITS));
			Board.Key page = null,
				back = null;
			for (Board.Key k : b.keys) {
				if (k.kind == Board.CLIPS) page = k;
				if (k.kind == Board.BACK) back = k;
			}
			Assert.assertEquals(one[0], one[0].equals("none"), page == null);
			if (page != null) Assert.assertEquals(one[0], one[0].equals("left"), page.x < back.x);
			widths.add(Math.round(b.width * 100));
		}
		Assert.assertEquals("without tools the pad is narrower", 2, widths.size());
	}

	/** Rows in the middle: the free ones at the top give way first, and none is drawn where there is no room. */
	@Test
	public void rowsInTheMiddle() {
		Board b = of(Board.BACK, 0, 3, Board.ENTER, 7, 3);
		for (Board.Key k : b.keys) k.h = 4;
		Center.draw(b, "-*2/-*2/left/right", 0);
		Assert.assertEquals(4, b.keys.size());
		Board.Key left = b.keys.get(2),
			right = b.keys.get(3);
		Assert.assertEquals("one free row stays", 2, left.y, .001);
		Assert.assertEquals(3, right.y, .001);
		Assert.assertEquals(5, left.x + left.w / 2, .001);
		Board full = of(Board.BACK, 0, 10);
		full.keys.get(0).h = 4;
		Center.draw(full, "left", 0);
		Assert.assertEquals("no room", 1, full.keys.size());
		Board none = of();
		Center.draw(none, "left", 0);
		Assert.assertEquals("no key to stand between", 0, none.keys.size());
	}

	// ----- What a text holds -----

	/** The parts of a text, each once and none within another. */
	@Test
	public void partsThatMeet() {
		StringBuilder s = new StringBuilder();
		for (ClipParts.Part p : ClipParts.of(
			"Écris à a.b@site.fr ou https://site.fr/a.b@site.fr, code 482913, puis 482913 et a.b@site.fr"
		))
			s.append(p.text).append(' ');
		String said = s.toString();
		Assert.assertTrue(said, said.startsWith("482913 "));
		Assert.assertEquals(said, said.indexOf("482913"), said.lastIndexOf("482913"));
		Assert.assertTrue(said, said.contains(" a.b@site.fr"));
		Assert.assertEquals(said, 0, ClipParts.of("a.b@site.fr").size());
	}

	/** Names keep their letters: signs around them, digits and initials are none. */
	@Test
	public void whatIsAName() {
		Names n = new Names();
		Assert.assertEquals("[]", n.suggest("zo").toString());
		Assert.assertFalse(n.has("zoé"));
		n.add("Zoé'' R2D2 J. --- Zoé Martin-");
		Assert.assertEquals("[Martin, Zoé]", n.each().toString());
		Assert.assertEquals("[Zoé]", n.suggest("zo").toString());
		Assert.assertEquals("one letter says too little", "[]", n.suggest("z").toString());
		Assert.assertEquals("the name itself is typed already", "[]", n.suggest("Zoé").toString());
		Assert.assertTrue(n.has("ZOE"));
	}

	/** The accents that are a layer of their own are those a dead key writes on several letters. */
	@Test
	public void theActionsOnTheLine() {
		Assert.assertEquals(0, Actions.toLineEnd(null));
		Assert.assertEquals(0, Actions.toLineEnd(""));
		Assert.assertEquals(3, Actions.toLineEnd("abc"));
		Assert.assertEquals(1, Actions.toLineEnd("a\nbc"));
		Assert.assertNull(Actions.query(null, null));
		Assert.assertNull(Actions.query("  ", "  "));
		Assert.assertEquals("mot", Actions.query(null, "mot"));
		Assert.assertEquals("mot", Actions.query("", " mot "));
		Assert.assertEquals("choisi", Actions.query(" choisi ", "mot"));
	}

	// ----- Where fingers fall -----

	private static final String[] ROW = { "KeyA", "KeyB", "KeyC" };

	private Aims aims(String name, int touches) {
		Aims a = new Aims(c);
		a.at(name);
		a.field(true);
		for (int i = 0; i < touches; i++) {
			a.touch("KeyA", "a", .7f, .5f, .2f, 0);
			a.settle();
		}
		return a;
	}

	/** Touches are written only when some are new, come back as they were, and count for areas from a number on. */
	@Test
	public void touchesThatAreKept() {
		Aims a = aims("one", 0);
		a.save();
		Assert.assertEquals("", c.getSharedPreferences(Aims.FILE, 0).getString("one", ""));
		// Too far from its key: the finger meant another one.
		a.touch("KeyA", "a", 5, 5, 2, 0);
		a.touch("KeyA", "a", 5, 5, 0, 2);
		a.settle();
		Assert.assertEquals(0, a.touches());
		a.field(false);
		a.touch("KeyA", "a", .7f, .5f, .2f, 0);
		a.settle();
		Assert.assertEquals("a field of no text", 0, a.touches());
		a = aims("one", Aims.LEAST);
		a.save();
		Assert.assertTrue(c.getSharedPreferences(Aims.FILE, 0).getString("one", "").contains("KeyA:"));
		Assert.assertTrue(a.ready());
		a.field(true);
		Board.Key key = new Board.Key(Board.CHAR, "KeyA", 0, 0, 1);
		Assert.assertTrue("the area follows the finger", a.shift(key)[0] > 0);
		Assert.assertEquals("only letters move", 0, a.shift(new Board.Key(Board.BACK, null, 0, 0, 1))[0], 0);
		Aims.forget(c);
		Assert.assertEquals(0, a.touches());
		a.save();
		Assert.assertEquals("nothing to keep", "", c.getSharedPreferences(Aims.FILE, 0).getString("one", ""));
	}

	/** A place whose count came without its keys moves no area. */
	@Test
	public void aCountWithoutKeys() {
		c.getSharedPreferences(Aims.FILE, 0).edit().putString("two", String.valueOf(Aims.LEAST)).commit();
		Aims a = new Aims(c);
		a.at("two");
		Assert.assertTrue(a.ready());
		Assert.assertEquals(0, a.shift(new Board.Key(Board.CHAR, "KeyA", 0, 0, 1))[0], 0);
	}

	/** A corrected letter teaches the key that was meant when it is near, whether or not a sign ended the word. */
	@Test
	public void aCorrectionTeachesTheKeyMeant() throws Exception {
		Layout l = Layout.parse(
			"essai",
			"{\"name\":\"Essai\",\"lang\":\"fr\",\"dead\":{},\"rows\":{\"KeyA\":[\"a\"],\"KeyB\":[\"b\"],\"KeyC\":[\"c\"],\"KeyD\":[\"d\"]}}"
		);
		List<Board.Key> keys = new ArrayList<>();
		keys.add(new Board.Key(Board.BACK, null, 9, 0, 1));
		String[] codes = { "KeyA", "KeyB", "KeyC", "KeyD" };
		for (int i = 0; i < 4; i++) keys.add(new Board.Key(Board.CHAR, codes[i], i == 3 ? 0 : i, i == 3 ? 3 : 0, 1));
		// { typed, good, a sign after it, which key learns }
		Object[][] all = {
			{ "a", "b", false, "KeyB" },
			{ "a", "b", true, "KeyB" },
			{ "a", "c", false, "KeyA" },
			{ "a", "d", false, "KeyA" },
			{ "a", "a", false, "KeyA" },
			{ "a", "ab", false, "KeyA" },
			{ "aa", "bb", false, "KeyA" },
			{ "z", "b", false, "KeyA" },
		};
		int n = 0;
		for (Object[] one : all) {
			Aims a = new Aims(c);
			String name = "mended" + n++;
			a.at(name);
			a.field(true);
			a.touch("KeyA", "a", .9f, .5f, .4f, 0);
			if ((boolean) one[2]) a.touch("Comma", ",", 5, .5f, 3, 0);
			a.mended((String) one[0], (String) one[1], keys, l);
			Assert.assertEquals(one[0] + " → " + one[1], one[3], a.spot("KeyB") == null ? "KeyA" : "KeyB");
			Assert.assertEquals(name, 1, a.touches());
		}
	}

	// ----- Pictures -----

	/** A thing on a plain or see-through ground loses it; a picture without one, or all of one color, stays whole. */
	@Test
	public void whatASubjectStandsOn() {
		int w = 20;
		Object[][] all = {
			{ 0xffffffff, 0xffcc0000, 6, true },
			{ 0x00000000, 0xffcc0000, 6, true },
			{ 0xffffffff, 0xffcc0000, 1, false },
			{ 0xffffffff, 0xffcc0000, 20, false },
		};
		for (Object[] one : all) {
			int[] p = new int[w * w];
			int side = (int) one[2],
				from = (w - side) / 2;
			for (int i = 0; i < p.length; i++) {
				boolean in = i % w >= from && i % w < from + side && i / w >= from && i / w < from + side;
				p[i] = (int) (in ? one[1] : one[0]);
			}
			int[] was = p.clone();
			boolean cut = Sticker.cut(p, w, w);
			if (side == 20) {
				Assert.assertFalse(cut);
				Assert.assertArrayEquals(was, p);
				continue;
			}
			Assert.assertEquals(Arrays.toString(one), one[3], cut);
			if (cut) Assert.assertEquals("the ground is empty", 0, p[0] >>> 24);
			else Assert.assertArrayEquals(was, p);
			if (cut) Assert.assertEquals("the subject stays", one[1], p[(w * w) / 2 + w / 2]);
		}
		// A picture of many colors has no ground.
		int[] many = new int[w * w];
		for (int i = 0; i < many.length; i++) many[i] = 0xff000000 | (i * 7919 * 31);
		int[] was = many.clone();
		Assert.assertFalse(Sticker.cut(many, w, w));
		Assert.assertArrayEquals(was, many);
	}

	// ----- What a screen reader is told -----

	/** A part that is no longer there is not pressed, and the view answers for itself. */
	@Test
	public void aPartThatWent() throws Exception {
		android.view.accessibility.AccessibilityManager reader = c.getSystemService(
			android.view.accessibility.AccessibilityManager.class
		);
		org.robolectric.Shadows.shadowOf(reader).setEnabled(true);
		final List<Spoken.Part> parts = new ArrayList<>();
		final List<String> done = new ArrayList<>();
		// In the window: a view out of it waits for nothing.
		View v = new View(c);
		org.robolectric.Robolectric.setupActivity(android.app.Activity.class).setContentView(v);
		v.layout(0, 0, 300, 100);
		Spoken s = new Spoken(v, () -> parts);
		Spoken.Part a = new Spoken.Part("a", new Rect(0, 0, 100, 100), () -> done.add("a")),
			b = new Spoken.Part("b", new Rect(100, 0, 200, 100), () -> done.add("b"));
		b.hold = () -> done.add("held");
		parts.add(a);
		parts.add(b);
		Assert.assertTrue(s.performAction(0, AccessibilityNodeInfo.ACTION_CLICK, null));
		Assert.assertFalse(
			"this one has nothing behind it",
			s.performAction(0, AccessibilityNodeInfo.ACTION_LONG_CLICK, null)
		);
		Assert.assertTrue(s.performAction(1, AccessibilityNodeInfo.ACTION_LONG_CLICK, null));
		Assert.assertEquals("[a, held]", done.toString());
		done.clear();
		Assert.assertFalse(s.performAction(2, AccessibilityNodeInfo.ACTION_CLICK, null));
		Assert.assertFalse(s.performAction(-1, AccessibilityNodeInfo.ACTION_CLICK, null));
		// The finger rests on a part that goes.
		s.hover(150, 50, false);
		parts.remove(b);
		pass();
		Assert.assertEquals("what is held is gone", "[]", done.toString());
		parts.add(b);
		s.hover(150, 50, true);
		done.clear();
		s.hover(150, 50, false);
		pass();
		Assert.assertEquals("[held]", done.toString());
		org.robolectric.Shadows.shadowOf(reader).setEnabled(false);
		Assert.assertFalse("no reader listens", s.told());
	}

	private static void pass() {
		org.robolectric.shadows.ShadowLooper.idleMainLooper(5, java.util.concurrent.TimeUnit.SECONDS);
	}

	// ----- Files given to others -----

	/** Only the pictures given before go away, and their name never serves twice. */
	@Test
	public void theNameOfWhatIsGiven() throws Exception {
		File other = new File(c.getCacheDir(), "autre.txt");
		Assert.assertTrue(other.createNewFile());
		File one = Partage.fresh(c, "png");
		Assert.assertTrue(one.createNewFile());
		File two = Partage.fresh(c, "png");
		Assert.assertNotEquals(one.getName(), two.getName());
		Assert.assertFalse(one.exists());
		File sealed = Partage.fresh(c, Sealed.GIVEN, "jpg");
		Assert.assertTrue(sealed.createNewFile());
		Partage.fresh(c, "png");
		Assert.assertFalse("the encrypted one too", sealed.exists());
		Assert.assertTrue("a file of another", other.exists());
	}

	/** Many tones make a table, few a line; choosing one closes and writes it. */
	@Test
	public void theTonesOfAnEmoji() throws Exception {
		start(1170);
		Emoji e = Emoji.catalog(c).get("👍");
		for (int n : new int[] { 6, 26 }) {
			List<String> written = new ArrayList<>();
			for (int i = 0; i < n; i++) written.add("t" + i);
			final List<String> chosen = new ArrayList<>();
			EmojiTones t = new EmojiTones(c, Palette.of(c), e, written, v, (x, w) -> chosen.add(w));
			android.view.ViewGroup rows = (android.view.ViewGroup) ((android.view.ViewGroup) t.getChildAt(0)).getChildAt(0);
			Assert.assertEquals(n + " tones", n == 6 ? 1 : 6, rows.getChildCount());
			fr.addView(t);
			((android.view.ViewGroup) rows.getChildAt(0)).getChildAt(0).performClick();
			Assert.assertEquals("[t0]", chosen.toString());
			Assert.assertNull(t.getParent());
		}
	}
}
