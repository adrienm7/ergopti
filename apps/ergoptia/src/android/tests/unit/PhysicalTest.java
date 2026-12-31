package keyboard;

import android.content.res.Configuration;
import android.view.KeyEvent;
import android.view.View;
import org.junit.Assert;
import org.junit.Test;
import org.robolectric.RuntimeEnvironment;
import org.robolectric.annotation.Config;

/** Suggestions and correction while the letters come from a Bluetooth or USB keyboard. */
public class PhysicalTest extends Bench {

	private static final int ALT = KeyEvent.META_ALT_ON | KeyEvent.META_ALT_LEFT_ON,
		CTRL = KeyEvent.META_CTRL_ON | KeyEvent.META_CTRL_LEFT_ON,
		SPACE = 57,
		F1 = 59;

	private boolean key(int code, int scan, int meta) {
		boolean taken = k.onKeyDown(code, new KeyEvent(0, 0, 0, code, 0, meta, 1, scan));
		lay();
		return taken;
	}

	/** The scan code of each letter of the French layout this test types with. */
	private void letters(String s) throws Exception {
		Layout l = (Layout) g("layout");
		for (char c : s.toCharArray()) {
			int scan = 0;
			for (int i = 1; i < 100 && scan == 0; i++) {
				String place = place(i);
				if (place != null && String.valueOf(c).equals(l.at(place, 0))) scan = i;
			}
			Assert.assertTrue("no key for " + c, c == ' ' || scan > 0);
			Assert.assertTrue(key(KeyEvent.KEYCODE_A, c == ' ' ? SPACE : scan, 0));
		}
	}

	private static String place(int scan) throws Exception {
		java.lang.reflect.Field f = Places.class.getDeclaredField("NAMES");
		f.setAccessible(true);
		return ((String[]) f.get(null))[scan];
	}

	private void open() throws Exception {
		start(1080);
		ready();
	}

	@Test
	public void theBarStaysAloneFromTheFirstKeyOn() throws Exception {
		open();
		int whole = v.getHeight();
		letters("b");
		Assert.assertTrue(v.alone);
		Assert.assertEquals((int) v.bar, v.getHeight());
		Assert.assertTrue(whole > 3 * v.getHeight());
		// Its button brings the keys back, until the next key.
		draws();
		android.graphics.RectF back = (android.graphics.RectF) g("keysBox");
		press(0, back);
		press(1, back);
		lay();
		Assert.assertFalse(v.alone);
		Assert.assertEquals(whole, v.getHeight());
		letters("o");
		Assert.assertTrue(v.alone);
	}

	private void draws() throws Exception {
		shot(fr, "physical");
	}

	@Test
	public void aNumberChoosesASuggestion() throws Exception {
		open();
		letters("mer");
		draws();
		String second = v.tips.get(1).label;
		Assert.assertTrue(key(KeyEvent.KEYCODE_2, 3, ALT));
		eq(second + " ");
		// Without a suggestion of that number, the shortcut stays that of the application.
		k.f.e.clear();
		letters("mer");
		Assert.assertFalse(key(KeyEvent.KEYCODE_2, 3, CTRL));
		set(Clavier.PHYSICAL_PICK, "ctrl");
		draws();
		String first = v.tips.get(0).label;
		Assert.assertFalse(key(KeyEvent.KEYCODE_1, 2, ALT));
		Assert.assertFalse(key(KeyEvent.KEYCODE_1, 2, CTRL | KeyEvent.META_SHIFT_ON));
		Assert.assertTrue(key(KeyEvent.KEYCODE_1, 2, CTRL));
		eq(first + " ");
		k.f.e.clear();
		set(Clavier.PHYSICAL_PICK, "function");
		letters("mer");
		draws();
		first = v.tips.get(0).label;
		Assert.assertTrue(key(KeyEvent.KEYCODE_F1, F1, 0));
		eq(first + " ");
		k.f.e.clear();
		set(Clavier.PHYSICAL_PICK, "none");
		letters("mer");
		Assert.assertFalse(key(KeyEvent.KEYCODE_F1, F1, 0));
		Assert.assertFalse(key(KeyEvent.KEYCODE_1, 2, ALT));
	}

