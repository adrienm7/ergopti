package keyboard;

import static org.junit.Assert.*;

import android.view.*;
import java.util.concurrent.TimeUnit;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.*;

/** Writing with one button: the light, the choice, and what stops it. */
@Config(sdk = 34, qualifiers = "w390dp-h860dp-xhdpi")
public class ScanTest extends BigBench {

	private static final String ID = "board-scan";

	private void open() throws Exception {
		board(ID, NARROW);
		Store.prefs(k).edit().putInt("tips", 0).commit();
		settle();
		after("");
	}

	private static void steps(int n) {
		for (int i = 0; i < n; i++) ShadowLooper.idleMainLooper(Shared.Defaults.SCAN_STEP, TimeUnit.MILLISECONDS);
	}

	private void button() throws Exception {
		float[] p = middle(find("k"));
		ev(MotionEvent.ACTION_DOWN, p[0], p[1]);
		ev(MotionEvent.ACTION_UP, p[0], p[1]);
	}

	private Scan scan() throws Exception {
		return (Scan) g("scan");
	}

	/** Waits for the row of a key then for the key, and chooses each. */
	private void choose(Board.Key q) throws Exception {
		steps((int) q.y);
		button();
		steps((int) q.x);
		button();
	}

	@Test
	public void theLightFindsEachLetter() throws Exception {
		open();
		button();
		assertTrue("the first row is lit", scan().lights(0) && scan().lights(7) && !scan().lights(8));
		shot(fr, "scan-row");
		for (String c : new String[] { "l", "e", "s" }) choose(find(c));
		choose(key(Board.SPACE));
		choose(find("a"));
		assertEquals("les a", k.f.e.toString());
		steps((int) find("a").y);
		button();
		assertTrue(scan().lights(keys().indexOf(find("a"))) || find("a").x > 0);
		shot(fr, "scan-key");
	}

	private Board.Key key(int kind) throws Exception {
		for (Board.Key q : keys()) if (q.kind == kind) return q;
		throw new AssertionError(kind);
	}

	@Test
	public void backspaceShiftAndDigits() throws Exception {
		open();
		button();
		choose(find("a"));
		choose(key(Board.BACK));
		choose(key(Board.SHIFT));
		choose(find("e"));
		choose(key(Board.ALT));
		for (Board.Key q : keys())
			if (q.kind == Board.CHAR && "0".equals(layout().at(q.code, 2))) {
				choose(q);
				break;
			}
		assertEquals("E0", k.f.e.toString());
	}

	/** A row chosen by mistake lets go after two turns; a phone left alone stops. */
	@Test
	public void mistakesAndRest() throws Exception {
		open();
		button();
		button();
		assertTrue(scan().lights(0) && !scan().lights(1));
		steps(16);
		assertTrue("the rows again", scan().lights(0) && scan().lights(1));
		steps(30);
		for (int i = 0; i < keys().size(); i++) assertFalse(scan().lights(i));
		button();
		assertTrue("a press wakes it", scan().lights(0));
		assertEquals("", k.f.e.toString());
		k.onFinishInputView(true);
		assertFalse(scan().lights(0));
	}

	/** The suggestions are the first row, and a whole word costs two presses. */
	@Test
	public void theSuggestionsAreARow() throws Exception {
		board(ID, NARROW);
		after("bonj");
		settle();
		v.draw(
			new android.graphics.Canvas(
				android.graphics.Bitmap.createBitmap(800, 900, android.graphics.Bitmap.Config.ARGB_8888)
			)
		);
		String first = v.tips.get(0).label;
		// A row of one is chosen with it.
		boolean several = v.tips.size() > 1;
		button();
		assertTrue(scan().lights(1000));
		shot(fr, "scan-tips");
		button();
		if (several) button();
		assertEquals(first + " ", k.f.e.toString());
	}

	/** Any key of a switch or of a physical keyboard is the button, held or not. */
	@Test
	public void aSwitchIsTheButton() throws Exception {
		open();
		for (int repeat : new int[] { 0, 1, 2 })
			assertTrue(k.onKeyDown(KeyEvent.KEYCODE_ENTER, new KeyEvent(0, 0, 0, KeyEvent.KEYCODE_ENTER, repeat, 0, 1, 28)));
		assertTrue("the first press woke the light, held it does nothing more", scan().lights(0) && scan().lights(1));
		assertTrue(k.onKeyDown(KeyEvent.KEYCODE_SPACE, new KeyEvent(0, 0, 0, KeyEvent.KEYCODE_SPACE, 0, 0, 1, 57)));
		assertTrue(scan().lights(0) && !scan().lights(1));
		assertEquals("", k.f.e.toString());
	}

	/** Nothing of it exists on another board. */
	@Test
	public void theOthersHaveNone() throws Exception {
		open();
		button();
		assertNotNull(scan());
		Store.choose(k, "board-nine");
		settle();
		assertNull(scan());
		assertFalse(v.scanned());
		Store.choose(k, ID);
		assertTrue(Robolectric.buildActivity(Practice.class).setup().get().isFinishing());
	}
}
