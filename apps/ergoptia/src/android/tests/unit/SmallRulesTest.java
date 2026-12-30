package keyboard;

import android.content.Context;
import android.content.SharedPreferences;
import android.graphics.Color;
import android.text.InputType;
import android.view.inputmethod.EditorInfo;
import java.util.*;
import org.junit.*;
import org.robolectric.RuntimeEnvironment;

/** Small rules at their edges: the first and the last case of each, and the one where nothing applies. */
public class SmallRulesTest extends Bench {

	private final Context c = RuntimeEnvironment.getApplication();

	private SharedPreferences prefs() {
		return Store.prefs(c);
	}

	// ----- What a text is -----

	/** A link keeps a sign that says nothing only when it was all there was. */
	@Test
	public void whatFollowsALink() {
		String[][] all = {
			{ "https://a.fr/b#", "https://a.fr/b#" },
			{ "https://a.fr/b#titre", "https://a.fr/b#titre" },
			{ "https://a.fr/b#utm_source=x", "https://a.fr/b" },
			{ "https://a.fr/b?", "https://a.fr/b?" },
			{ "https://a.fr/b?utm_source=x", "https://a.fr/b" },
			{ "https://a.fr/b?id=3&utm_source=x#utm_medium=y", "https://a.fr/b?id=3" },
		};
		for (String[] one : all) Assert.assertEquals(one[1], ClipLinks.clean(one[0]));
	}

	/** A flag is two letters, a family is one sign, and what is written on a letter goes with it. */
	@Test
	public void whereASignEnds() {
		String flag = "\uD83C\uDDEB\uD83C\uDDF7",
			half = "\uD83C\uDDEB";
		Assert.assertEquals(4, Words.signAfter(flag + "a", 0));
		Assert.assertEquals("a letter of a flag alone", 2, Words.signAfter(half + "a", 0));
		Assert.assertEquals("at the end", 2, Words.signAfter(half, 0));
		Assert.assertEquals("an accent apart", 2, Words.signAfter("e\u0301a", 0));
		Assert.assertEquals("a vowel sign of Hindi", 2, Words.signAfter("क\u093Eक", 0));
		Assert.assertEquals("a circle around", 2, Words.signAfter("a\u20DDa", 0));
		Assert.assertEquals(1, Words.signAfter("ab", 0));
	}

	private static Hotstrings.Edit date(String before) {
		return Dates.match(before, Hotstrings.MAGIC, new GregorianCalendar(2025, Calendar.MARCH, 9));
	}

	/** The longest trigger wins, whatever comes first, and only at the start of a word. */
	@Test
	public void whichDateATriggerWrites() {
		Assert.assertNull(date("rien de tel"));
		for (String t : Shared.Dates.RULES_TRIGGER) {
			Assert.assertNotNull(t, date("le " + t));
			Assert.assertNull(t, date("up" + t));
		}
	}

	/** A plural finds its singular, a short word keeps its end, and one letter wrong, missing or moved is forgiven. */
	@Test
	public void whatASearchForgives() {
		Finder f = new Finder();
		Finder.Listener l = f.reading(1, "Page");
		l.line("Bordure", "", "", null);
		l.line("Bijou", "", "", null);
		l.line("Gaz", "", "", null);
		String[][] all = {
			{ "bordures", "Bordure" },
			{ "bijoux", "Bijou" },
			{ "gas", "" },
			{ "gaz", "Gaz" },
			{ "bordxre", "Bordure" },
			{ "bordre", "Bordure" },
			{ "borddure", "Bordure" },
			{ "bodrure", "Bordure" },
			{ "bordurex", "Bordure" },
			{ "bordxxe", "" },
			{ "zordure", "Bordure" },
			{ "bordurxe", "Bordure" },
			{ "borduer", "Bordure" },
			{ "bordurexyz", "" },
		};
		StringBuilder wrong = new StringBuilder();
		for (String[] one : all) {
			List<Finder.Line> r = f.find(one[0]);
			String got = r.isEmpty() ? "" : r.get(0).name;
			if (!got.equals(one[1])) wrong.append(one[0]).append(" -> ").append(got).append("; ");
		}
		Assert.assertEquals("", wrong.toString());
	}

	// ----- What writes otherwise -----

