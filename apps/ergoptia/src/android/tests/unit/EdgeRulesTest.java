package keyboard;

import static org.junit.Assert.*;

import android.content.Context;
import android.content.SharedPreferences;
import android.view.KeyEvent;
import android.view.MotionEvent;
import android.view.View;
import android.view.inputmethod.EditorInfo;
import ergopti.taphold.TapHoldData;
import java.io.*;
import java.nio.file.Files;
import java.util.*;
import org.json.JSONObject;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.annotation.*;

/** Rules of the settings, of the files and of the tools where they stop: nothing known, nothing told, one too many. */
@Config(sdk = 34, qualifiers = "w390dp-h860dp-xhdpi")
public class EdgeRulesTest extends Bench {

	private final Context c = RuntimeEnvironment.getApplication();

	private SharedPreferences prefs() {
		return Store.prefs(c);
	}

	// ----- Keys sent to an application -----

	/** Each action of a board has the key a computer has for it; the others have none. */
	@Test
	public void theKeyOfAnAction() {
		int[][] all = {
			{ Board.ESCAPE, KeyEvent.KEYCODE_ESCAPE },
			{ Board.TAB, KeyEvent.KEYCODE_TAB },
			{ Board.LEFT, KeyEvent.KEYCODE_DPAD_LEFT },
			{ Board.RIGHT, KeyEvent.KEYCODE_DPAD_RIGHT },
			{ Board.ARROW_UP, KeyEvent.KEYCODE_DPAD_UP },
			{ Board.ARROW_DOWN, KeyEvent.KEYCODE_DPAD_DOWN },
			{ Board.BACK, KeyEvent.KEYCODE_DEL },
			{ Board.DELETE, KeyEvent.KEYCODE_FORWARD_DEL },
			{ Board.ENTER, KeyEvent.KEYCODE_ENTER },
			{ Board.CHAR, 0 },
		};
		for (int[] one : all) assertEquals("kind " + one[0], one[1], Modifiers.key(one[0]));
	}

	/** A sign is sent as the one key that writes it, with Shift when it needs it; a letter no keyboard has is not. */
	@Test
	public void theKeyOfASign() {
		assertEquals(KeyEvent.KEYCODE_Z, Modifiers.key("Z")[0]);
		assertEquals(KeyEvent.KEYCODE_9, Modifiers.key("9")[0]);
		assertEquals(KeyEvent.KEYCODE_SPACE, Modifiers.key(" ")[0]);
		assertNull(Modifiers.key("ab"));
		assertNull(Modifiers.key("я"));
		for (String s : new String[] { "!", "@", "?", "&", "(", "é", "ê", "ñ", "/", ";" }) {
			int[] key = Modifiers.key(s);
			if (key != null) assertNotEquals(s, KeyEvent.KEYCODE_UNKNOWN, key[0]);
			if (key != null) assertFalse(s, KeyEvent.isModifierKey(key[0]));
		}
	}

	/** The name of a key of a computer gives its event, or none for a sign. */
	@Test
	public void theEventOfAKey() {
		assertEquals(KeyEvent.KEYCODE_Q, Places.sent("KeyQ"));
		assertEquals(KeyEvent.KEYCODE_7, Places.sent("Digit7"));
		assertEquals("as long as the name of a letter", 0, Places.sent("Oops"));
		assertEquals(0, Places.sent("Nothing"));
		assertNull("no key of the layer", Navigation.on(prefs(), "KeyInconnue"));
	}

	/** The key beside the left Shift: an ANSI keyboard writes it from the corner, an Apple one trades the two. */
	@Test
	public void theKeyInTheCorner() throws Exception {
		Layout with = Layout.parse("x", "{\"name\":\"x\",\"rows\":{\"IntlBackslash\":[\"ê\"]},\"dead\":{}}"),
			without = Layout.parse("x", "{\"name\":\"x\",\"rows\":{\"KeyA\":[\"a\"]},\"dead\":{}}"),
			made = Layout.parse("x", "{\"name\":\"x\",\"ansi\":true,\"rows\":{\"IntlBackslash\":[\"ê\"]},\"dead\":{}}");
		assertEquals("IntlBackslash", Places.code("Backquote", Places.ANSI, with));
		assertEquals("Backquote", Places.code("Backquote", Places.ANSI, without));
		assertEquals("Backquote", Places.code("Backquote", Places.ANSI, made));
		assertEquals("KeyA", Places.code("KeyA", Places.ANSI, with));
		assertEquals("IntlBackslash", Places.code("Backquote", Places.APPLE, with));
		assertEquals("Backquote", Places.code("IntlBackslash", Places.APPLE, with));
		assertEquals("KeyA", Places.code("KeyA", Places.APPLE, with));
	}

