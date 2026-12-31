package keyboard;

import static org.junit.Assert.*;

import android.view.MotionEvent;
import java.util.ArrayList;
import java.util.List;
import org.junit.*;
import org.robolectric.annotation.*;

/** The boards of big keys: every letter by its gesture, on every board and screen. */
@Config(sdk = 34, qualifiers = "w390dp-h860dp-xhdpi")
public class BigTest extends BigBench {

	@Test
	public void everyBoardWritesEveryLetter() throws Exception {
		for (String id : LETTERS)
			for (int width : new int[] { NARROW, OPEN }) {
				board(id, width);
				Store.prefs(k).edit().putString("corrects", "never").commit();
				String all = "abcdefghijklmnopqrstuvwxyz";
				for (int i = 0; i < all.length(); i++) {
					after("");
					write(all.substring(i, i + 1), false);
					assertEquals(id + " on " + width, all.substring(i, i + 1), k.f.e.toString());
				}
				shot(fr, id + "-" + width);
			}
	}

	@Test
	public void aCircleOrASlideBackGivesTheCapital() throws Exception {
		for (String id : new String[] { "board-thumb-fr", "board-honeycomb", "board-wheel" }) {
			board(id, NARROW);
			for (String c : new String[] { "e", "a", "g", "v" }) {
				after("");
				write(c, true);
				assertEquals(id, Hotstrings.upper(c), k.f.e.toString());
			}
		}
	}

	@Test
	public void aCircleTurnsBothWays() throws Exception {
		board("board-thumb-fr", NARROW);
		for (int turn : new int[] { 1, -1 }) {
			after("");
			circle(find("o"), turn);
			assertEquals("O", k.f.e.toString());
		}
	}

	/** Three sides of « p » have a letter: each owns the angle up to the middle of the next one, and a quarter turn beside the empty one. */
	@Test
	public void aSideOwnsTheAngleUpToTheNextOne() throws Exception {
		board("board-thumb-fr", NARROW);
		Store.prefs(k).edit().putBoolean("aims", false).commit();
		settle();
		Board.Key q = find("p");
		String[] sides = { "l", null, "à", null, ",", null, null, null };
		for (int s = 0; s < 8; s++) assertEquals(sides[s], layout().at(layout().big.side(q, s), 0));
		Object[][] angles = {
			{ -1.9, "l" },
			{ -.95, "l" },
			{ 0., "l" },
			{ .95, "l" },
			{ 1.05, "à" },
			{ 2.95, "à" },
			{ 3.05, "," },
			{ 5.9, "," },
		};
		for (Object[] a : angles) {
			after("");
			slide(q, (Double) a[0], 1.4f, false);
			assertEquals("angle " + a[0], a[1], k.f.e.toString());
		}
	}

	/** The keys of the most frequent letters have nothing around them: a touch that slips there is still a touch. */
	@Test
	public void frequentLettersStandAlone() throws Exception {
		for (String id : new String[] { "board-thumb-fr", "board-thumb", "board-thumbs", "board-honeycomb" }) {
			board(id, NARROW);
			for (String c : new String[] { "e", "s", "a", "i", "t", "n", "r" })
				for (int s = 0; s < 8; s++) assertNull(id + " " + c, layout().at(layout().big.side(find(c), s), 0));
			for (int s = 0; s < 8; s++) {
				after("");
				slide(find("e"), s, 1.5f, false);
				assertEquals("e", k.f.e.toString());
			}
		}
	}

	@Test
	public void aShortSlipIsStillATouch() throws Exception {
		board("board-thumb-fr", NARROW);
		after("");
		slide(find("p"), 2, .9f, false);
		assertEquals("p", k.f.e.toString());
		after("");
		slide(find("p"), 2, 1.05f, false);
		assertEquals("à", k.f.e.toString());
	}

	/** A slide away from the only sides with a letter is a touch that slipped. */
	@Test
	public void theOtherWayIsATouch() throws Exception {
		board("board-ergopti", NARROW);
		after("");
		slide(find("a"), 6, 1.5f, false);
		assertEquals("a", k.f.e.toString());
		after("");
		slide(find("a"), 3.5, 1.5f, false);
		assertEquals("half around, the only side is still meant", "i", k.f.e.toString());
	}

