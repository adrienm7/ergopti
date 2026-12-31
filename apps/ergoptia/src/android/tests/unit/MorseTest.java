package keyboard;

import static org.junit.Assert.*;

import android.view.MotionEvent;
import java.util.*;
import java.util.concurrent.TimeUnit;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.*;

/** Morse on two keys and on one: the letters, the silence that ends them, and what stands around. */
@Config(sdk = 34, qualifiers = "w390dp-h860dp-xhdpi")
public class MorseTest extends BigBench {

	private static final String TWO = "board-morse-two",
		ONE = "board-morse-one";

	private Board.Key key(String signal) throws Exception {
		for (Board.Key q : keys()) if (q.kind == Board.CHAR && layout().at(q.code, 0).equals(Way.value(signal))) return q;
		throw new AssertionError(signal);
	}

	private void code(String code) throws Exception {
		for (char c : code.toCharArray()) tap(Board.CHAR, key(String.valueOf(c)).code);
	}

	private static void silence(int ms) {
		ShadowLooper.idleMainLooper(ms, TimeUnit.MILLISECONDS);
	}

	/** Presses the only key this long. */
	private void press(String signal, int ms) throws Exception {
		float[] p = middle(key(signal));
		ev(MotionEvent.ACTION_DOWN, p[0], p[1]);
		silence(ms);
		ev(MotionEvent.ACTION_UP, p[0], p[1]);
	}

	@Test
	public void everySignIsWritten() throws Exception {
		board(TWO, NARROW);
		Store.prefs(k).edit().putString("corrects", "never").commit();
		shot(fr, "morse-two");
		String[][] all = {
			Shared.Morse.SIGNS_TEXT,
			Shared.Morse.SIGNS_CODE,
			Shared.Morse.MORE_TEXT,
			Shared.Morse.MORE_CODE,
		};
		for (int t = 0; t < 4; t += 2) for (int i = 0; i < all[t].length; i++) {
			after("");
			v.shift = 0;
			code(all[t + 1][i]);
			assertEquals("it waits for a silence", "", k.f.e.toString());
			silence(Shared.Defaults.MORSE_PAUSE + 1);
			assertEquals(all[t + 1][i], all[t][i], k.f.e.toString());
		}
	}

	@Test
	public void theSpaceEndsTheLetter() throws Exception {
		board(TWO, NARROW);
		after("");
		code("...");
		silence(Shared.Defaults.MORSE_PAUSE + 1);
		code("---");
		silence(Shared.Defaults.MORSE_PAUSE + 1);
		code("...");
		tap(Board.SPACE, null);
		assertEquals("sos ", k.f.e.toString());
		silence(3000);
		assertEquals("nothing comes after", "sos ", k.f.e.toString());
	}

	/** A finger that stays on its key makes no silence, however long the one before it was over. */
	@Test
	public void aSlowPressDoesNotEndTheLetter() throws Exception {
		board(TWO, NARROW);
		after("");
		code(".");
		silence(Shared.Defaults.MORSE_PAUSE - 1);
		press("-", 2 * Shared.Defaults.MORSE_PAUSE);
		assertEquals("", k.f.e.toString());
		silence(Shared.Defaults.MORSE_PAUSE + 1);
		assertEquals("a", k.f.e.toString());
	}

	/** The silence goes on for a finger that Android takes for itself. */
	@Test
	public void aFingerTakenAwayLeavesTheSilence() throws Exception {
		board(TWO, NARROW);
		after("");
		code(".");
		float[] p = middle(key("-"));
		ev(MotionEvent.ACTION_DOWN, p[0], p[1]);
		silence(2 * Shared.Defaults.MORSE_PAUSE);
		ev(MotionEvent.ACTION_CANCEL, p[0], p[1]);
		assertEquals("", k.f.e.toString());
		silence(Shared.Defaults.MORSE_PAUSE + 1);
		assertEquals("e", k.f.e.toString());
	}

