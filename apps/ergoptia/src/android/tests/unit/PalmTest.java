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

	/** Fingers at these places, each as wide as its mm; the one at this index changes. */
	private void hands(int action, int index, float[][] at, float[] mm, int flags) {
		int n = at.length;
		float dot = k.getResources().getDisplayMetrics().xdpi / 25.4f;
		MotionEvent.PointerProperties[] p = new MotionEvent.PointerProperties[n];
		MotionEvent.PointerCoords[] c = new MotionEvent.PointerCoords[n];
		for (int i = 0; i < n; i++) {
			p[i] = new MotionEvent.PointerProperties();
			p[i].id = i;
			c[i] = new MotionEvent.PointerCoords();
			c[i].x = at[i][0];
			c[i].y = at[i][1];
			c[i].touchMajor = mm[i] * dot;
			c[i].touchMinor = (mm[i] * dot) / 1.5f;
		}
		long t = SystemClock.uptimeMillis();
		v.dispatchTouchEvent(MotionEvent.obtain(t, t, action | (index << 8), n, p, c, 0, 0, 1, 1, 0, 0, 0, flags));
	}

	/** Two fingers that land together wait for their gesture: one found to be a palm lets the other write at once. */
	@Test
	public void aPalmLeavesTheFingersBesideIt() throws Exception {
		v.shift = 0;
		k.f.e.clear();
		float[][] both = { at(Board.CHAR, "KeyF"), at(Board.CHAR, "KeyG") };
		float[] fingers = { 9, 9 },
			palm = { 40, 9 };
		hands(MotionEvent.ACTION_DOWN, 0, new float[][] { both[0] }, fingers, 0);
		hands(MotionEvent.ACTION_POINTER_DOWN, 1, both, fingers, 0);
		Assert.assertEquals("they wait to be a gesture", "", k.f.e.toString());
		hands(MotionEvent.ACTION_MOVE, 0, both, palm, 0);
		String g = ((Layout) g("layout")).at("KeyG", 0);
		Assert.assertEquals("the finger beside the palm", g, k.f.e.toString());
		hands(MotionEvent.ACTION_POINTER_UP, 1, both, palm, 0);
		hands(MotionEvent.ACTION_UP, 0, new float[][] { both[0] }, new float[] { 40 }, 0);
		Assert.assertEquals("written once", g, k.f.e.toString());
	}

	/** Android takes back a touch the keyboard had already refused as a palm: nothing is written, and the next finger types. */
	@Test
	public void aRefusedPalmTakenBackChangesNothing() throws Exception {
		k.f.e.clear();
		float[][] f = { at(Board.CHAR, "KeyF") };
		hands(MotionEvent.ACTION_DOWN, 0, f, new float[] { 40 }, 0);
		hands(MotionEvent.ACTION_UP, 0, f, new float[] { 40 }, 0x20);
		Assert.assertEquals(0, k.f.e.length());
		Assert.assertEquals("a finger after it", 1, typed(9, 9, 0));
	}
}