	/** A thumb that always leans the same way turns the sides toward it; a letter erased at once taught nothing. */
	@Test
	public void theSidesLearnTheThumb() throws Exception {
		board("board-thumb-fr", NARROW);
		Board.Key q = find("p");
		after("");
		slide(q, 1.1, 1.4f, false);
		assertEquals("à", k.f.e.toString());
		for (int i = 0; i < 60; i++) {
			slide(q, .6, 1.4f, false);
			tap(Board.SPACE, null);
		}
		after("");
		slide(q, 1.1, 1.4f, false);
		assertEquals("up leans to the right for this thumb", "l", k.f.e.toString());
		v.stop();
		String kept = Store.prefs(k).getString(Turns.KEY + "right", "");
		assertTrue(kept, Turns.reads(kept));
		assertFalse("a habit stays on this phone", Backup.write(k).contains(Turns.KEY));
		Turns t = new Turns();
		t.of(Store.prefs(k), false);
		assertTrue("" + t.of(0), t.of(0) > .3 && t.of(0) <= .4);
		assertEquals("the other hand starts straight", 0, left(t).of(0), 0);
		Turns wrong = new Turns();
		for (int i = 0; i < 50; i++) {
			wrong.slid(2, .8);
			wrong.drop();
		}
		assertEquals(0, wrong.of(2), 0);
		assertTrue(Known.takes(Turns.KEY + "right", kept));
		assertFalse(Known.takes(Turns.KEY + "right", "up"));
		assertFalse(Known.takes(Turns.KEY + "right", 3));
	}

	private Turns left(Turns t) {
		t.of(Store.prefs(k), true);
		return t;
	}

	@Test
	public void digitsAndSignsAreOnTheirLayer() throws Exception {
		board("board-thumb-fr", NARROW);
		tap(Board.ALT, null);
		shot(fr, "board-thumb-fr-digits");
		after("");
		tap(Board.CHAR, sign("5"));
		assertEquals("5", k.f.e.toString());
		assertEquals("the layer closes after one sign", 0, v.alt);
		tap(Board.ALT, null);
		slide(at(sign("0")), 0, 1.5f, false);
		assertEquals("5€", k.f.e.toString());
	}

	/** The key that has this digit. */
	private String sign(String digit) throws Exception {
		for (Board.Key q : keys()) if (q.kind == Board.CHAR && digit.equals(layout().at(q.code, 2))) return q.code;
		throw new AssertionError(digit);
	}

	/** The left hand sees the board in a mirror, letters and gestures. */
	@Test
	public void theLeftHandHasItsMirror() throws Exception {
		board("board-thumb-fr", NARROW);
		Store.prefs(k).edit().putInt("handFold", 1).commit();
		settle();
		assertTrue("the first key is at the right", keys().get(0).x > keys().get(2).x);
		after("");
		write("chat", false);
		assertEquals("chat", k.f.e.toString());
		assertEquals("à", layout().at(layout().big.side(find("p"), 6), 0));
	}

	/** Two thumbs overlap: the second lands while the first still slides, and even lifts before it. */
	@Test
	public void lettersComeInTheOrderTheFingersLanded() throws Exception {
		board("board-thumbs", OPEN);
		float[] one = middle(keys().get(0)),
			two = middle(keys().get(1));
		after("");
		both(MotionEvent.ACTION_DOWN, one, null);
		both(MotionEvent.ACTION_POINTER_DOWN | (1 << 8), one, two);
		both(MotionEvent.ACTION_POINTER_UP | (1 << 8), one, two);
		assertEquals("the second waits for the first", "", k.f.e.toString());
		both(MotionEvent.ACTION_UP, one, null);
		assertEquals(layout().at(keys().get(0).code, 0) + layout().at(keys().get(1).code, 0), k.f.e.toString());
	}