	@Test
	public void whatTheOneShotShiftWrites() {
		assertEquals(TapHoldData.ONE_SHOT_MAGIC, Roles.once(Hotstrings.MAGIC));
		assertNull(Roles.once("\u0000"));
		String first = TapHoldData.ONE_SHOT_RESULTS[0];
		assertEquals(first.substring(1), Roles.once(first.substring(0, 1)));
	}

	// ----- The settings -----

	/** The applications seen stay fifty at most, but those with a choice of their own, however old. */
	@Test
	public void theApplicationsSeen() {
		SharedPreferences p = prefs();
		PerApp.see(p, "app.own");
		p.edit().putString(PerApp.key("app.own", PerApp.CORRECT), "off").commit();
		PerApp.see(p, "app.old");
		for (int i = 0; i < 200; i++) PerApp.see(p, "app.n" + i);
		PerApp.see(p, "");
		List<String> l = PerApp.seen(p);
		assertEquals("app.n199", l.get(0));
		assertTrue("its choice would be lost", l.contains("app.own"));
		assertFalse(l.contains("app.old"));
		assertTrue("" + l.size(), l.size() < 100);
		assertTrue(PerApp.isKey(PerApp.key("a", PerApp.TIPS)));
		assertFalse(PerApp.isKey("layout"));
		assertFalse("everything cleared", PerApp.isKey(null));
	}

	/** Without the file of the application, as while it starts, the settings are read all the same. */
	@Test
	public void settingsBeforeTheApplication() {
		prefs().edit().putString("layout", "bepo").commit();
		Context early = new android.content.ContextWrapper(c) {
			@Override
			public Context getApplicationContext() {
				return null;
			}
		};
		assertEquals("bepo", Store.prefs(early).getString("layout", ""));
		assertEquals("bepo", prefs().getString("layout", ""));
		assertFalse("a layout the library does not have", Store.has(c, "inconnu"));
		assertTrue(Store.has(c, "bepo"));
	}

	/** An emoji written as it is drawn forgets its tone, and the most used never pass the number asked. */
	@Test
	public void theTonesAreForgotten() {
		Emoji.Catalog all = Emoji.catalog(c);
		EmojiUses u = new EmojiUses(prefs());
		Emoji e = all.get("👍");
		u.choose(e, "👍🏽");
		assertEquals("👍🏽", new EmojiUses(prefs()).written(e));
		u.choose(e, e.text);
		assertEquals(e.text, new EmojiUses(prefs()).written(e));
		u.use("inconnu");
		u.use("👍");
		List<Emoji> most = u.most(all, 3);
		assertEquals(3, most.size());
		assertEquals("what the font does not know is left out", "👍", most.get(0).text);
	}

	/** Two people whose names differ by an accent: the one most contacts bear comes first. */
	@Test
	public void theSameLettersTwice() {
		Names n = new Names();
		n.add("Léa Martin");
		n.add("Lea Petit");
		n.add("Léa Durand");
		List<String> l = n.each();
		assertTrue(l.toString(), l.indexOf("Léa") >= 0 && l.indexOf("Léa") < l.indexOf("Lea"));
		// A phone without an application of contacts.
		Shadows.shadowOf((android.app.Application) c).grantPermissions(android.Manifest.permission.READ_CONTACTS);
		prefs().edit().putBoolean(Names.CONTACTS, true).commit();
		assertEquals("[]", Names.read(c).each().toString());
	}

	// ----- The style of the emojis -----

	/** The fonts that no longer serve leave, and nothing else of the folder does. */
	@Test
	public void whatLeavesWithAStyle() throws Exception {
		String[] stay = { "emojis-own.ttf", "emojis-noto-1.part", "autre.ttf" },
			leave = { "emojis-noto-1.ttf", "emojis-ancien-2.ttf" };
		for (String[] all : new String[][] { stay, leave })
			for (String s : all) Files.write(new File(c.getFilesDir(), s).toPath(), new byte[] { 1 });
		EmojiStyle.sync(c);
		for (String s : stay) assertTrue(s, new File(c.getFilesDir(), s).isFile());
		for (String s : leave) assertFalse(s, new File(c.getFilesDir(), s).exists());
	}

