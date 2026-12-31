package keyboard;

import android.graphics.*;
import android.view.*;
import java.util.*;
import org.junit.*;

/** Keys a layout leaves empty or fills with something unusual, in every state of the keyboard. */
public class KeyOddTest extends KeysBench {

	/** A layout with a key of each sort: without a letter, empty, with a sign, with an apostrophe, with a long text. */
	private void odd() throws Exception {
		Layout l = Store.layout(c, Shared.Defaults.LAYOUT);
		l.rows.put("KeyQ", new String[] { null, "Q", null, null });
		l.rows.put("KeyW", new String[] { "", "", "", "" });
		l.rows.put("KeyE", new String[] { "’", "", "e", "E" });
		l.rows.put("KeyR", new String[] { "'", "; ", null, "\u0001x" });
		l.rows.put("KeyT", new String[] { "mots", "MOTS", "\u0001^", null });
		l.rows.put("KeyY", new String[] { ",", "\u202f;", "Y", "" });
		l.rows.put("KeyU", new String[] { "1", "2", "3", "4" });
		l.rows.put("KeyI", new String[] { "\u0001^", "\u0001^", "\u0001^", "\u0001^" });
		l.rows.put("Space", new String[] { " ", " ", "_", null });
		v = new KeyboardView(c, asked);
		v.setLayout(l);
		lay();
	}

	private List<Spoken.Part> parts() throws Exception {
		java.lang.reflect.Method m = KeyboardView.class.getDeclaredMethod("parts");
		m.setAccessible(true);
		@SuppressWarnings("unchecked")
		List<Spoken.Part> all = (List<Spoken.Part>) m.invoke(v);
		return all;
	}

	/** A key without a letter writes nothing, whatever is held; the others write what they show. */
	@Test
	public void keysWithoutALetter() throws Exception {
		for (int shift : new int[] { 0, 1, 2 })
			for (int alt : new int[] { 0, 1 }) {
				odd();
				Layout l = (Layout) g("layout");
				for (String code : new String[] { "KeyQ", "KeyE", "KeyR", "KeyT", "KeyY", "KeyU" }) {
					v.shift = shift;
					v.alt = alt;
					v.dead = null;
					draw();
					asked.all.clear();
					tap(Board.CHAR, code);
					String is = l.at(code, (shift > 0 ? 1 : 0) + (alt > 0 ? 2 : 0));
					String state = code + " " + shift + alt;
					if (is == null) for (String x : asked.all) Assert.assertFalse(state + " " + x, x.startsWith("touched"));
					else Assert.assertEquals(state, "[touched " + is + "]", asked.all.toString());
				}
				Assert.assertNotNull(v.neighbours());
			}
	}

	/** Space writes a space, or what the layout has there with AltGr, and a space again where it has nothing. */
	@Test
	public void spaceOnEveryLevel() throws Exception {
		String[] written = { " ", " ", "_", " " };
		for (int lv = 0; lv < written.length; lv++) {
			odd();
			v.shift = lv % 2;
			v.alt = lv / 2;
			asked.all.clear();
			tap(Board.SPACE, null);
			Assert.assertEquals("level " + lv, "value " + written[lv], asked.all.get(0));
		}
	}

	/** A screen reader is told that a key is empty, and what each one writes in each state. */
	@Test
	public void emptyKeysReadAloud() throws Exception {
		odd();
		String[] first = null;
		for (int state = 0; state < 4; state++) {
			v.shift = state % 2;
			v.alt = state / 2;
			StringBuilder all = new StringBuilder();
			for (Spoken.Part p : parts()) all.append(p.name).append('|');
			Assert.assertTrue("state " + state + " " + all, all.toString().contains("Touche vide"));
			if (first == null) first = new String[] { all.toString() };
			else Assert.assertNotEquals("state " + state, first[0], all.toString());
		}
		v.dead = "\u0001^";
		draw();
		Assert.assertTrue(parts().size() > 20);
	}

	/** After an accent, each key shows what it would give, the bubble over the finger too. */
	@Test
	public void theBubbleAfterAnAccent() throws Exception {
		odd();
		prefs().edit().putBoolean("bubble", true).commit();
		lay();
		v.dead = "\u0001^";
		for (String code : new String[] { "KeyF", "KeyU", "KeyQ", "KeyW" }) {
			Bitmap rest = draw();
			float[] a = middle(key(Board.CHAR, code));
			ev(MotionEvent.ACTION_DOWN, a);
			Assert.assertFalse(code, rest.sameAs(draw()));
			ev(MotionEvent.ACTION_CANCEL, a);
			pass(2000);
			v.dead = "\u0001^";
		}
	}

	// ----- Before anything is there -----