	/** A key held down repeats: it must not write the next suggestions one after the other. */
	@Test
	public void aNumberHeldDownChoosesOnce() throws Exception {
		open();
		letters("mer");
		draws();
		String first = v.tips.get(0).label;
		Assert.assertTrue(key(KeyEvent.KEYCODE_1, 2, ALT));
		draws();
		Assert.assertTrue(k.onKeyDown(KeyEvent.KEYCODE_1, new KeyEvent(0, 0, 0, KeyEvent.KEYCODE_1, 5, ALT, 1, 2)));
		eq(first + " ");
	}

	@Test
	public void spaceCorrectsThere() throws Exception {
		open();
		letters("etait ");
		Assert.assertTrue(k.f.e.toString(), k.f.e.toString().equalsIgnoreCase("était "));
	}

	@Test
	public void aScreenReaderHearsTheNumbers() throws Exception {
		open();
		letters("mer");
		draws();
		java.lang.reflect.Method m = KeyboardView.class.getDeclaredMethod("parts");
		m.setAccessible(true);
		StringBuilder all = new StringBuilder();
		java.util.List<?> parts = (java.util.List<?>) m.invoke(v);
		for (Object p : parts) all.append(((Spoken.Part) p).name).append('\n');
		Assert.assertTrue(all.toString(), all.toString().startsWith("Afficher les touches\n"));
		Assert.assertTrue(all.toString(), all.toString().contains(", Alt 1\n"));
		Assert.assertFalse(all.toString(), all.toString().contains("Espace\n"));
		// And the first of them brings the keys back.
		((Spoken.Part) parts.get(0)).press.run();
		Assert.assertFalse(v.alone);
	}

	@Test
	@Config(qualifiers = "+fr-keysexposed-qwerty")
	public void theBarOpensByItselfWithAPhysicalKeyboard() throws Exception {
		open();
		Assert.assertTrue(k.onEvaluateInputViewShown());
		Assert.assertTrue(k.onShowInputRequested(0, false));
		Assert.assertTrue(v.alone);
		// The keyboard is turned off: the keys are back.
		Configuration c = new Configuration(k.getResources().getConfiguration());
		c.keyboard = Configuration.KEYBOARD_NOKEYS;
		k.onConfigurationChanged(c);
		k.onStartInputView(k.i, false);
		Assert.assertFalse(((KeyboardView) f(k, "view")).alone);
	}

	/** The setting of Android that shows the keys beside a physical keyboard changes without a word to ours. */
	@Test
	@Config(qualifiers = "+fr-keysexposed-qwerty")
	public void theSettingOfAndroidIsAskedAtEachField() throws Exception {
		Told t = org.robolectric.Robolectric.buildService(Told.class).create().get();
		k = t;
		k.f = new Fake(new View(k));
		W = 1080;
		fr = (android.widget.FrameLayout) k.onCreateInputView();
		v = (KeyboardView) fr.getChildAt(1);
		for (boolean shows : new boolean[] { true, false, true }) {
			t.shows = shows;
			k.onStartInput(k.i, false);
			k.onStartInputView(k.i, false);
			lay();
			Assert.assertEquals(!shows, v.alone);
		}
		// Asked back by the user, the keys stay from field to field, until a real key.
		t.shows = false;
		k.onStartInputView(k.i, false);
		k.raise();
		k.onStartInputView(k.i, false);
		Assert.assertFalse(v.alone);
		key(KeyEvent.KEYCODE_A, 30, 0);
		Assert.assertTrue(v.alone);
	}

	static class Told extends K {

		boolean shows;

		@Override
		boolean besidePhysical() {
			return shows;
		}
	}