	/** What a way of writing told: its texts, its waits and what it refused. */
	private static final class Told implements Way.Host {

		final StringBuilder all = new StringBuilder();

		public void wrote(String text) {
			all.append(text);
		}

		public void waits() {
			all.append('_');
		}

		public void refused() {
			all.append('!');
		}

		String now() {
			String s = all.toString().replace("_", "");
			all.setLength(0);
			return s;
		}
	}

	private BrailleCode code() {
		return BrailleCode.chosen(c);
	}

	private static String under(java.util.Map<String, String> cells, String text) {
		for (java.util.Map.Entry<String, String> e : cells.entrySet()) if (e.getValue().equals(text)) return e.getKey();
		throw new AssertionError("no cell writes " + text);
	}

	private String dots(String letter) {
		return under(code().letters, letter);
	}

	/** The dots of a digit after the sign of numbers; a comma or a period stays in the number, a letter ends it. */
	@Test
	public void numbersInBraille() {
		Told t = new Told();
		Braille b = new Braille(prefs(), code(), null, t);
		String three = under(code().digits, "3");
		for (String mark : new String[] { ",", "." }) {
			b.takes(code().number);
			b.takes(three);
			b.takes(dots(mark));
			b.takes(three);
			Assert.assertEquals("3" + mark + "3", t.now());
			b.clear();
		}
		b.takes(code().number);
		Assert.assertEquals("[Chiffres]", b.offers().toString());
		Assert.assertTrue("the sign of numbers is taken back", b.back());
		Assert.assertEquals("[]", b.offers().toString());
		Assert.assertFalse("nothing waits any more", b.back());
		b.takes(code().capital);
		Assert.assertEquals("[Majuscule]", b.offers().toString());
		b.takes(code().capital);
		Assert.assertEquals("[Capitales]", b.offers().toString());
		Assert.assertTrue(b.back());
		b.takes(dots("a"));
		Assert.assertEquals("a", t.now().replace("!", ""));
		// The same dot twice is one dot.
		b.takes(dots("a") + dots("a"));
		Assert.assertEquals("a", t.now());
		Assert.assertNull(b.how("😀"));
		Assert.assertTrue(b.how("a"), b.how("a").startsWith("point "));
		Assert.assertTrue(b.how("b"), b.how("b").startsWith("points "));
	}

	/** With a pause, the dots wait for one another and say what they would write, letter or digit. */
	@Test
	public void dotsThatWait() {
		prefs().edit().putInt(Braille.PAUSE, 500).commit();
		Told t = new Told();
		Braille b = new Braille(prefs(), code(), null, t);
		b.takes(dots("a"));
		Assert.assertTrue(b.offers().toString(), b.offers().get(0).endsWith("   a"));
		Assert.assertTrue("taken back before they are read", b.back());
		b.takes(code().number);
		org.robolectric.shadows.ShadowLooper.idleMainLooper(600, java.util.concurrent.TimeUnit.MILLISECONDS);
		String one = under(code().digits, "1");
		b.takes(one);
		Assert.assertTrue(b.offers().toString(), b.offers().get(0).endsWith("   1"));
		org.robolectric.shadows.ShadowLooper.idleMainLooper(600, java.util.concurrent.TimeUnit.MILLISECONDS);
		Assert.assertEquals("1", t.now());
	}

	/** How a letter is made is told for those that can be, by each way. */
	@Test
	public void howALetterIsMade() {
		Told t = new Told();
		for (String id : new String[] { Chords.ID, Loops.ID, Pen.ID }) {
			Way w = Way.of(id, c, new HashMap<Character, Float>(), null, t);
			Assert.assertNotNull(id, w.how("e"));
			for (String no : new String[] { "", "ee", "É", "{", "`" }) Assert.assertNull(id + " " + no, w.how(no));
		}
		Way loops = Way.of(Loops.ID, c, new HashMap<Character, Float>(), null, t);
		Set<String> turns = new TreeSet<>();
		for (char l = 'a'; l <= 'z'; l++) {
			String s = loops.how(String.valueOf(l));
			if (s != null) turns.add(s.contains("sens des aiguilles") ? "right" : s.contains("autre sens") ? "left" : "none");
		}
		Assert.assertTrue(turns.toString(), turns.contains("right") && turns.contains("left"));
	}

