package keyboard;

import android.os.SystemClock;
import android.view.KeyEvent;
import java.util.ArrayList;
import java.util.List;
import org.junit.Assert;
import org.junit.Test;

/** A finger that slides on Space, and from ?123 to a sign. */
public class SlidesTest extends Bench {

	/** The keys an application receives: a letter of the way, a capital with Shift. */
	private final StringBuilder went = new StringBuilder();

	private void open() throws Exception {
		start(1080);
		turn("caps", false);
		ready();
		k.f = new Fake(fr) {
			public boolean sendKeyEvent(KeyEvent key) {
				String way =
					key.getKeyCode() == KeyEvent.KEYCODE_DPAD_LEFT
						? "l"
						: key.getKeyCode() == KeyEvent.KEYCODE_DPAD_RIGHT
							? "r"
							: key.getKeyCode() == KeyEvent.KEYCODE_DPAD_UP
								? "u"
								: key.getKeyCode() == KeyEvent.KEYCODE_DPAD_DOWN
									? "d"
									: "";
				if (key.getAction() == KeyEvent.ACTION_DOWN) went.append(key.isShiftPressed() ? way.toUpperCase() : way);
				return super.sendKeyEvent(key);
			}
		};
	}

	private void turn(String setting, boolean on) {
		Store.prefs(k).edit().putBoolean(setting, on).commit();
	}

	private void wait(int ms) {
		SystemClock.setCurrentTimeMillis(SystemClock.uptimeMillis() + ms);
	}

	/** Slides on Space by these steps, in dp, one each `ms`; and what the application received. */
	private String slide(int ms, float... steps) throws Exception {
		went.setLength(0);
		float[] p = at(Board.SPACE, null);
		float dp = k.getResources().getDisplayMetrics().density;
		ev(0, p[0], p[1]);
		for (int i = 0; i < steps.length; i += 2) {
			wait(ms);
			ev(2, (p[0] += steps[i] * dp), (p[1] += steps[i + 1] * dp));
		}
		ev(1, p[0], p[1]);
		lay();
		return went.toString();
	}

	private static String times(String way, int n) {
		StringBuilder b = new StringBuilder();
		while (n-- > 0) b.append(way);
		return b.toString();
	}

	@Test
	public void spaceMovesTheCursorOnBothWays() throws Exception {
		open();
		Assert.assertEquals("rr", slide(1000, 23, 0));
		Assert.assertEquals("ll", slide(1000, -23, 0));
		Assert.assertEquals("u", slide(1000, 0, -29));
		Assert.assertEquals("dd", slide(1000, 0, 29, 0, 29));
		Assert.assertEquals("too short", "", slide(1000, 10, 10));
		eq(" ");
	}

	/** Drifting down while going right is no change of line, and the way back starts from there. */
	@Test
	public void aDriftIsForgotten() throws Exception {
		open();
		Assert.assertEquals("rrrr", slide(1000, 23, 15, 23, 15));
		Assert.assertEquals("rrd", slide(1000, 23, 0, 5, 29));
	}

	@Test
	public void aFastFingerGoesFurther() throws Exception {
		open();
		int slow = slide(1000, 23, 0, 22, 0, 22, 0).length(),
			fast = slide(16, 23, 0, 22, 0, 22, 0).length();
		Assert.assertEquals(6, slow);
		Assert.assertTrue("" + fast, fast > 2 * slow);
		Assert.assertEquals(1, KeyboardView.hurried(11, 0));
		Assert.assertEquals(1, KeyboardView.hurried(11, 1000));
		Assert.assertEquals(3, KeyboardView.hurried(100, 100));
		Assert.assertEquals("never lost in the text", 5, KeyboardView.hurried(1000, 1));
	}

