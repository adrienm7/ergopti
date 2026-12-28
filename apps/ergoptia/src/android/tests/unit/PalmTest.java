package keyboard;

import android.os.SystemClock;
import android.view.MotionEvent;
import org.junit.*;

/** The hand that holds the phone writes nothing; a finger always does. */
public class PalmTest extends Bench {

	private static final float MM = .1f;

	@Before
	public void open() throws Exception {
		start(1080);
		Store.prefs(k).edit().putBoolean("caps", false).commit();
		org.robolectric.shadows.ShadowLooper.idleMainLooper();
	}

	private void touch(int action, float x, float y, float major, float minor, int flags) {
		MotionEvent.PointerProperties p = new MotionEvent.PointerProperties();
		MotionEvent.PointerCoords c = new MotionEvent.PointerCoords();
		float dot = k.getResources().getDisplayMetrics().xdpi / 25.4f;
		c.x = x;
		c.y = y;
		c.touchMajor = major * dot;
		c.touchMinor = minor * dot;
		long t = SystemClock.uptimeMillis();
		v.dispatchTouchEvent(
			MotionEvent.obtain(
				t,
				t,
				action,
				1,
				new MotionEvent.PointerProperties[] { p },
				new MotionEvent.PointerCoords[] { c },
				0,
				0,
				1,
				1,
				0,
				0,
				0,
				flags
			)
		);
	}

	private int typed(float down, float up, int flags) throws Exception {
		k.f.e.clear();
		float[] p = at(Board.CHAR, "KeyF");
		touch(0, p[0], p[1], down, down / 1.5f, 0);
		touch(2, p[0], p[1], up, up / 1.5f, 0);
		touch(1, p[0], p[1], up, up / 1.5f, flags);
		return k.f.e.length();
	}

	@Test
	public void palms() throws Exception {
		Assert.assertEquals("a finger", 1, typed(9, 9, 0));
		Assert.assertEquals("a flat thumb", 1, typed(20, 22, 0));
		Assert.assertEquals("a palm", 0, typed(35, 35, 0));
		Assert.assertEquals("a palm that lands by its side", 0, typed(9, 40, 0));
		Assert.assertEquals("taken back by Android", 0, typed(9, 9, 0x20));
		Assert.assertEquals("a screen that tells no size", 1, typed(0, 0, 0));
		Store.prefs(k).edit().putBoolean(Palm.ON, false).commit();
		Assert.assertEquals("off", 1, typed(35, 35, 0));
	}

	/** At the edge, only what is long and thin, as the side of the hand; the keys there keep their fingers. */
	@Test
	public void edges() {
		Assert.assertTrue(Palm.palm(180, 60, 10, 1080, MM));
		Assert.assertTrue(Palm.palm(180, 60, 1070, 1080, MM));
		Assert.assertFalse("in the middle", Palm.palm(180, 60, 500, 1080, MM));
		Assert.assertFalse("round", Palm.palm(180, 120, 10, 1080, MM));
		Assert.assertFalse("short", Palm.palm(100, 40, 10, 1080, MM));
	}

	/** A palm on Shift, kept as a layer while it is held, leaves the layer that was there. */
	@Test
	public void keepsTheLayer() throws Exception {
		Store.prefs(k).edit().putBoolean("momentary", true).commit();
		v.shift = 0;
		for (int kind : new int[] { Board.SHIFT, Board.ALT }) {
			float[] p = at(kind, null);
			touch(0, p[0], p[1], 9, 7, 0);
			Assert.assertEquals(1, kind == Board.SHIFT ? v.shift : v.alt);
			touch(2, p[0], p[1], 40, 30, 0);
			Assert.assertEquals(0, v.shift + v.alt);
			touch(1, p[0], p[1], 40, 30, 0);
			Assert.assertEquals(0, v.shift + v.alt);
		}
	}

	/** A palm on Backspace erases no more. */
	@Test
	public void repeatsNothing() throws Exception {
		write("abcdefghijklmnopqrst");
		float[] p = at(Board.BACK, null);
		touch(0, p[0], p[1], 9, 7, 0);
		touch(2, p[0], p[1], 40, 30, 0);
		int left = k.f.e.length();
		org.robolectric.shadows.ShadowLooper.idleMainLooper(2, java.util.concurrent.TimeUnit.SECONDS);
		Assert.assertEquals(left, k.f.e.length());
	}
}
