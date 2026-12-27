package keyboard;

import android.text.InputType;
import android.text.Selection;
import android.view.MotionEvent;
import org.junit.Assert;
import org.junit.Test;
import org.robolectric.RuntimeEnvironment;

/** Shift under fast fingers, and the page of signs that leaves by itself. */
public class LayerTimesTest extends Bench {

	private static final int SENTENCES = InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_CAP_SENTENCES;

	private void open() throws Exception {
		start(1170);
		ready();
	}

	private void moved(int at) {
		Selection.setSelection(k.f.e, at);
		k.onUpdateSelection(0, 0, at, at, -1, -1);
	}

	private int shiftAfter(String text) {
		k.f.e.clear();
		k.f.e.append(text);
		moved(text.length());
		return v.shift;
	}

	// ----- Shift -----

	@Test
	public void twoTapsLockShiftOverAnAutomaticCapital() throws Exception {
		open();
		Assert.assertEquals(1, shiftAfter(""));
		tap(Board.SHIFT, null);
		Assert.assertEquals(0, v.shift);
		tap(Board.SHIFT, null);
		Assert.assertEquals(2, v.shift);
		tap(Board.SHIFT, null);
		Assert.assertEquals(0, v.shift);
	}

	private void finger(int action, int id, float[]... at) {
		int n = at.length;
		MotionEvent.PointerProperties[] p = new MotionEvent.PointerProperties[n];
		MotionEvent.PointerCoords[] c = new MotionEvent.PointerCoords[n];
		for (int i = 0; i < n; i++) {
			p[i] = new MotionEvent.PointerProperties();
			p[i].id = i;
			c[i] = new MotionEvent.PointerCoords();
			c[i].x = at[i][0];
			c[i].y = at[i][1];
		}
		long t = android.os.SystemClock.uptimeMillis();
		v.dispatchTouchEvent(MotionEvent.obtain(t, t, action | (id << 8), n, p, c, 0, 0, 1, 1, 0, 0, 0, 0));
	}

	/** The letter lands before Shift is released, as in fast typing. */
	@Test
	public void shiftCountsUnderALetterThatOverlapsIt() throws Exception {
		open();
		Assert.assertEquals(0, shiftAfter("un "));
		float[] shift = at(Board.SHIFT, null),
			letter = at(Board.CHAR, "KeyF");
		String small = ((Layout) g("layout")).at("KeyF", 0);
		finger(MotionEvent.ACTION_DOWN, 0, shift);
		finger(MotionEvent.ACTION_POINTER_DOWN, 1, shift, letter);
		finger(MotionEvent.ACTION_POINTER_UP, 1, shift, letter);
		finger(MotionEvent.ACTION_UP, 0, shift);
		eq("un " + Hotstrings.upper(small));
		Assert.assertEquals(0, v.shift);
	}

	// ----- The page of signs -----

	private boolean signs() throws Exception {
		return (boolean) g("sym");
	}

	@Test
	public void theLettersComeBack() throws Exception {
		Store.prefs(RuntimeEnvironment.getApplication())
			.edit()
			.putBoolean("digits", false)
			.putBoolean("digitsOpen", false)
			.commit();
		open();
		tap(Board.PAGE, null);
		Assert.assertTrue(signs());
		tap(Board.SPACE, null);
		Assert.assertFalse("after a space", signs());
		tap(Board.PAGE, null);
		field(SENTENCES);
		Assert.assertFalse("in the next field", signs());
		Store.prefs(k).edit().putBoolean(KeyboardView.LETTERS_BACK, false).commit();
		tap(Board.PAGE, null);
		tap(Board.SPACE, null);
		Assert.assertTrue("as the user chose", signs());
	}
}
