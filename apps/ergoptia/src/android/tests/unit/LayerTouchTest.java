package keyboard;

import android.os.SystemClock;
import android.text.Selection;
import android.view.MotionEvent;
import java.util.concurrent.TimeUnit;
import org.junit.Assert;
import org.junit.Test;
import org.robolectric.shadows.ShadowLooper;

/** The layer under the thumb: the space bar held by one finger, and what the others do meanwhile. */
public class LayerTouchTest extends Bench {

	private float[] thumb, other;

	private void open(String text, int at) throws Exception {
		start(1170);
		Store.prefs(k)
			.edit()
			.putBoolean("caps", false)
			.putBoolean("words_fr", false)
			.putBoolean("words_en", false)
			.commit();
		ready();
		k.f.e.append(text);
		Selection.setSelection(k.f.e, at);
		v.shift = 0;
		lay();
		thumb = at(Board.SPACE, null);
	}

	private void wait(int ms) {
		ShadowLooper.idleMainLooper(ms, TimeUnit.MILLISECONDS);
	}

	/** The two fingers, whose number tells which one moves. */
	private void both(int action, int finger) {
		float[][] places = { thumb, other };
		MotionEvent.PointerProperties[] who = new MotionEvent.PointerProperties[2];
		MotionEvent.PointerCoords[] where = new MotionEvent.PointerCoords[2];
		for (int i = 0; i < 2; i++) {
			who[i] = new MotionEvent.PointerProperties();
			who[i].id = i;
			where[i] = new MotionEvent.PointerCoords();
			where[i].x = places[i][0];
			where[i].y = places[i][1];
		}
		long t = SystemClock.uptimeMillis();
		int what = action | (finger << MotionEvent.ACTION_POINTER_INDEX_SHIFT);
		v.onTouchEvent(MotionEvent.obtain(t, t, what, 2, who, where, 0, 0, 1, 1, 0, 0, 0, 0));
	}

	private void hold() {
		ev(MotionEvent.ACTION_DOWN, thumb[0], thumb[1]);
		wait(500);
	}

	private void letGo() {
		ev(MotionEvent.ACTION_UP, thumb[0], thumb[1]);
	}

	private void lands(int kind, String code) throws Exception {
		other = at(kind, code);
		both(MotionEvent.ACTION_POINTER_DOWN, 1);
	}

	/** The thumb lifts first, then the other finger, which keeps its number. */
	private void rolls() {
		both(MotionEvent.ACTION_POINTER_UP, 0);
		MotionEvent.PointerProperties[] who = { new MotionEvent.PointerProperties() };
		MotionEvent.PointerCoords[] where = { new MotionEvent.PointerCoords() };
		who[0].id = 1;
		where[0].x = other[0];
		where[0].y = other[1];
		long t = SystemClock.uptimeMillis();
		v.onTouchEvent(MotionEvent.obtain(t, t, MotionEvent.ACTION_UP, 1, who, where, 0, 0, 1, 1, 0, 0, 0, 0));
	}

	private void lifts() {
		both(MotionEvent.ACTION_POINTER_UP, 1);
	}

	private LayerTouch layer() throws Exception {
		return (LayerTouch) g("layer");
	}

	private String letter(String code) throws Exception {
		return ((Layout) g("layout")).at(code, 0);
	}

	@Test
	public void aTapWritesASpace() throws Exception {
		open("", 0);
		tap(Board.SPACE, null);
		eq(" ");
		// Two of them, one after the other, keep nothing open.
		tap(Board.SPACE, null);
		Assert.assertEquals(LayerTouch.NONE, layer().open());
	}

	/** The next letter lands before the space bar lifts: both are written, in the order they were struck. */
	@Test
	public void fastTypingNeverOpensTheLayer() throws Exception {
		open("", 0);
		ev(MotionEvent.ACTION_DOWN, thumb[0], thumb[1]);
		wait(120);
		lands(Board.CHAR, "KeyJ");
		eq(" ");
		rolls();
		eq(" " + letter("KeyJ"));
	}

	/** A slow space that rolls over the next letter: the layer had opened, and nothing is lost. */
	@Test
	public void aSlowRollIsTypingToo() throws Exception {
		open("", 0);
		hold();
		Assert.assertEquals(LayerTouch.NAVIGATION, layer().open());
		lands(Board.CHAR, "KeyJ");
		wait(40);
		rolls();
		Assert.assertEquals(LayerTouch.NONE, layer().open());
		eq(" " + letter("KeyJ"));
	}

	@Test
	public void theHeldSpaceBarNavigates() throws Exception {
		open("un\ndeux\ntrois", 5);
		hold();
		shot(fr, "layer_navigation");
		lands(Board.CHAR, "KeyZ");
		wait(20);
		lifts();
		// The layer of Ergopti moves the line there, and the letters come back with the finger.
		HeldLayer.Deed d = Navigation.of(k, k.layout().id).of("KeyZ", false);
		letGo();
		Assert.assertEquals(LayerTouch.NONE, layer().open());
		Assert.assertTrue(d.action, d.action.equals("moveup") || d.action.equals("copyup"));
		eq(d.action.equals("moveup") ? "deux\nun\ntrois" : "un\ndeux\ndeux\ntrois");
	}