	/** On one side or floating, a board keeps its letters and stays inside its keys. */
	@Test
	public void theBoardFollowsThePlaceOfTheKeyboard() throws Exception {
		for (String place : new String[] { Stand.LEFT, Stand.RIGHT, Stand.FLOAT }) {
			board("board-honeycomb", NARROW);
			new Stand(Store.prefs(k), Posture.UPRIGHT).use(place);
			k.setInputView(fr);
			k.onStartInputView(k.i, false);
			settle();
			Board b = (Board) g("board");
			assertTrue(place, b.width * (float) g("unit") <= v.getWidth());
			after("");
			write("abeille", false);
			assertEquals(place, "abeille", k.f.e.toString());
		}
		new Stand(Store.prefs(k), Posture.UPRIGHT).forget();
	}

	/** A physical keyboard has no big keys: it types with the last usual layout. */
	@Test
	public void aPhysicalKeyboardKeepsItsLayout() throws Exception {
		board("board-thumb-fr", NARROW);
		after("");
		android.view.KeyEvent e = new android.view.KeyEvent(0, 0, 0, android.view.KeyEvent.KEYCODE_S, 0, 0, 1, 31);
		assertTrue(k.onKeyDown(android.view.KeyEvent.KEYCODE_S, e));
		assertEquals("the key S of Ergopti", "i", k.f.e.toString());
	}

	/** A palm on the first thumb drops it: the second, which waited for it, writes once it has lifted, and not before. */
	@Test
	public void aPalmNoLongerHoldsTheLettersThatWaitForIt() throws Exception {
		board("board-thumbs", OPEN);
		float[] one = middle(keys().get(0)),
			two = middle(keys().get(1));
		String second = layout().at(keys().get(1).code, 0);
		after("");
		both(MotionEvent.ACTION_DOWN, one, null);
		both(MotionEvent.ACTION_POINTER_DOWN | (1 << 8), one, two);
		both(MotionEvent.ACTION_POINTER_UP | (1 << 8), one, two);
		assertEquals("the second waits for the first", "", k.f.e.toString());
		both(MotionEvent.ACTION_MOVE, one, null, 40);
		assertEquals("the palm writes nothing and holds nothing back", second, k.f.e.toString());
		both(MotionEvent.ACTION_UP, one, null, 40);
		assertEquals(second, k.f.e.toString());
		after("");
		both(MotionEvent.ACTION_DOWN, one, null);
		both(MotionEvent.ACTION_POINTER_DOWN | (1 << 8), one, two);
		both(MotionEvent.ACTION_MOVE, one, two, 40);
		assertEquals("the second is still down", "", k.f.e.toString());
		both(MotionEvent.ACTION_POINTER_UP | (1 << 8), one, two, 40);
		assertEquals("it writes as it lifts", second, k.f.e.toString());
		both(MotionEvent.ACTION_UP, one, null, 40);
		assertEquals(second, k.f.e.toString());
	}

	private void both(int action, float[] a, float[] b) {
		both(action, a, b, 0);
	}

	/** The same, the first touch as wide as this many mm: a palm from 26 on. */
	private void both(int action, float[] a, float[] b, float palm) {
		int n = b == null ? 1 : 2;
		MotionEvent.PointerProperties[] who = new MotionEvent.PointerProperties[n];
		MotionEvent.PointerCoords[] where = new MotionEvent.PointerCoords[n];
		for (int i = 0; i < n; i++) {
			who[i] = new MotionEvent.PointerProperties();
			who[i].id = i;
			where[i] = new MotionEvent.PointerCoords();
			where[i].x = (i == 0 ? a : b)[0];
			where[i].y = (i == 0 ? a : b)[1];
		}
		where[0].touchMajor = where[0].touchMinor = (palm * k.getResources().getDisplayMetrics().xdpi) / 25.4f;
		long t = android.os.SystemClock.uptimeMillis();
		MotionEvent e = MotionEvent.obtain(t, t, action, n, who, where, 0, 0, 1, 1, 0, 0, 0, 0);
		v.dispatchTouchEvent(e);
		e.recycle();
	}

