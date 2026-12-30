package keyboard;

import android.view.MotionEvent;
import java.util.*;
import org.junit.*;

/** Several fingers at once, and one that goes where no key waits for it. */
public class KeyFingersTest extends KeysBench {

	private static final int SECOND = 1 << MotionEvent.ACTION_POINTER_INDEX_SHIFT;

	private Layout layout() throws Exception {
		return (Layout) g("layout");
	}

	private void two(float[] a, float[] b, float dx, float dy) {
		ev(MotionEvent.ACTION_DOWN, a);
		ev(MotionEvent.ACTION_POINTER_DOWN | SECOND, a[0], a[1], b[0], b[1]);
		if (dx != 0 || dy != 0) for (int i = 1; i <= 4; i++) ev(
			MotionEvent.ACTION_MOVE,
			a[0] + (dx * i) / 4,
			a[1] + (dy * i) / 4,
			b[0] + (dx * i) / 4,
			b[1] + (dy * i) / 4
		);
		ev(MotionEvent.ACTION_POINTER_UP | SECOND, a[0] + dx, a[1] + dy, b[0] + dx, b[1] + dy);
		ev(MotionEvent.ACTION_UP, a[0] + dx, a[1] + dy);
	}

	/** Two fingers that go the same way do one action; two that part, or that hold the wrong keys, write their letters. */
	@Test
	public void twoFingersThatSlide() throws Exception {
		prefs()
			.edit()
			.putString(Gestes.key(2, Gestes.LEFT), "undo")
			.putString(Gestes.key(2, Gestes.TAP), "redo")
			.putString(Gestes.key(2, Gestes.RIGHT), Gestes.NONE)
			.commit();
		float[] a = middle(key(Board.CHAR, "KeyF")),
			b = middle(key(Board.CHAR, "KeyJ"));
		String letters = "[touched " + layout().at("KeyF", 0) + ", touched " + layout().at("KeyJ", 0) + "]";
		two(a, b, -120 * dp(), 0);
		Assert.assertEquals("[act undo]", asked.all.toString());
		asked.all.clear();
		two(a, b, 0, 0);
		Assert.assertEquals("[act redo]", asked.all.toString());
		asked.all.clear();
		// No action was chosen for that way: nothing happens, and no letter comes out of it.
		two(a, b, 120 * dp(), 0);
		Assert.assertEquals("[]", asked.all.toString());
		// One finger rests while the other one lands: they type.
		ev(MotionEvent.ACTION_DOWN, a);
		pass(400);
		ev(MotionEvent.ACTION_POINTER_DOWN | SECOND, a[0], a[1], b[0], b[1]);
		ev(MotionEvent.ACTION_POINTER_UP | SECOND, a[0], a[1], b[0], b[1]);
		ev(MotionEvent.ACTION_UP, a);
		Assert.assertEquals(2, asked.all.size());
		asked.all.clear();
		// They go apart.
		ev(MotionEvent.ACTION_DOWN, a);
		ev(MotionEvent.ACTION_POINTER_DOWN | SECOND, a[0], a[1], b[0], b[1]);
		ev(MotionEvent.ACTION_MOVE, a[0] - 120 * dp(), a[1], b[0] + 120 * dp(), b[1]);
		ev(MotionEvent.ACTION_POINTER_UP | SECOND, a[0], a[1], b[0], b[1]);
		pass(400);
		ev(MotionEvent.ACTION_UP, a);
		Assert.assertEquals(letters, asked.all.toString());
	}

	/** Backspace, Enter or the bar beside a letter are no gesture. */
	@Test
	public void aFingerOnAnotherKey() throws Exception {
		prefs().edit().putString(Gestes.key(2, Gestes.TAP), "redo").commit();
		float[] a = middle(key(Board.CHAR, "KeyF"));
		String f = "touched " + layout().at("KeyF", 0);
		two(a, middle(key(Board.BACK, null)), 0, 0);
		Assert.assertEquals("[" + f + ", back]", asked.all.toString());
		asked.all.clear();
		two(a, middle(key(Board.ENTER, null)), 0, 0);
		Assert.assertEquals("[" + f + ", enter]", asked.all.toString());
		asked.all.clear();
		two(middle(key(Board.ENTER, null)), a, 0, 0);
		Assert.assertEquals("[enter, " + f + "]", asked.all.toString());
		asked.all.clear();
		two(a, new float[] { a[0], v.getHeight() + 900 }, 0, 0);
		Assert.assertEquals("[" + f + "]", asked.all.toString());
	}

	/** The space left empty beside Backspace is nobody's. */
	@Test
	public void theGapBesideBackspace() throws Exception {
		prefs().edit().putInt(KeyboardView.BACK_GAP, 40).commit();
		lay();
		Board.Key back = key(Board.BACK, null);
		Assert.assertTrue(back.freed > 0);
		float unit = (float) g("unit"),
			x = (float) g("side") + back.x * unit,
			y = middle(back)[1];
		tap(new float[] { x - (back.freed * unit) / 2, y });
		Assert.assertEquals("[]", asked.all.toString());
		tap(middle(back));
		Assert.assertEquals("[back]", asked.all.toString());
		asked.all.clear();
		tap(new float[] { x - back.freed * unit - unit / 2, y });
		Assert.assertEquals(1, asked.all.size());
	}

	/** The capital under a slide upwards, or the letter itself where this side has nothing. */
	@Test
	public void aSlideUpwards() throws Exception {
		prefs().edit().putBoolean("swipe", true).commit();
		lay();
		float[] a = middle(key(Board.CHAR, "KeyF"));
		String[] kept = layout().rows.get("KeyF");
		String[][] rows = {
			{ "f", "F", null, null },
			{ "f", null, null, null },
			{ "'", "?", null, null },
			{ "’", "!", "x", null },
		};
		String[] up = { "F", "F", "?", "!" },
			down = { "f", "f", "'", "x" };
		for (int i = 0; i < rows.length; i++) {
			layout().rows.put("KeyF", rows[i]);
			for (int way : new int[] { -1, 1 }) {
				asked.all.clear();
				ev(MotionEvent.ACTION_DOWN, a);
				ev(MotionEvent.ACTION_MOVE, a[0], a[1] + way * 60 * dp());
				ev(MotionEvent.ACTION_UP, a[0], a[1] + way * 60 * dp());
				Assert.assertEquals("[touched " + (way < 0 ? up : down)[i] + "]", asked.all.toString());
			}
		}
		layout().rows.put("KeyF", kept);
	}

	/** On the signs, an apostrophe or a space brings the letters back; the setting keeps the signs. */
	@Test
	public void theLettersComeBack() throws Exception {
		prefs().edit().putString("rowFold", "page,space,back").commit();
		lay();
		for (boolean back : new boolean[] { true, false }) {
			prefs().edit().putBoolean(KeyboardView.LETTERS_BACK, back).commit();
			for (String with : new String[] { "'", "’", " " }) {
				v.fresh();
				lay();
				tap(Board.PAGE, null);
				lay();
				Assert.assertTrue((boolean) g("sym"));
				if (with.equals(" ")) tap(Board.SPACE, null);
				else {
					Board.Key any = null;
					for (Board.Key k : ((Board) g("board")).keys) if (any == null && k.kind == Board.TEXT) any = k;
					any.code = with;
					tap(middle(any));
				}
				Assert.assertEquals(with + " " + back, !back, (boolean) g("sym"));
			}
		}
	}
}
