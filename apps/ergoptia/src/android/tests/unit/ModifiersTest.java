package keyboard;

import android.content.SharedPreferences;
import android.graphics.RectF;
import android.view.KeyEvent;
import android.view.View;
import android.view.ViewGroup;
import java.util.ArrayList;
import java.util.List;
import org.junit.Assert;
import org.junit.Before;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.annotation.Config;
import org.robolectric.annotation.GraphicsMode;
import org.robolectric.shadows.ShadowLooper;

/** The row of a terminal: Ctrl, Alt, Escape, Tab and the arrows, as key events. */
@RunWith(RobolectricTestRunner.class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = 34)
public class ModifiersTest {

	private static final String PHONE = "w390dp-h860dp-night-480dpi",
		DAY = "w390dp-h860dp-notnight-480dpi",
		OPEN = "w700dp-h780dp-night-420dpi";
	private static final String[] NAMES = { "Échap", "Tab", "Ctrl", "Alt", "gauche", "haut", "bas", "droite" };

	private final KeyboardTest t = new KeyboardTest();
	/** What the application received: « +CTRL_LEFT^ » for a key pressed with Ctrl, « - » for one released. */
	private final List<String> sent = new ArrayList<String>();

	@Before
	public void french() {
		t.french();
	}

	private void start(int width) throws Exception {
		t.start(width);
		t.k.f = new KeyboardTest.Fake(new View(t.k)) {
			@Override
			public boolean sendKeyEvent(KeyEvent e) {
				sent.add(
					(e.getAction() == KeyEvent.ACTION_DOWN ? "+" : "-") +
						name(e.getKeyCode()) +
						(e.isCtrlPressed() ? "^" : "") +
						(e.isAltPressed() ? "~" : "") +
						(e.isShiftPressed() ? "S" : "")
				);
				return super.sendKeyEvent(e);
			}
		};
		set(
			Store.prefs(t.k).edit().putBoolean("terminalFold", true).putBoolean("caps", false).putBoolean("digitsFold", true)
		);
	}

	private static String name(int code) {
		try {
			for (java.lang.reflect.Field f : KeyEvent.class.getFields())
				if (f.getName().startsWith("KEYCODE_") && f.getInt(null) == code) return f.getName().substring(8);
		} catch (IllegalAccessException e) {
			throw new AssertionError(e);
		}
		throw new AssertionError("key " + code);
	}

	private void set(SharedPreferences.Editor e) {
		e.commit();
		for (int i = 0; i < 2; i++) {
			ShadowLooper.idleMainLooper();
			t.lay();
		}
	}

	/** Every event since the last call. */
	private String sent() {
		String r = sent.toString();
		sent.clear();
		return r;
	}

	private void letter(String s) throws Exception {
		Layout l = (Layout) t.g("layout");
		for (Board.Key q : ((Board) t.g("board")).keys)
			if (q.kind == Board.CHAR && s.equals(l.at(q.code, 0))) {
				t.tap(Board.CHAR, q.code);
				return;
			}
		throw new AssertionError("no key for " + s);
	}

	@Test
	@Config(qualifiers = PHONE)
	public void offUntilAsked() throws Exception {
		t.start(1170);
		for (Board.Key q : ((Board) t.g("board")).keys) Assert.assertNull(Modifiers.label(q.kind));
		SharedPreferences p = Store.prefs(t.k);
		Assert.assertFalse(Modifiers.shown(p, Mode.SPLIT));
		p.edit().putBoolean("terminalFold", true).commit();
		Assert.assertTrue(Modifiers.shown(p, Mode.SPLIT));
		p.edit().putBoolean("terminalOpen", false).commit();
		Assert.assertFalse(Modifiers.shown(p, Mode.SPLIT));
		Assert.assertTrue(Modifiers.shown(p, Mode.WHOLE));
	}

	@Test
	@Config(qualifiers = PHONE)
	public void aloneTheyAreKeys() throws Exception {
		start(1170);
		t.tap(Board.ESCAPE, null);
		Assert.assertEquals("[+ESCAPE, -ESCAPE]", sent());
		t.tap(Board.TAB, null);
		Assert.assertEquals("[+TAB, -TAB]", sent());
		t.tap(Board.ARROW_UP, null);
		Assert.assertEquals("[+DPAD_UP, -DPAD_UP]", sent());
		t.eq("");
	}