	/** Asked before the keys have a layout or a place, everything answers that there is nothing. */
	@Test
	public void nothingIsThereYet() throws Exception {
		v = new KeyboardView(c, asked);
		Assert.assertEquals(0, v.rows(), 0);
		Assert.assertEquals("[]", v.neighbours().toString());
		Assert.assertEquals("[]", v.areas().toString());
		ev(MotionEvent.ACTION_DOWN, 10f, 10f);
		ev(MotionEvent.ACTION_UP, 10f, 10f);
		v.stop();
		Assert.assertEquals("[]", asked.all.toString());
	}

	// ----- Shift -----

	/** What one tap on Shift makes of each state: the capital the keyboard raised leaves, and a second tap soon locks. */
	@Test
	public void theStatesOfShift() throws Exception {
		for (boolean held : new boolean[] { false, true }) {
			prefs().edit().putBoolean("momentary", held).commit();
			lay();
			statesOfShift(held);
		}
	}

	private void statesOfShift(boolean held) throws Exception {
		float[] s = middle(key(Board.SHIFT, null));
		Object[][] all = {
			// shift before, raised by the keyboard, taps, wait between them, shift after
			{ 0, false, 1, 0, 1 },
			{ 0, false, 2, 0, 2 },
			{ 0, false, 2, 500, 0 },
			{ 1, true, 1, 0, 0 },
			{ 1, true, 2, 0, 2 },
			{ 1, true, 2, 500, 1 },
			{ 2, false, 1, 0, 0 },
			{ 0, false, 3, 0, 0 },
		};
		for (Object[] one : all) {
			pass(1000);
			v.shift = (int) one[0];
			java.lang.reflect.Field by = KeyboardView.class.getDeclaredField("byHand");
			by.setAccessible(true);
			by.set(v, !((boolean) one[1]));
			for (int i = 0; i < (int) one[2]; i++) {
				if (i > 0) pass((int) one[3]);
				tap(s);
			}
			Assert.assertEquals(held + Arrays.toString(one), one[4], v.shift);
			v.shift = 0;
			pass(1000);
			tap(s);
			tap(s);
			tap(s);
			v.shift = 0;
		}
	}

	// ----- Several fingers -----

	/** A drawing never begins under a second finger, after an accent, or from a key that writes no letter. */
	@Test
	public void whereNoWordIsDrawn() throws Exception {
		v.drawable = true;
		float[] a = middle(key(Board.CHAR, "KeyF")),
			b = middle(key(Board.CHAR, "KeyL"));
		v.dead = "\u0001^";
		ev(MotionEvent.ACTION_DOWN, a);
		for (int i = 1; i <= 20; i++) ev(MotionEvent.ACTION_MOVE, a[0] + ((b[0] - a[0]) * i) / 20, a[1]);
		ev(MotionEvent.ACTION_UP, b[0], a[1]);
		Assert.assertFalse("a letter, not a word: " + asked.all, asked.all.isEmpty());
		v.dead = null;
		asked.all.clear();
		ev(MotionEvent.ACTION_DOWN, a);
		int second = MotionEvent.ACTION_POINTER_DOWN | (1 << MotionEvent.ACTION_POINTER_INDEX_SHIFT),
			lift = MotionEvent.ACTION_POINTER_UP | (1 << MotionEvent.ACTION_POINTER_INDEX_SHIFT);
		ev(second, a[0], a[1], b[0], b[1]);
		ev(MotionEvent.ACTION_MOVE, a[0], a[1], b[0] + 5, b[1]);
		ev(lift, a[0], a[1], b[0] + 5, b[1]);
		ev(MotionEvent.ACTION_UP, a);
		Assert.assertEquals("two letters: " + asked.all, 2, asked.all.size());
		v.drawable = false;
	}

	/** On a board of big keys too, the fingers that move between two frames are followed. */
	@Test
	public void fastFingersOnBigKeys() throws Exception {
		for (String id : BigBench.BOARDS) {
			open(id);
			asked.all.clear();
			Board.Key q = null;
			for (Board.Key one : ((Board) g("board")).keys)
				if (one.kind == Board.CHAR) {
					q = one;
					break;
				}
			float[] a = middle(q);
			long t = android.os.SystemClock.uptimeMillis();
			MotionEvent e = MotionEvent.obtain(t, t, MotionEvent.ACTION_DOWN, a[0], a[1], 0);
			v.dispatchTouchEvent(e);
			Bitmap still = draw();
			e = MotionEvent.obtain(t, t + 5, MotionEvent.ACTION_MOVE, a[0] + 10, a[1], 0);
			for (int i = 2; i < 12; i++) e.addBatch(t + 5 * i, a[0] + 10 * i, a[1] + 4 * i, 1, 1, 0);
			v.dispatchTouchEvent(e);
			draw();
			ev(MotionEvent.ACTION_UP, a[0] + 110, a[1] + 44);
			pass(1500);
			draw();
			Assert.assertNotNull(still);
			Assert.assertTrue(id + ": no finger stays", ((Map<?, ?>) g("fingers")).isEmpty());
			v.shift = 1;
			draw();
			v.alt = 1;
			draw();
		}
	}
}