	/** A test version without addresses says that it has not the emojis chosen. */
	@Test
	public void aVersionWithoutEmojis() {
		String list = "https://example.org/\ncarres\tcarres.ttf\t9\t" + "0".repeat(64) + "\tCarrés\tNous\t42\n";
		EmojiStyle.list = list;
		assertEquals("", EmojiStyle.status(c));
		prefs().edit().putString(EmojiStyle.STYLE, "carres").commit();
		EmojiStyle.list = "sans adresse" + list.substring(list.indexOf('\n'));
		String said = EmojiStyle.status(c);
		EmojiInfo none = new EmojiInfo();
		assertFalse("a field that tells nothing", EmojiStyle.field(c, none));
		none.extras = new android.os.Bundle();
		assertFalse(EmojiStyle.field(c, none));
		assertEquals("Cette version d’essai n’a pas ces emojis", said);
	}

	private static final class EmojiInfo extends EditorInfo {}

	/** A file that has the tables of a colored font and nothing in them is no font, and the former choice stays. */
	@Test
	public void aFontThatIsNone() throws Exception {
		File own = EmojiStyle.own(c);
		for (byte[] b : new byte[][] { {}, "ceci n’est pas une police".getBytes("UTF-8") })
			try {
				EmojiStyle.keep(c, new ByteArrayInputStream(b));
				fail("kept");
			} catch (IOException e) {
				assertTrue(e.getMessage(), e.getMessage().contains("police d’emojis"));
			}
		assertFalse(own.exists());
		assertFalse(new File(c.getFilesDir(), "own.part").exists());
		assertEquals("", prefs().getString(EmojiStyle.STYLE, ""));
	}

	// ----- What is drawn with a finger -----

	/** A stroke keeps only points apart from each other, and a movement without a start draws nothing. */
	@Test
	public void theInkOfALetter() {
		Ink i = new Ink(1);
		i.to(5, 5);
		assertFalse(i.wet());
		assertEquals("", i.points());
		i.begin(10, 10);
		i.to(10.4f, 10);
		assertEquals("too near", 2, i.points().length());
		i.to(60, 90);
		assertEquals("<Z", i.points().substring(2));
		assertTrue(i.wet());
		i.dry();
		assertEquals("", i.points());
	}

	/** A turn around the middle writes when it comes back; before it wrote, lifting the finger ends nothing. */
	@Test
	public void aTurnThatEnds() {
		Loop l = new Loop(0, 0, 10, 0, 0);
		assertFalse("nothing written yet", l.ends());
		l.to(0, -50);
		assertFalse(l.ends());
		assertEquals(1, l.to(0, 0).length);
		assertTrue(l.ends());
		l.to(0, -50);
		assertFalse("out again", l.ends());
	}

	// ----- A board of columns -----

	private static String kinds(Board b) {
		StringBuilder s = new StringBuilder();
		for (Board.Key k : b.keys) if (k.y < 3) s.append(k.kind == Board.CHAR ? k.code : "" + k.kind).append(' ');
		return s.toString();
	}

	/** The keys beside the letters keep what they do, and the digits leave when nobody wants them. */
	@Test
	public void theOuterKeysOfColumns() throws Exception {
		Layout l = Layout.parse(
			"x",
			"{\"name\":\"x\",\"rows\":{\"KeyT\":[\"t\"],\"KeyY\":[\"y\"],\"Digit1\":[\"1\"],\"Minus\":[\"-\"],\"Equal\":[\"=\"],\"Backquote\":[\"$\"]},\"dead\":{}}"
		);
		String[][] keys = {
			{ "Digit1", "0", "0", "1" },
			{ "Backquote", "1", "0", "1" },
			{ "Minus", "2", "0", "1" },
			{ "Equal", "9", "2", "2" },
			{ "Tab", "0", "1", "1" },
			{ "KeyT", "4", "1", "1" },
			{ "KeyY", "7", "1", "1" },
			{ "Enter", "8", "1", "1" },
			{ "Backspace", "9", "1", "1" },
			{ "CapsLock", "0", "2", "1" },
			{ "ShiftLeft", "1", "2", "1" },
			{ "ShiftRight", "4", "1", "1" },
			{ "KeyZ", "2", "2", "1" },
		};
		String without = kinds(Board.columns(l, keys, 0, false, "", false)),
			with = kinds(Board.columns(l, keys, 0, true, "", false));
		for (String s : new String[] { "Digit1", "Minus", "Backquote" }) {
			assertFalse(without, without.contains(s));
			assertTrue(with, with.contains(s));
		}
		for (String b : new String[] { without, with }) {
			assertTrue("under the thumb rather than above", b.contains("Equal"));
			assertFalse("the layout has no such key", b.contains("KeyZ"));
			for (int kind : new int[] { Board.TAB, Board.ENTER, Board.BACK, Board.STAR, Board.SHIFT })
				assertTrue(kind + " in " + b, (" " + b).contains(" " + kind + " "));
			assertTrue("a letter keeps the place a Shift would take", b.contains("KeyT"));
		}
	}