	@Test
	@Config(qualifiers = PHONE)
	public void waitForOneKey() throws Exception {
		start(1170);
		t.tap(Board.CTRL, null);
		Assert.assertTrue(t.v.mods.on(Board.CTRL));
		letter("c");
		Assert.assertEquals("[+CTRL_LEFT^, +C^, -C^, -CTRL_LEFT]", sent());
		Assert.assertFalse(t.v.mods.armed());
		letter("c");
		Assert.assertEquals("[]", sent());
		t.eq("c");

		t.tap(Board.CTRL, null);
		t.tap(Board.META, null);
		letter("t");
		Assert.assertEquals("[+CTRL_LEFT^, +ALT_LEFT^~, +T^~, -T^~, -ALT_LEFT^, -CTRL_LEFT]", sent());

		// With the other keys of the keyboard too.
		t.tap(Board.CTRL, null);
		t.tap(Board.LEFT, null);
		Assert.assertEquals("[+CTRL_LEFT^, +DPAD_LEFT^, -DPAD_LEFT^, -CTRL_LEFT]", sent());
		t.tap(Board.META, null);
		t.tap(Board.ENTER, null);
		Assert.assertEquals("[+ALT_LEFT~, +ENTER~, -ENTER~, -ALT_LEFT]", sent());
		t.tap(Board.CTRL, null);
		t.tap(Board.SPACE, null);
		Assert.assertEquals("[+CTRL_LEFT^, +SPACE^, -SPACE^, -CTRL_LEFT]", sent());
		t.tap(Board.CTRL, null);
		t.k.act("delete");
		Assert.assertEquals("[+CTRL_LEFT^, +FORWARD_DEL^, -FORWARD_DEL^, -CTRL_LEFT]", sent());
		t.tap(Board.META, null);
		t.tap(Board.BACK, null);
		Assert.assertEquals("[+ALT_LEFT~, +DEL~, -DEL~, -ALT_LEFT]", sent());
		t.tap(Board.META, null);
		t.tap(Board.TAB, null);
		Assert.assertEquals("[+ALT_LEFT~, +TAB~, -TAB~, -ALT_LEFT]", sent());
		t.tap(Board.META, null);
		t.k.act("linedown");
		Assert.assertEquals("[+ALT_LEFT~, +DPAD_DOWN~, -DPAD_DOWN~, -ALT_LEFT]", sent());

		// A second tap gives up, and so does another field.
		t.tap(Board.CTRL, null);
		t.tap(Board.CTRL, null);
		Assert.assertFalse(t.v.mods.armed());
		t.tap(Board.CTRL, null);
		t.k.onStartInputView(t.k.i, false);
		Assert.assertFalse(t.v.mods.armed());
	}

	/** The capital that Android wants at the start of a sentence is not a Shift, the one the user asks for is. */
	@Test
	@Config(qualifiers = PHONE)
	public void shiftOnlyWhenAsked() throws Exception {
		start(1170);
		set(Store.prefs(t.k).edit().putBoolean("caps", true));
		Assert.assertEquals(1, t.v.shift);
		t.tap(Board.CTRL, null);
		letter("c");
		Assert.assertEquals("[+CTRL_LEFT^, +C^, -C^, -CTRL_LEFT]", sent());
		set(Store.prefs(t.k).edit().putBoolean("caps", false));
		t.v.shift = 0;
		t.tap(Board.SHIFT, null);
		t.tap(Board.CTRL, null);
		letter("v");
		Assert.assertEquals("[+CTRL_LEFT^, +V^S, -V^S, -CTRL_LEFT]", sent());
	}

	@Test
	@Config(qualifiers = PHONE)
	public void keysOfSigns() throws Exception {
		start(1170);
		Assert.assertEquals(KeyEvent.KEYCODE_7, Modifiers.key("7")[0]);
		Assert.assertEquals(KeyEvent.KEYCODE_SLASH, Modifiers.key("/")[0]);
		Assert.assertEquals(KeyEvent.KEYCODE_SEMICOLON, Modifiers.key("\u202f;")[0]);
		Assert.assertNull(Modifiers.key("ab"));
		// No key of a computer writes « é » alone: nothing is sent, nothing is written, and Ctrl ends.
		t.tap(Board.CTRL, null);
		letter("é");
		Assert.assertEquals("[]", sent());
		t.eq("");
		Assert.assertFalse(t.v.mods.armed());
	}