	@Test
	public void shiftSelects() throws Exception {
		open();
		tap(Board.SHIFT, null);
		Assert.assertEquals("RR", slide(1000, 23, 0));
		Assert.assertEquals("Shift is for one slide", "ll", slide(1000, -23, 0));
		tap(Board.SHIFT, null);
		Assert.assertEquals("LLUD", slide(1000, -23, 0, 0, -29, 0, 29));
		// The capital that begins a sentence is not asked for.
		v.shift = 1;
		v.byHand = false;
		Assert.assertEquals("rr", slide(1000, 23, 0));
	}

	@Test
	public void theOldSlideStaysWithoutIt() throws Exception {
		open();
		turn(KeyboardView.GLIDE_FAR, false);
		tap(Board.SHIFT, null);
		Assert.assertEquals("rr", slide(1, 23, 0));
		Assert.assertEquals("", slide(1000, 0, -40).trim());
		turn("glide", false);
		Assert.assertEquals("", slide(1000, 23, 0));
	}

	/** A board with the key of the signs: the others have AltGr there. */
	private void openWithSigns() throws Exception {
		open();
		Store.choose(k, "qwerty");
		org.robolectric.shadows.ShadowLooper.idleMainLooper();
		lay();
	}

	private float[] toSigns() throws Exception {
		return at(Board.PAGE, null);
	}

	private boolean signs() throws Exception {
		return (boolean) g("sym");
	}

	/** From ?123 to the first sign: the place where it falls, and the sign. */
	private String slideToSign() throws Exception {
		float[] p = toSigns();
		ev(0, p[0], p[1]);
		ev(2, p[0], p[1] - 3 * (float) g("rowH"));
		Assert.assertTrue(signs());
		lay();
		String sign = null;
		float[] to = null;
		for (Board.Key q : ((Board) g("board")).keys) {
			if (q.kind != Board.CHAR && q.kind != Board.TEXT) continue;
			sign = q.kind == Board.TEXT ? q.code : ((Layout) g("layout")).at(q.code, 0);
			to = at(q.kind, q.code);
			break;
		}
		ev(2, to[0], to[1]);
		ev(1, to[0], to[1]);
		lay();
		return sign;
	}

	@Test
	public void aSlideFromTheSignsWritesOneAndComesBack() throws Exception {
		openWithSigns();
		String sign = slideToSign();
		eq(sign);
		Assert.assertFalse("the letters are back", signs());
		// Without the setting, ?123 waits for the finger to lift.
		turn(KeyboardView.SIGN_SLIDE, false);
		float[] p = toSigns();
		ev(0, p[0], p[1]);
		ev(2, p[0], p[1] - 3 * (float) g("rowH"));
		Assert.assertFalse(signs());
		ev(3, p[0], p[1]);
	}

	@Test
	public void aTapOnTheSignsStillOpensThem() throws Exception {
		openWithSigns();
		tap(Board.PAGE, null);
		Assert.assertTrue(signs());
		tap(Board.PAGE, null);
		Assert.assertFalse(signs());
		eq("");
	}

	/** Lifted on a command, or taken away by Android: nothing is written, and the letters come back. */
	@Test
	public void aSlideThatEndsNowhereWritesNothing() throws Exception {
		openWithSigns();
		k.f.e.append("ab");
		for (int end : new int[] { 1, 3 }) {
			float[] p = toSigns();
			ev(0, p[0], p[1]);
			ev(2, p[0], p[1] - 3 * (float) g("rowH"));
			lay();
			float[] to = at(Board.BACK, null);
			ev(2, to[0], to[1]);
			ev(end, to[0], to[1]);
			lay();
			Assert.assertFalse(signs());
			eq("ab");
		}
	}

	/** Back on its key, the finger only opened the page. */
	@Test
	public void aSlideBackToItsKeyKeepsTheSigns() throws Exception {
		openWithSigns();
		float[] p = toSigns();
		ev(0, p[0], p[1]);
		ev(2, p[0], p[1] - 3 * (float) g("rowH"));
		lay();
		p = toSigns();
		ev(2, p[0], p[1]);
		ev(1, p[0], p[1]);
		lay();
		Assert.assertTrue(signs());
		eq("");
	}
}
