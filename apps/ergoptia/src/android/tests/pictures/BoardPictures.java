package keyboard;

import static org.junit.Assert.*;

import android.view.MotionEvent;
import java.nio.file.*;
import java.util.*;
import java.util.concurrent.TimeUnit;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.ShadowLooper;

/** The pictures of the keyboards that do not write with a key for each letter, each one caught while it writes. */
@RunWith(RobolectricTestRunner.class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = 34)
public class BoardPictures extends BigBench {

	@Test
	@Config(qualifiers = Pictures.PHONE + Pictures.LIGHT)
	public void light() throws Exception {
		all("light");
	}

	@Test
	@Config(qualifiers = Pictures.PHONE + Pictures.DARK)
	public void dark() throws Exception {
		all("dark");
	}

	private void all(String look) throws Exception {
		big(look);
		morse(look);
		braille(look);
		pen(look);
		button(look);
	}

	private void big(String look) throws Exception {
		open("board-thumb-fr");
		write("bon", false);
		wrote("bon");
		assertFalse("words are offered", v.tips.isEmpty());
		draw("big", look);
	}

	/** A dot, then a dash, before the silence that ends the letter. */
	private void morse(String look) throws Exception {
		open("board-morse-two");
		for (String signal : new String[] { ".", "-" }) tap(Board.CHAR, find(Way.value(signal)).code);
		assertEquals("· –   a", v.tips.get(0).label);
		draw("morse", look);
		silence(Shared.Defaults.MORSE_PAUSE + 1);
		wrote("a");
	}

	/** Two fingers on the dots 1 and 2: a word in the contracted code, the letter of the picture in the other. */
	private void braille(String look) throws Exception {
		dots("fr_contracted", "bien", null);
		dots("fr", "b", look);
	}

	/** Presses the dots 1 and 2 after a word, and draws them pressed when a look is given. */
	private void dots(String code, String written, String look) throws Exception {
		Store.prefs(RuntimeEnvironment.getApplication()).edit().putString(BrailleCode.CHOICE, code).commit();
		open("board-braille");
		// The sign drawn large above a finger would hide the dot above.
		Store.prefs(k).edit().putBoolean("bubble", false).commit();
		k.onStartInputView(k.i, false);
		after("le ");
		List<float[]> down = new ArrayList<float[]>();
		for (String dot : new String[] { "1", "2" }) {
			float[] at = middle(find(Way.value(dot)));
			int finger = down.size();
			down.add(new float[] { at[0], at[1], finger });
			fingers(action(finger, MotionEvent.ACTION_DOWN, MotionEvent.ACTION_POINTER_DOWN), down);
		}
		if (look != null) draw("braille", look);
		for (int finger = down.size() - 1; finger >= 0; finger--) {
			fingers(action(finger, MotionEvent.ACTION_UP, MotionEvent.ACTION_POINTER_UP), down);
			down.remove(finger);
		}
		wrote("le " + written);
	}

	/** What Android calls the move of the first finger, or of another one. */
	private static int action(int finger, int first, int other) {
		return finger == 0 ? first : other | (finger << MotionEvent.ACTION_POINTER_INDEX_SHIFT);
	}

	private void pen(String look) throws Exception {
		open("board-pen");
		for (String s : shape("m").split(";")) stroke(s);
		draw("pen", look);
		silence(Shared.Defaults.PEN_PAUSE + 1);
		wrote("m");
	}

	/** The strokes of a letter, as the build gives them to the tests. */
	private static String shape(String letter) throws Exception {
		for (String line : new String(Files.readAllBytes(Paths.get("out/pen.tsv")), "UTF-8").split("\n")) {
			String[] f = line.split("\t");
			if (f[0].equals(letter)) return f[1];
		}
		throw new AssertionError("no shape of " + letter);
	}

	/** The light on a row, once a first press started it. */
	private void button(String look) throws Exception {
		open("board-scan");
		// Without suggestions, which light up first.
		Store.prefs(k).edit().putInt("tips", 0).commit();
		settle();
		Board.Key start = find("k");
		press(start);
		silence(Shared.Defaults.SCAN_STEP);
		Scan scan = (Scan) g("scan");
		int lit = 0;
		for (int i = 0; i < keys().size(); i++) if (scan.lights(i)) {
			assertEquals("one row is lit", 1, keys().get(i).y, 0);
			lit++;
		}
		assertTrue("the whole row is lit", lit > 1);
		draw("button", look);
	}

	private void press(Board.Key q) throws Exception {
		float[] at = middle(q);
		ev(MotionEvent.ACTION_DOWN, at[0], at[1]);
		ev(MotionEvent.ACTION_UP, at[0], at[1]);
	}

	/** Shows a board in the theme of the phone, with nothing written. */
	private void open(String id) throws Exception {
		Store.prefs(RuntimeEnvironment.getApplication()).edit().putString("theme", "system").commit();
		board(id, NARROW);
		after("");
		settle();
	}

	private static void silence(int ms) {
		ShadowLooper.idleMainLooper(ms, TimeUnit.MILLISECONDS);
	}

	private void wrote(String text) {
		assertEquals(text, k.f.e.toString());
	}

	private void draw(String name, String look) throws Exception {
		settle();
		shot(fr, "site-" + name + "-" + look);
	}
}
