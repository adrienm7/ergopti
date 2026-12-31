package keyboard;

import static org.junit.Assert.*;

import android.view.MotionEvent;
import org.junit.*;

/** A finger that slides from ?123, at its limits: the page already open, a second finger, a key that ends the slide. */
public class SignSlideEdgesTest extends KeysBench {

	private float[] page;

	@Before
	public void signs() throws Exception {
		prefs().edit().putBoolean("caps", false).putString("rowFold", "page,shift,space,enter,back").commit();
		lay();
		page = middle(key(Board.PAGE, null));
	}

	private boolean sym() throws Exception {
		return (boolean) g("sym");
	}

	private float rows(int n) throws Exception {
		return n * (float) g("rowH");
	}

	/** Inside its key the finger only taps; out of it the signs show, and nothing is written until it lifts. */
	@Test
	public void itBeginsOutOfItsKey() throws Exception {
		ev(0, page);
		ev(2, page[0] + 2, page[1] + 2);
		assertFalse(sym());
		ev(2, page[0], page[1] - rows(2));
		assertTrue(sym());
		draw();
		ev(2, page[0] + 1, page[1] - rows(2));
		assertTrue("" + asked.all, asked.all.isEmpty());
		String sign = null;
		for (Board.Key q : ((Board) g("board")).keys) {
			float[] m = middle(q);
			if (Math.abs(m[1] - page[1] + rows(2)) < 1 && Math.abs(m[0] - page[0]) < (q.w * (float) g("unit")) / 2) sign =
				q.code;
		}
		// Above the keys, the last one stays under the finger.
		ev(2, page[0], -500);
		ev(1, page[0], -500);
		assertTrue(sign + " " + asked.all, asked.all.contains("touched " + sign));
		assertFalse(sym());
	}

	/** A finger that slid from ?123 and stays there opens nothing: it is after a sign. */
	@Test
	public void aLongSlideOpensNoMode() throws Exception {
		ev(0, page);
		ev(2, page[0], page[1] - rows(2));
		org.robolectric.shadows.ShadowLooper.idleMainLooper(2, java.util.concurrent.TimeUnit.SECONDS);
		assertTrue("" + asked.all, asked.all.isEmpty());
		assertTrue(sym());
	}

	/** The handles size the letters, also over the digits of a field of numbers. */
	@Test
	public void theHandlesSizeTheLetters() {
		v.pad(Pad.of(android.text.InputType.TYPE_CLASS_NUMBER));
		assertTrue(v.padded());
		v.tries(Sizing.of(v.seen(), v.mode()));
		assertFalse(v.padded());
		v.tries(null);
		assertTrue(v.padded());
	}

	/** The digits of a field of numbers have no signs to slide to. */
	@Test
	public void theDigitsHaveNoSlide() throws Exception {
		v.pad(Pad.of(android.text.InputType.TYPE_CLASS_NUMBER));
		lay();
		page = middle(key(Board.PAGE, null));
		ev(0, page);
		ev(2, page[0], page[1] - rows(2));
		assertFalse(sym());
		ev(1, page[0], page[1] - rows(2));
	}

	/** Another field came during the slide, with its letters: the finger writes the one it lifts from. */
	@Test
	public void anotherFieldComesDuringASlide() throws Exception {
		ev(0, page);
		ev(2, page[0], page[1] - rows(2));
		v.fresh();
		draw();
		float[] t = middle(key(Board.CHAR, code("t")));
		ev(2, t);
		ev(1, t);
		assertTrue("" + asked.all, asked.all.contains("touched t"));
		assertFalse(sym());
	}

	/** The one finger down moves there, as wide as a palm. */
	private void palm(float x, float y) {
		touches(MotionEvent.ACTION_MOVE, (40 * c.getResources().getDisplayMetrics().xdpi) / 25.4f, new float[] { x, y });
	}