	/** Android tells of more than one kind of keyboard, and of one folded away. */
	@Test
	public void theBarOpensOnlyBesideAKeyboardInUse() throws Exception {
		open();
		int[][] all = {
			{ Configuration.KEYBOARD_QWERTY, Configuration.HARDKEYBOARDHIDDEN_NO, 1 },
			{ Configuration.KEYBOARD_12KEY, Configuration.HARDKEYBOARDHIDDEN_NO, 1 },
			{ Configuration.KEYBOARD_QWERTY, Configuration.HARDKEYBOARDHIDDEN_YES, 0 },
			{ Configuration.KEYBOARD_UNDEFINED, Configuration.HARDKEYBOARDHIDDEN_NO, 0 },
		};
		for (int[] x : all) {
			Configuration c = new Configuration(k.getResources().getConfiguration());
			c.keyboard = x[0];
			c.hardKeyboardHidden = x[1];
			k.onConfigurationChanged(c);
			java.lang.reflect.Field f = Clavier.class.getDeclaredField("attached");
			f.setAccessible(true);
			Assert.assertEquals(x[0] + "/" + x[1], x[2] == 1, f.get(k));
		}
	}

	/** Without the bar there is nothing to keep: Android decides, as it did. */
	@Test
	@Config(qualifiers = "+fr-keysexposed-qwerty")
	public void withoutABarAndroidDecides() throws Exception {
		open();
		for (String off : new String[] { Clavier.PHYSICAL, Clavier.PHYSICAL_BAR, "bar" }) {
			Store.prefs(k).edit().putBoolean(off, false).commit();
			Assert.assertFalse(off, k.onEvaluateInputViewShown());
			Assert.assertFalse(off, k.onShowInputRequested(0, false));
			Store.prefs(k).edit().putBoolean(off, true).commit();
			Assert.assertTrue(off, k.onEvaluateInputViewShown());
		}
	}

	@Test
	public void withoutTheOptionNothingMoves() throws Exception {
		open();
		Store.prefs(k).edit().putBoolean(Clavier.PHYSICAL_BAR, false).commit();
		int whole = v.getHeight();
		letters("mer");
		Assert.assertFalse(v.alone);
		Assert.assertEquals(whole, v.getHeight());
		Assert.assertFalse(key(KeyEvent.KEYCODE_1, 2, ALT));
	}

	/** The first key of a field calls the bar when the application did not, once: closed since, it stays closed. */
	@Test
	public void theFirstKeyCallsTheBar() throws Exception {
		Hidden h = org.robolectric.Robolectric.buildService(Hidden.class).create().get();
		h.f = new Fake(new View(h));
		h.onStartInput(h.i, false);
		for (int i = 0; i < 3; i++) h.onKeyDown(KeyEvent.KEYCODE_A, new KeyEvent(0, 0, 0, KeyEvent.KEYCODE_A, 0, 0, 1, 30));
		Assert.assertEquals(3, h.f.e.length());
		Assert.assertEquals(1, h.calls);
		// No suggestion is in sight: the shortcut is the application's.
		Assert.assertFalse(h.onKeyDown(KeyEvent.KEYCODE_1, new KeyEvent(0, 0, 0, KeyEvent.KEYCODE_1, 0, ALT, 1, 2)));
		h.onStartInput(h.i, false);
		h.onKeyDown(KeyEvent.KEYCODE_A, new KeyEvent(0, 0, 0, KeyEvent.KEYCODE_A, 0, 0, 1, 30));
		Assert.assertEquals(2, h.calls);
	}

	static class Hidden extends K {

		int calls;

		@Override
		public boolean isInputViewShown() {
			return false;
		}

		@Override
		void call() {
			calls++;
		}
	}