	/** The text of Ctrl reads as AAA asks, waiting or not, in every style and theme. */
	@Test
	@Config(qualifiers = PHONE)
	public void readsInEveryStyle() throws Exception {
		start(1170);
		for (String theme : new String[] { "petrol", "light", "dark", "amber" })
			for (String style : Dress.STYLES) {
				set(Store.prefs(t.k).edit().putString("theme", theme).putString("style", style).putString("edge", "none"));
				for (int i = 0; i < 2; i++) {
					android.graphics.Bitmap b = android.graphics.Bitmap.createBitmap(
						t.v.getWidth(),
						t.v.getHeight(),
						android.graphics.Bitmap.Config.ARGB_8888
					);
					b.eraseColor(t.v.colors.back);
					t.v.draw(new android.graphics.Canvas(b));
					RectF r = row().get(2);
					int fill = b.getPixel((int) r.centerX(), (int) (r.top + r.height() * .15f));
					double best = 1;
					for (int x = (int) r.left + 8; x < r.right - 8; x++) best = Math.max(
						best,
						Palette.contrast(fill, b.getPixel(x, (int) r.centerY()))
					);
					Assert.assertTrue(theme + " " + style + i + " " + best, best >= Palette.TEXT - .1);
					t.tap(Board.CTRL, null);
				}
			}
	}

	/** The keys are drawn once and replayed: Ctrl still lights up, and goes out with the next key. */
	@Test
	@Config(qualifiers = PHONE)
	public void litWhileItWaits() throws Exception {
		start(1170);
		int off = ctrl();
		t.tap(Board.CTRL, null);
		int on = ctrl();
		Assert.assertNotEquals(off, on);
		Assert.assertEquals(on, ctrl());
		letter("c");
		Assert.assertEquals(off, ctrl());
		t.tap(Board.META, null);
		Assert.assertEquals(off, ctrl());
		t.tap(Board.CTRL, null);
		Assert.assertEquals(on, ctrl());
	}

	/** The color of the Ctrl key as it is shown now. */
	private int ctrl() throws Exception {
		android.graphics.Bitmap b = android.graphics.Bitmap.createBitmap(
			t.v.getWidth(),
			t.v.getHeight(),
			android.graphics.Bitmap.Config.ARGB_8888
		);
		t.v.draw(new android.graphics.Canvas(b));
		RectF r = row().get(2);
		return b.getPixel((int) r.centerX(), (int) (r.top + r.height() * .15f));
	}

	/** The three texts keep a margin inside their keys, on every shape, screen, place and text size, and share one size. */
	private void fits(int width) throws Exception {
		start(width);
		float d = t.v.getResources().getDisplayMetrics().density;
		for (String shape : Store.SHAPES)
			for (int text : new int[] { 60, 100, 160 })
				for (String font : KeyboardView.FONTS) {
					set(
						Store.prefs(t.k)
							.edit()
							.putString("shapeFold", shape)
							.putString("font", font)
							.putBoolean("heavy", true)
							.putInt("text", text)
							.putString("theme", "dark")
							.putString("edge", "none")
							.putString("look", "flat")
					);
					android.graphics.Bitmap b = android.graphics.Bitmap.createBitmap(
						t.v.getWidth(),
						t.v.getHeight(),
						android.graphics.Bitmap.Config.ARGB_8888
					);
					b.eraseColor(t.v.colors.back);
					t.v.draw(new android.graphics.Canvas(b));
					String where = width + " " + shape + " " + text + " " + font;
					for (int i : new int[] { 0, 2, 3 }) {
						RectF key = row().get(i);
						int middle = (int) key.centerY(),
							first = -1,
							last = -1,
							fill = b.getPixel((int) key.centerX(), (int) (key.top + 2 * d));
						for (int x = (int) key.left + 2; x < key.right - 2; x++) for (
							int y = middle - (int) (5 * d);
							y < middle + 5 * d;
							y++
						) if (Palette.contrast(fill, b.getPixel(x, y)) > 2) {
							if (first < 0) first = x;
							last = x;
						}
						Assert.assertTrue(where, first > 0);
						Assert.assertTrue(where + " " + i + " left " + (first - key.left) / d, first - key.left >= 3.5f * d);
						Assert.assertTrue(where + " " + i + " right " + (key.right - last) / d, key.right - last >= 3.5f * d);
					}
				}
	}

	@Test
	@Config(qualifiers = PHONE)
	public void textsFitFolded() throws Exception {
		fits(1170);
		t.shot(t.fr, "terminal_fit");
	}