	// ----- The microphone -----

	/** The question goes when Android closes it without an answer, or late with a no; only a no nobody read opens a page. */
	@Test
	public void theQuestionWithoutAnswer() {
		String[] asked = { Dictee.PERMISSION };
		int[][] answers = { {}, { 0 }, { -1 } };
		for (int i = 0; i < answers.length; i++) {
			org.robolectric.android.controller.ActivityController<Micro> a = Robolectric.buildActivity(Micro.class).setup();
			Micro m = a.get();
			if (i == 2) org.robolectric.shadows.ShadowSystemClock.advanceBy(java.time.Duration.ofSeconds(5));
			m.onRequestPermissionsResult(1, asked, answers[i]);
			assertTrue(m.isFinishing());
			for (android.content.Intent x; (x = Shadows.shadowOf(m).getNextStartedActivity()) != null; ) assertNotEquals(
				"answer " + i,
				android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
				x.getAction()
			);
		}
		// Turned while it asks: the question is not asked twice.
		Micro again = Robolectric.buildActivity(Micro.class).create(new android.os.Bundle()).get();
		assertNull(Shadows.shadowOf(again).getLastRequestedPermission());
	}

	// ----- The field of a page -----

	private static void tapped(View f, int action) {
		MotionEvent e = MotionEvent.obtain(0, 0, action, 1, 5, 0);
		f.onTouchEvent(e);
		e.recycle();
	}

	/** Whether something is drawn. */
	private static boolean ink(View f) {
		android.graphics.Bitmap b = AccessTest.drawn(f);
		for (int x = 0; x < b.getWidth(); x++) if (b.getPixel(x, 5) != b.getPixel(b.getWidth() - 1, 5)) return true;
		return false;
	}

	/** A tap moves the cursor of a field that has a text and that the keys write in, and only then. */
	@Test
	public void aTapInAField() throws Exception {
		Page page = new Page(c, Palette.of(c), 600) {
			int height() {
				return 0;
			}

			void entered() {}
		};
		int[] moved = { 0 };
		PageInput input = new PageInput(page, () -> moved[0]++);
		Page.Field f = page.new Field(input, "Rechercher", null);
		page.addView(f, new android.widget.FrameLayout.LayoutParams(600, 100));
		Robolectric.setupActivity(android.app.Activity.class).setContentView(page);
		org.robolectric.shadows.ShadowLooper.idleMainLooper();
		tapped(f, MotionEvent.ACTION_UP);
		assertEquals("no key writes here", 0, moved[0]);
		f.live(true);
		tapped(f, MotionEvent.ACTION_UP);
		assertEquals("nothing to move in", 0, moved[0]);
		assertTrue("the cursor before the hint", ink(f));
		input.set("bonjour");
		f.show();
		int all = moved[0];
		tapped(f, MotionEvent.ACTION_DOWN);
		assertEquals("the finger is still down", all, moved[0]);
		assertEquals(7, input.cursor());
		tapped(f, MotionEvent.ACTION_UP);
		assertEquals(all + 1, moved[0]);
		assertEquals("at the finger", 0, input.cursor());
	}

	// ----- The training -----

	/** An own board whose touches make no word asks for its letters one by one, then starts again. */
	@Test
	public void aBoardWithoutWords() throws Exception {
		StringBuilder rows = new StringBuilder(),
			keys = new StringBuilder();
		String signs = "zqxwkjvb1234567890&(-_";
		for (int i = 0; i < signs.length(); i++) {
			rows
				.append(i == 0 ? "" : ",")
				.append("\"k")
				.append(i)
				.append("\":[\"")
				.append(signs.charAt(i))
				.append("\"]");
			keys
				.append(i == 0 ? "" : ",")
				.append("{\"x\":")
				.append(i % 6)
				.append(",\"y\":")
				.append(i / 6)
				.append(",\"w\":1,\"h\":1}");
		}
		String json =
			"{\"name\":\"Sans mots\",\"rows\":{" +
			rows +
			"},\"dead\":{},\"board\":{\"columns\":6,\"rows\":4,\"row\":60,\"most\":80,\"keys\":[" +
			keys +
			"]}}";
		Store.choose(c, OwnLayouts.keep(c, new JSONObject(json), new JSONObject(), null));
		Practice p = Robolectric.buildActivity(Practice.class).setup().get();
		java.lang.reflect.Field f = Practice.class.getDeclaredField("words");
		f.setAccessible(true);
		assertEquals("[bjkqvwxz]", f.get(p).toString());
	}
}