	/** A floating keyboard leaves its place to a bar on the whole width, and takes it back. */
	@Test
	public void theBarOfAFloatingKeyboardStandsAtTheBottom() throws Exception {
		Store.prefs(RuntimeEnvironment.getApplication())
			.edit()
			.putString(Stand.WHERE + Posture.UPRIGHT.end, Stand.FLOAT)
			.putString(Stand.WHERE + Posture.UNFOLDED.end, Stand.FLOAT)
			.commit();
		open();
		Stage s = new Stage(k, fr, v, k);
		java.lang.reflect.Field f = Clavier.class.getDeclaredField("stage");
		f.setAccessible(true);
		f.set(k, s);
		place(s);
		int narrow = v.getWidth();
		Assert.assertTrue(narrow < 1080);
		letters("b");
		place(s);
		Assert.assertEquals(1080, v.getWidth());
		Assert.assertEquals((int) v.bar, s.getHeight());
		android.inputmethodservice.InputMethodService.Insets o = new android.inputmethodservice.InputMethodService.Insets();
		o.touchableInsets = -1;
		s.insets(o);
		Assert.assertEquals("the application is not told of a floating keyboard", -1, o.touchableInsets);
		k.raise();
		place(s);
		Assert.assertEquals(narrow, v.getWidth());
	}

	private static void place(View s) {
		s.measure(
			View.MeasureSpec.makeMeasureSpec(1080, View.MeasureSpec.EXACTLY),
			View.MeasureSpec.makeMeasureSpec(2000, View.MeasureSpec.AT_MOST)
		);
		s.layout(0, 0, s.getMeasuredWidth(), s.getMeasuredHeight());
	}

	/** Only its own combination chooses: any other one is a shortcut of the application. */
	@Test
	public void otherShortcutsReachTheApplication() throws Exception {
		open();
		letters("mer");
		draws();
		int shift = KeyEvent.META_SHIFT_ON | KeyEvent.META_SHIFT_LEFT_ON;
		for (int meta : new int[] { ALT | CTRL, ALT | shift, ALT | KeyEvent.META_META_ON | KeyEvent.META_META_LEFT_ON })
			Assert.assertFalse(key(KeyEvent.KEYCODE_1, 2, meta));
		Assert.assertFalse("a letter", key(KeyEvent.KEYCODE_Q, 16, ALT));
		set(Clavier.PHYSICAL_PICK, "function");
		for (int meta : new int[] { ALT, CTRL }) Assert.assertFalse(key(KeyEvent.KEYCODE_F1, F1, meta));
		Assert.assertFalse(key(KeyEvent.KEYCODE_F11, 87, 0));
		set(Clavier.PHYSICAL_PICK, "ctrl");
		Assert.assertFalse(key(KeyEvent.KEYCODE_1, 2, ALT | CTRL));
		eq("mer");
	}

	/** While the buttons cover the suggestions, no number is in sight. */
	@Test
	public void theButtonsHideTheNumbers() throws Exception {
		open();
		Store.prefs(k).edit().putBoolean(KeyboardView.MORE_STAYS, true).commit();
		letters("mer");
		draws();
		press(0, (android.graphics.RectF) g("moreBox"));
		draws();
		Assert.assertNull(v.numbered(0));
		// Under the bar there is nothing to touch.
		ev(0, 5, v.bar + 50);
		ev(1, 5, v.bar + 50);
		eq("mer");
	}

	@Test
	public void aPageThatIsWrittenInKeepsTheKeysOfTheScreen() throws Exception {
		open();
		Emojis page = picker();
		PageInput s = new PageInput(
			page,
			new Runnable() {
				public void run() {}
			}
		);
		k.aside(s);
		k.onKeyDown(KeyEvent.KEYCODE_A, new KeyEvent(0, 0, 0, KeyEvent.KEYCODE_A, 0, 0, 1, 30));
		Assert.assertFalse(v.alone);
	}

	/** The pages need the height of the keys, which the bar alone does not have. */
	@Test
	public void aPageOpensOverTheKeys() throws Exception {
		open();
		int whole = v.getHeight();
		letters("b");
		View page = picker();
		Assert.assertFalse(v.alone);
		Assert.assertEquals(whole, page.getHeight());
		letters("o");
		Assert.assertTrue(v.alone);
		Assert.assertEquals(2, fr.getChildCount());
	}
}