	@Test
	@Config(qualifiers = "w264dp-h860dp-night-480dpi")
	public void textsFitTheNarrowestWindow() throws Exception {
		fits(Stand.LEAST * 3);
		t.shot(t.fr, "terminal_fit_least");
	}

	private List<RectF> row() throws Exception {
		java.lang.reflect.Method box = KeyboardView.class.getDeclaredMethod("box", Board.Key.class, RectF.class);
		box.setAccessible(true);
		List<RectF> l = new ArrayList<RectF>();
		for (Board.Key q : ((Board) t.g("board")).keys)
			if (q.y == 0) {
				RectF r = new RectF();
				box.invoke(t.v, q, r);
				l.add(r);
			}
		return l;
	}

	@Test
	@Config(qualifiers = PHONE)
	public void aboveTheLetters() throws Exception {
		start(1170);
		float d = t.v.getResources().getDisplayMetrics().density;
		List<RectF> l = row();
		Assert.assertEquals(NAMES.length, l.size());
		for (RectF r : l) Assert.assertEquals(l.get(0).width(), r.width(), 1);
		Assert.assertEquals(KeyboardView.SPACE * d, l.get(0).left, 1);
		Assert.assertEquals(KeyboardView.SPACE * d, t.v.getWidth() - l.get(7).right, 1);
		t.tap(Board.CTRL, null);
		t.shot(t.fr, "terminal_phone");
		float before = l.get(0).height();
		int tall = t.v.getHeight();
		set(Store.prefs(t.k).edit().putInt("terminalHeight", 120));
		Assert.assertTrue(row().get(0).height() > before * 1.3f);
		Assert.assertTrue(t.v.getHeight() > tall);
		t.shot(t.fr, "terminal_high");
		// Kept over the signs, which a terminal needs most; away from a field of digits.
		t.tap(Board.CTRL, null);
		set(Store.prefs(t.k).edit().putString("rowFold", "page,space,back,enter"));
		t.tap(Board.PAGE, null);
		Assert.assertEquals(NAMES.length, row().size());
		t.shot(t.fr, "terminal_signs");
	}

	@Test
	@Config(qualifiers = OPEN)
	public void overEachHand() throws Exception {
		start(1838);
		List<RectF> l = row();
		Assert.assertEquals(NAMES.length, l.size());
		Assert.assertEquals(l.get(0).width(), l.get(3).width(), 1);
		Assert.assertTrue("" + l, l.get(4).left - l.get(3).right > 2 * l.get(1).left - 2 * l.get(0).right);
		t.shot(t.fr, "terminal_open");
		set(Store.prefs(t.k).edit().putBoolean("whole", true));
		l = row();
		Assert.assertEquals(l.get(2).left - l.get(1).right, l.get(4).left - l.get(3).right, 1);
		t.shot(t.fr, "terminal_whole");
	}

	@Test
	@Config(qualifiers = PHONE)
	public void saidToAScreenReader() throws Exception {
		start(1170);
		t.tap(Board.CTRL, null);
		StringBuilder all = new StringBuilder();
		android.view.accessibility.AccessibilityNodeProvider n = t.v.getAccessibilityNodeProvider();
		for (int i = 0; ; i++) {
			android.view.accessibility.AccessibilityNodeInfo x = n.createAccessibilityNodeInfo(i);
			if (x == null) break;
			all.append(x.getContentDescription()).append(';');
		}
		for (String s : new String[] { "Ctrl pour la touche suivante, active;", "Alt pour la touche suivante;", "Échap;" })
			Assert.assertTrue(all.toString(), all.toString().contains(s));
	}

	@Test
	@Config(qualifiers = DAY)
	public void settings() throws Exception {
		Reglages a = t.page();
		Store.prefs(a).edit().putBoolean("terminalFold", true).commit();
		a.show(Reglages.SHAPE);
		ShadowLooper.idleMainLooper();
		ViewGroup all = (ViewGroup) ((ViewGroup) a.findViewById(android.R.id.content)).getChildAt(0);
		all.measure(
			View.MeasureSpec.makeMeasureSpec(all.getWidth(), View.MeasureSpec.EXACTLY),
			View.MeasureSpec.makeMeasureSpec(2 * all.getHeight(), View.MeasureSpec.EXACTLY)
		);
		all.layout(0, 0, all.getMeasuredWidth(), all.getMeasuredHeight());
		Assert.assertNotNull(t.named(all, "Hauteur de cette rangée"));
		t.shot(all, "terminal_settings");
	}
}