	/** A busy phone handles both ends of a press at once: their dates tell the dash from the dot. */
	@Test
	public void aPressIsAsLongAsTheFingerStayed() throws Exception {
		board(ONE, NARROW);
		for (long ms : new long[] { Shared.Defaults.MORSE_DASH - 1, Shared.Defaults.MORSE_DASH }) {
			after("");
			float[] p = middle(key("_"));
			long fell = android.os.SystemClock.uptimeMillis() - 1000;
			v.dispatchTouchEvent(MotionEvent.obtain(fell, fell, MotionEvent.ACTION_DOWN, p[0], p[1], 0));
			v.dispatchTouchEvent(MotionEvent.obtain(fell, fell + ms, MotionEvent.ACTION_UP, p[0], p[1], 0));
			silence(Shared.Defaults.MORSE_PAUSE + 1);
			assertEquals(ms < Shared.Defaults.MORSE_DASH ? "e" : "t", k.f.e.toString());
		}
	}

	@Test
	public void hotstringsWork() throws Exception {
		board(TWO, NARROW);
		after("");
		for (String c : new String[] { "-...", ".---", ".-." }) {
			code(c);
			silence(Shared.Defaults.MORSE_PAUSE + 1);
		}
		tap(Board.STAR, null);
		assertEquals("bonjour ", k.f.e.toString());
	}

	@Test
	public void theBarShowsTheWay() throws Exception {
		board(TWO, NARROW);
		after("");
		code(".-");
		assertEquals("· –   a", v.tips.get(0).label);
		assertEquals("· – ·   r", v.tips.get(1).label);
		assertEquals("· – –   w", v.tips.get(2).label);
		v.tips.get(0).run();
		shot(fr, "morse-bar");
		silence(Shared.Defaults.MORSE_PAUSE + 1);
		assertFalse("" + bar(), bar().contains("·"));
	}

	/** Backspace takes a signal back before it takes a letter. */
	@Test
	public void backspaceTakesASignal() throws Exception {
		board(TWO, NARROW);
		after("x");
		code(".-");
		tap(Board.BACK, null);
		silence(Shared.Defaults.MORSE_PAUSE + 1);
		assertEquals("xe", k.f.e.toString());
		code(".");
		tap(Board.BACK, null);
		tap(Board.BACK, null);
		silence(Shared.Defaults.MORSE_PAUSE + 1);
		assertEquals("x", k.f.e.toString());
	}

	@Test
	public void whatIsNoLetterIsLetGo() throws Exception {
		board(TWO, NARROW);
		after("");
		code("..--");
		silence(Shared.Defaults.MORSE_PAUSE + 1);
		assertEquals("", k.f.e.toString());
		code(".......");
		assertTrue("seven signals are no sign", v.tips.isEmpty() || !v.tips.get(0).label.contains("·"));
		silence(3000);
		assertEquals("", k.f.e.toString());
	}

	@Test
	public void shiftGivesACapital() throws Exception {
		board(TWO, NARROW);
		after("");
		tap(Board.SHIFT, null);
		code(".-");
		silence(Shared.Defaults.MORSE_PAUSE + 1);
		code("-...");
		silence(Shared.Defaults.MORSE_PAUSE + 1);
		assertEquals("Ab", k.f.e.toString());
	}

	/** One key: how long it is pressed tells the dot from the dash. */
	@Test
	public void oneKeyIsEnough() throws Exception {
		board(ONE, NARROW);
		shot(fr, "morse-one");
		after("");
		press("_", 60);
		press("_", Shared.Defaults.MORSE_DASH + 20);
		silence(Shared.Defaults.MORSE_PAUSE + 1);
		assertEquals("a", k.f.e.toString());
		Store.prefs(k).edit().putInt(Morse.DASH, 500).putInt(Morse.PAUSE, 300).commit();
		settle();
		press("_", 400);
		silence(301);
		assertEquals("ae", k.f.e.toString());
	}

