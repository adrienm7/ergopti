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
		java.lang.reflect.Field f = Clavier.class.getDeclaredField("SCAN");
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
		for (Object p : (java.util.List<?>) m.invoke(v)) all.append(((Spoken.Part) p).name).append('\n');
		Assert.assertTrue(all.toString(), all.toString().startsWith("Afficher les touches\n"));
		Assert.assertTrue(all.toString(), all.toString().contains(", Alt 1\n"));
		Assert.assertFalse(all.toString(), all.toString().contains("Espace\n"));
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