	/** The capital a word began with ends after a while: the next word is as usual. */
	@Test
	public void theCapitalsOfOneWordRest() {
		CapsWord w = new CapsWord();
		w.toggle();
		Assert.assertTrue(w.on());
		org.robolectric.shadows.ShadowLooper.idleMainLooper(
			Shared.CapsWord.IDLE_SECONDS + 1,
			java.util.concurrent.TimeUnit.SECONDS
		);
		Assert.assertFalse(w.on());
		w.toggle();
		Assert.assertTrue("asked again, it is on again", w.on());
		w.toggle();
		Assert.assertFalse(w.on());
	}

	/** Four shakes at the pace of a step are a walk; faster ones, slower ones or one long pull are not. */
	@Test
	public void theStepsOfAWalk() {
		android.hardware.SensorManager all = c.getSystemService(android.hardware.SensorManager.class);
		Walk none = new Walk(c);
		none.read(true);
		org.robolectric.Shadows.shadowOf(all).addSensor(
			org.robolectric.shadows.ShadowSensor.newInstance(android.hardware.Sensor.TYPE_ACCELEROMETER)
		);
		int[] gaps = { 500, 100, 1500 };
		boolean[] walks = { true, false, false };
		for (int i = 0; i < gaps.length; i++) {
			Walk w = new Walk(c);
			w.read(true);
			long now = 10_000;
			w.felt(9.8f, now);
			for (int n = 0; n < 8; n++) {
				w.felt(13, (now += gaps[i] / 2));
				w.felt(13, now + 1);
				none.felt(n % 2 == 0 ? 13 : 9.8f, now);
				w.felt(9.8f, (now += gaps[i] / 2));
			}
			Assert.assertEquals("every " + gaps[i], walks[i], w.walks(now));
			Assert.assertFalse("a phone without the sensor never walks", none.walks(now));
		}
	}

	// ----- Colors and pictures -----

	/** The hue an icon shows most, whatever is gray, dark or see-through around it. */
	@Test
	public void theColorOfAnIcon() {
		int red = Color.rgb(200, 30, 30),
			blue = Color.rgb(30, 30, 200);
		Assert.assertEquals(red, AppColor.main(new int[] { red, red, blue }));
		Assert.assertEquals(blue, AppColor.main(new int[] { red, blue, blue }));
		Assert.assertEquals(
			blue,
			AppColor.main(new int[] { 0x10c81e1e, 0x10c81e1e, 0xff808080, 0xff808080, 0xff200000, 0xff200000, blue })
		);
		Assert.assertEquals(0, AppColor.main(new int[] { 0xff808080, 0xff202020 }));
	}

	/** A photo turns into JPEG when the field takes it, a drawing into PNG; and into the other one rather than nothing. */
	@Test
	public void theTypeAFieldTakes() {
		String[][] all = {
			{ "image/heic", "image/jpeg,image/png", "image/jpeg" },
			{ "image/avif", "image/jpeg,image/png", "image/jpeg" },
			{ "image/heic", "image/png", "image/png" },
			{ "image/webp", "image/jpeg,image/png", "image/png" },
			{ "image/webp", "image/jpeg", "image/jpeg" },
			{ "image/webp", "image/webp", null },
			{ "image/webp", "audio/mpeg", null },
		};
		for (String[] one : all) {
			final List<String> takes = Arrays.asList(one[1].split(","));
			Assert.assertEquals(one[0] + " for " + one[1], one[2], Fit.asked(field(takes), one[0]));
		}
	}

	private static ClipTips.To field(final List<String> takes) {
		return (ClipTips.To) java.lang.reflect.Proxy.newProxyInstance(
			SmallRulesTest.class.getClassLoader(),
			new Class<?>[] { ClipTips.To.class },
			(p, m, a) -> m.getName().equals("takes") ? takes.contains(a[0]) : null
		);
	}

	// ----- Fields -----