	/** The usual figures are those the settings show. */
	@Test
	public void theSettingsAgree() throws Exception {
		org.json.JSONObject pages = new org.json.JSONObject(
			Store.asset(RuntimeEnvironment.getApplication(), "settings.json")
		);
		String all = pages.toString();
		assertTrue(all.contains("\"id\":\"morsePause\""));
		for (Object[] s : new Object[][] {
			{ Morse.PAUSE, Shared.Defaults.MORSE_PAUSE },
			{ Morse.DASH, Shared.Defaults.MORSE_DASH },
		}) {
			int at = all.indexOf("\"id\":\"" + s[0] + "\""),
				from = all.lastIndexOf('{', at),
				to = all.indexOf('}', at);
			assertEquals(s[1], new org.json.JSONObject(all.substring(from, to + 1)).getInt("default"));
		}
	}

	@Test
	public void theSoundIsAskedFor() throws Exception {
		board(TWO, NARROW);
		Store.prefs(k).edit().putBoolean(Morse.SOUND, true).commit();
		after("");
		code(".-");
		silence(Shared.Defaults.MORSE_PAUSE + 1);
		assertEquals("a", k.f.e.toString());
		k.onFinishInputView(true);
	}

	/** Another field, or another layout, starts afresh. */
	@Test
	public void whatWaitsStaysInItsField() throws Exception {
		board(TWO, NARROW);
		after("");
		code("-");
		k.onFinishInputView(true);
		silence(3000);
		assertEquals("", k.f.e.toString());
		code("-");
		Store.choose(k, Shared.Defaults.LAYOUT);
		settle();
		silence(3000);
		assertEquals("", k.f.e.toString());
	}

	@Test
	public void enterEndsTheLetter() throws Exception {
		board(TWO, NARROW);
		after("");
		code("-");
		tap(Board.ENTER, null);
		assertEquals("t\n", k.f.e.toString());
	}

	@Test
	public void aScreenReaderNamesThem() throws Exception {
		board(TWO, NARROW);
		java.lang.reflect.Method m = KeyboardView.class.getDeclaredMethod("parts");
		m.setAccessible(true);
		List<String> names = new ArrayList<String>();
		for (Object o : (List<?>) m.invoke(v)) names.add(((Spoken.Part) o).name);
		assertTrue("" + names, names.contains("Point") && names.contains("Trait"));
		board(ONE, NARROW);
		Spoken.Part p = (Spoken.Part) ((List<?>) m.invoke(v)).get(0);
		assertTrue(p.name, p.name.startsWith("Point"));
		after("");
		p.press.run();
		silence(Shared.Defaults.MORSE_PAUSE + 1);
		assertEquals("e", k.f.e.toString());
	}

	@Test
	public void theTrainingTeachesTheCode() throws Exception {
		Store.choose(RuntimeEnvironment.getApplication(), TWO);
		Practice p = Robolectric.buildActivity(Practice.class).setup().get();
		java.lang.reflect.Field told = Practice.class.getDeclaredField("told");
		told.setAccessible(true);
		android.widget.TextView t = (android.widget.TextView) told.get(p);
		assertEquals("« e » : ·", t.getText().toString());
		p.value(Way.value("."));
		silence(Shared.Defaults.MORSE_PAUSE + 1);
		assertEquals("« s » : · · ·", t.getText().toString());
		for (int i = 0; i < 4; i++) p.value(Way.value(i < 2 ? "." : "-"));
		silence(Shared.Defaults.MORSE_PAUSE + 1);
		assertTrue(t.getText().toString(), t.getText().toString().startsWith("Aucune lettre. « s »"));
		shot(p.findViewById(android.R.id.content), "morse-practice");
		p.finish();
	}

	@Test(expected = IllegalArgumentException.class)
	public void anUnknownWayIsRefused() {
		Way.of("smoke", RuntimeEnvironment.getApplication(), null, null, null);
	}
}