	@Test
	public void aHotstringAndACorrectionWorkAsElsewhere() throws Exception {
		board("board-thumb-fr", NARROW);
		after("");
		write("bjr", false);
		tap(Board.STAR, null);
		assertEquals("bonjour ", k.f.e.toString());
		after("");
		write("ma regle ", false);
		assertEquals("ma règle ", k.f.e.toString());
	}

	/** One touch a letter: the words tell which. */
	@Test
	public void nineKeysFindTheWord() throws Exception {
		board("board-nine", NARROW);
		after("");
		touches("bonjour");
		assertEquals("bonjour", k.f.e.toString());
		assertEquals("bonjour", v.tips.get(0).label);
		assertTrue(v.tips.get(0).sure);
		tap(Board.SPACE, null);
		touches("tout");
		tap(Board.SPACE, null);
		touches("lamour");
		assertEquals("bonjour tout l’amour", k.f.e.toString());
		shot(fr, "board-nine-guess");
	}

	@Test
	public void backspaceTakesOneKeyBack() throws Exception {
		board("board-nine", NARROW);
		after("");
		touches("merci");
		assertEquals("merci", k.f.e.toString());
		tap(Board.BACK, null);
		assertEquals(4, k.f.e.length());
		touches("i");
		assertEquals("merci", k.f.e.toString());
		for (int i = 0; i < 5; i++) tap(Board.BACK, null);
		assertEquals("", k.f.e.toString());
	}

	@Test
	public void aCapitalStaysOnTheGuessedWord() throws Exception {
		board("board-nine", NARROW);
		after("");
		v.shift = 1;
		touches("merci");
		assertEquals("Merci", k.f.e.toString());
	}

	/** Where no word may be looked for, the same key goes through its letters. */
	@Test
	public void aPasswordIsSpelled() throws Exception {
		start(NARROW);
		Store.choose(k, "board-nine");
		k.i.inputType = android.text.InputType.TYPE_CLASS_TEXT | android.text.InputType.TYPE_TEXT_VARIATION_PASSWORD;
		k.onStartInputView(k.i, false);
		settle();
		v.shift = 0;
		touches("b");
		assertEquals("a", k.f.e.toString());
		touches("b");
		assertEquals("b", k.f.e.toString());
		touches("d");
		assertEquals("bd", k.f.e.toString());
	}

	/** A screen reader finds each letter where it is drawn, and writes it without a slide. */
	@Test
	public void aScreenReaderFindsEveryLetter() throws Exception {
		for (String id : LETTERS) {
			board(id, NARROW);
			java.lang.reflect.Method m = KeyboardView.class.getDeclaredMethod("parts");
			m.setAccessible(true);
			List<String> names = new ArrayList<String>();
			Spoken.Part w = null;
			for (Object o : (List<?>) m.invoke(v)) {
				Spoken.Part p = (Spoken.Part) o;
				names.add(p.name);
				if (p.name.equals("w")) w = p;
			}
			assertNotNull(id + " " + names, w);
			after("");
			w.press.run();
			assertEquals("w", k.f.e.toString());
		}
	}

	/** Neighbors for the word engine: the next side is near, another key is far. */
	@Test
	public void theWordEngineKnowsWhichGesturesAreNear() throws Exception {
		board("board-thumb-fr", NARROW);
		ergopti.dictionary.KeyNeighbours near = new ergopti.dictionary.KeyNeighbours(v.neighbours());
		assertTrue("f and g are two sides of « m »", near.touching('f', 'm') && near.touching('g', 'm'));
		assertFalse("e and s are two keys", near.touching('e', 's'));
		float[] at = new float[2];
		Stroke s = new Stroke(0, 0, 10);
		s.to(20, -20);
		layout().big.fell(find("p"), s, at);
		assertEquals(
			"between « l » and « à »",
			near.squareFrom('l', at[0], at[1]),
			near.squareFrom('à', at[0], at[1]),
			1e-3
		);
		assertTrue(near.squareFrom('l', at[0], at[1]) < .5f);
	}
}