	/** The type of a field says that it takes an address; else its hint does, on one line only. */
	@Test
	public void aFieldForAnAddress() {
		int text = InputType.TYPE_CLASS_TEXT;
		Object[][] all = {
			{ text | InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS, null, true },
			{ text | InputType.TYPE_TEXT_VARIATION_WEB_EMAIL_ADDRESS, null, true },
			{ text, "Votre e-mail", true },
			{ text | InputType.TYPE_TEXT_FLAG_MULTI_LINE, "Votre e-mail", false },
			{ text, "Votre nom", false },
			{ text, null, false },
			{ InputType.TYPE_CLASS_NUMBER, "e-mail", false },
		};
		for (Object[] one : all) {
			EditorInfo a = new EditorInfo();
			a.inputType = (int) one[0];
			a.hintText = (String) one[1];
			Assert.assertEquals(Arrays.toString(one), one[2], Mails.field(a));
		}
	}

	/** Without a field, or in one of digits, Enter ends no line. */
	@Test
	public void whatEnterDoes() {
		EditorInfo text = new EditorInfo(),
			digits = new EditorInfo();
		text.inputType = InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_MULTI_LINE;
		text.imeOptions = EditorInfo.IME_ACTION_SEARCH;
		digits.inputType = InputType.TYPE_CLASS_NUMBER | InputType.TYPE_TEXT_FLAG_MULTI_LINE;
		digits.imeOptions = EditorInfo.IME_ACTION_SEARCH;
		Assert.assertTrue(Enter.of(text).lineHeld);
		Assert.assertFalse(Enter.of(digits).lineHeld);
		Assert.assertEquals(Enter.LINE.icon, Enter.of(null).icon);
	}

	// ----- Names -----

	/** An unknown theme has the name of the usual one. */
	@Test
	public void theNameOfATheme() {
		Assert.assertEquals(Palette.READY_NAMES[0], Palette.named(Palette.READY[0]));
		Assert.assertEquals(Palette.THEME_NAMES[1], Palette.named(Palette.THEMES[1]));
		Assert.assertEquals(Palette.THEME_NAMES[0], Palette.named("gone"));
	}

	/** Two keys trade places; a row that lacks one of them stays. */
	@Test
	public void twoKeysTradePlaces() {
		Assert.assertEquals("space:1.0,back:1.0", Bottom.swap("back,space", "back", "space"));
		Assert.assertNull(Bottom.swap("back,space", "back", "enter"));
		Assert.assertNull(Bottom.swap("back,space", "enter", "space"));
	}

	/** The arrows come on both sides of Space, whether or not the row has a star, a Space or an arrow already. */
	@Test
	public void theArrowsOfARow() {
		String[][] all = {
			{ "page,star,space,back", "page,left,right,star,space,back,delete,deleteword" },
			{ "star,back", "left,right,star,back,delete,deleteword" },
			{ "page,space", "page,left,right,space,delete,deleteword" },
			{ "left,space,back", "left,space,back,delete,deleteword" },
			{ "space,right,word", "space,right,word,delete,deleteword" },
			{ "space,back,space", "left,right,space,back,delete,deleteword,space" },
		};
		for (String[] one : all) Assert.assertEquals(one[1], Bottom.forward(one[0], true).replace(":1.0", ""));
	}

	/** The number a row of keys gives a suggestion. */
	@Test
	public void theNumberOfAKey() {
		Assert.assertEquals(0, Places.number("Digit1", false));
		Assert.assertEquals(9, Places.number("Digit0", false));
		Assert.assertEquals(9, Places.number("F10", true));
		Assert.assertEquals(-1, Places.number("F11", true));
		Assert.assertEquals(-1, Places.number("F1", false));
		Assert.assertEquals(-1, Places.number("Digits", false));
		Assert.assertEquals("a letter key", android.view.KeyEvent.KEYCODE_F, Places.sent("KeyF"));
		Assert.assertEquals(0, Places.sent("Keypad"));
		Assert.assertEquals(0, Places.sent("Oem"));
	}

	/** Words before a cursor, with their spaces; signs in a row go together. */
	@Test
	public void whereAWordBegins() {
		Object[][] all = {
			{ "", 0 },
			{ "   ", 0 },
			{ "un mot", 3 },
			{ "un mot  ", 3 },
			{ "un ...", 3 },
			{ "a!?", 1 },
		};
		for (Object[] one : all)
			Assert.assertEquals((String) one[0], one[1], Eraser.start((String) one[0], ((String) one[0]).length()));
	}
}