	/** A move goes on while its finger stays, quicker and quicker; the letters stay as they were. */
	@Test
	public void aMoveRepeats() throws Exception {
		open("abcdefghijklmnopqrstuvwxyz", 26);
		String left = null;
		for (String code : Navigation.of(k, k.layout().id).codes()) {
			HeldLayer.Deed d = Navigation.of(k, k.layout().id).of(code, false);
			if ("back".equals(d.action)) left = code;
		}
		hold();
		if (left == null) {
			// Backspace keeps its usual work under the layer.
			lands(Board.BACK, null);
		} else lands(Board.CHAR, left);
		wait(100);
		int once = k.f.e.length();
		Assert.assertEquals(25, once);
		wait(1500);
		lifts();
		letGo();
		Assert.assertTrue(k.f.e.toString(), k.f.e.length() < once - 10);
		Assert.assertTrue("abcdefghijklmnopqrstuvwxyz".startsWith(k.f.e.toString()));
	}

	/** Pressed twice, the second time held: the layer stays without the finger, until the key is pressed again. */
	@Test
	public void twoPressesKeepIt() throws Exception {
		open("un\ndeux", 5);
		tap(Board.SPACE, null);
		String before = k.f.e.toString();
		wait(100);
		hold();
		letGo();
		Assert.assertEquals(LayerTouch.NAVIGATION, layer().open());
		Assert.assertTrue(layer().isLocked());
		Assert.assertEquals("the second press writes nothing", before, k.f.e.toString());
		lay();
		shot(fr, "layer_locked");
		tap(Board.CHAR, "KeyV");
		eq(before + "\n");
		Assert.assertEquals(LayerTouch.NAVIGATION, layer().open());
		tap(Board.SPACE, null);
		Assert.assertEquals(LayerTouch.NONE, layer().open());
		eq(before + "\n");
		tap(Board.CHAR, "KeyJ");
		eq(before + "\n" + letter("KeyJ"));
	}

	/** As in a mirror, the key at the other end of the row does it. */
	@Test
	public void theMirrorIsForTheLeftHand() throws Exception {
		open("", 0);
		hold();
		Board board = (Board) g("board");
		Board.Key first = keyOf(board, "KeyL"),
			last = null;
		for (Board.Key q : board.keys)
			if (q.kind == Board.CHAR && q.y == first.y && Math.abs(q.x + q.w - (board.width - first.x)) < q.w / 2) last = q;
		HeldLayer.Deed right = layer().deed(last);
		Assert.assertNotEquals("another place", last, first);
		letGo();
		Store.prefs(k).edit().putBoolean(LayerTouch.MIRROR, true).commit();
		wait(1000);
		hold();
		Assert.assertEquals(right.action, layer().deed(first).action);
		letGo();
	}

	private static Board.Key keyOf(Board b, String code) {
		for (Board.Key q : b.keys) if (code.equals(q.code)) return q;
		throw new AssertionError(code);
	}

	/** A slide moves the cursor as it always did, and shows no layer however long it lasts. */
	@Test
	public void aSlideShowsNoLayer() throws Exception {
		open("abcdef", 3);
		ev(MotionEvent.ACTION_DOWN, thumb[0], thumb[1]);
		wait(50);
		ev(MotionEvent.ACTION_MOVE, thumb[0] + 200, thumb[1]);
		wait(900);
		Assert.assertEquals(LayerTouch.NONE, layer().open());
		ev(MotionEvent.ACTION_UP, thumb[0] + 200, thumb[1]);
		eq("abcdef");
	}

	/** The signs under the thumb: written while the space bar is held, then the letters are back. */
	@Test
	public void theSignsUnderTheThumb() throws Exception {
		open("", 0);
		Store.prefs(k)
			.edit()
			.putString(LayerTouch.KEY + "Space", LayerTouch.SIGNS)
			.commit();
		hold();
		Assert.assertEquals(true, g("sym"));
		lay();
		Board.Key sign = null;
		for (Board.Key q : ((Board) g("board")).keys) if (sign == null && q.kind == Board.TEXT) sign = q;
		lands(Board.TEXT, sign.code);
		wait(20);
		lifts();
		letGo();
		Assert.assertEquals(false, g("sym"));
		eq(sign.code);
	}

	@Test
	public void withoutTheSettingALongSpaceIsASpace() throws Exception {
		open("", 0);
		Store.prefs(k)
			.edit()
			.putString(LayerTouch.KEY + "Space", LayerTouch.NONE)
			.commit();
		hold();
		Assert.assertEquals(LayerTouch.NONE, layer().open());
		letGo();
		eq(" ");
	}
}