	/** The fingers down, each where it is and this wide. */
	private void touches(int action, float wide, float[]... fingers) {
		int n = fingers.length;
		MotionEvent.PointerProperties[] who = new MotionEvent.PointerProperties[n];
		MotionEvent.PointerCoords[] where = new MotionEvent.PointerCoords[n];
		for (int i = 0; i < n; i++) {
			who[i] = new MotionEvent.PointerProperties();
			who[i].id = i;
			where[i] = new MotionEvent.PointerCoords();
			where[i].x = fingers[i][0];
			where[i].y = fingers[i][1];
			where[i].touchMajor = where[i].touchMinor = wide;
		}
		long t = android.os.SystemClock.uptimeMillis();
		MotionEvent e = MotionEvent.obtain(t, t, action, n, who, where, 0, 0, 1, 1, 0, 0, 0, 0);
		v.dispatchTouchEvent(e);
		e.recycle();
	}

	/** A finger that turns out to be a palm writes nothing, and the letters come back when it had opened the signs. */
	@Test
	public void aPalmThatSlid() throws Exception {
		for (int turn = 0; turn < 3; turn++) {
			page = middle(key(Board.PAGE, null));
			float y = page[1] - (turn > 0 ? rows(2) : 0);
			ev(0, page);
			ev(2, page[0], y);
			assertEquals(turn > 0, sym());
			draw();
			if (turn == 2) {
				// Another field had brought them back already.
				v.fresh();
				draw();
				assertFalse(sym());
			}
			int before = asked.all.size();
			palm(page[0], y);
			assertFalse("" + turn, sym());
			assertTrue("" + turn, ((java.util.Map<?, ?>) g("fingers")).isEmpty());
			ev(1, page[0], y);
			assertFalse("" + turn, sym());
			assertEquals(before, asked.all.size());
			draw();
		}
	}

	/** With the signs open, the same slide is the tap that brings the letters back. */
	@Test
	public void fromTheSignsItIsATap() throws Exception {
		tap(page);
		assertTrue(sym());
		draw();
		page = middle(key(Board.PAGE, null));
		ev(0, page);
		ev(2, page[0], page[1] - rows(2));
		assertTrue(sym());
		ev(1, page[0], page[1] - rows(2));
		assertFalse(sym());
	}

	/** While another finger is down, ?123 waits for its own to lift. */
	@Test
	public void aSecondFingerKeepsTheLetters() throws Exception {
		float[] a = middle(key(Board.BACK, null));
		ev(0, a);
		ev(5 | (1 << 8), a[0], a[1], page[0], page[1]);
		ev(2, a[0], a[1], page[0], page[1] - rows(2));
		assertFalse(sym());
		ev(3, a[0], a[1], page[0], page[1]);
		assertFalse(sym());
	}

	/** The keyboard that leaves during a slide comes back with its letters, whatever key was under the finger. */
	@Test
	public void theKeyboardLeavesDuringASlide() throws Exception {
		ev(0, page);
		ev(2, page[0], page[1] - rows(2));
		assertTrue(sym());
		v.stop();
		assertFalse(sym());
		// The signs opened by a tap stay when another finger is down.
		tap(page);
		assertTrue(sym());
		draw();
		float[] back = middle(key(Board.BACK, null));
		ev(0, back);
		v.stop();
		assertTrue(sym());
		assertFalse(asked.all.toString(), asked.all.toString().contains("touched"));
	}

	/** Words offered leave the speed in sight; what changes a selection takes its place. */
	@Test
	public void theSpeedStaysWhileWordsAreOffered() throws Exception {
		v.speed(42);
		tips("un", "deux");
		android.graphics.RectF box = (android.graphics.RectF) g("speedBox");
		assertFalse(box.isEmpty());
		Tip change = tip("trois");
		change.change = true;
		v.tips = java.util.Collections.singletonList(change);
		draw();
		assertTrue("what changes a selection takes the whole bar", box.isEmpty());
	}
}
