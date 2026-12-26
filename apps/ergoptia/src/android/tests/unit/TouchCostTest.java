package keyboard;

import ergopti.dictionary.Context;
import ergopti.dictionary.KeyNeighbours;
import ergopti.dictionary.Letters;
import ergopti.dictionary.Rules;
import ergopti.dictionary.UserWords;
import ergopti.dictionary.Vocabulary;
import ergopti.dictionary.WordEngine;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import org.junit.Assert;
import org.junit.Before;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.annotation.Config;
import org.robolectric.annotation.GraphicsMode;
import org.robolectric.shadows.ShadowLooper;

/** What a touch between two keys costs in the correction, measured from where this user touches both. */
@RunWith(RobolectricTestRunner.class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = 34, qualifiers = "w390dp-h860dp-night-480dpi")
public class TouchCostTest {

	private static final String[] ROWS = { "qwertyuiop", "asdfghjkl", "zxcvbnm" };
	private static final float[] INDENT = { 0, .5f, 1.5f };
	/** « fot », each finger in the middle of what this user's hand aims at, or a little on the side of « r ». */
	private static final float[] ON_T = { 4.45f, 1.5f, 8.5f, .5f, 4.5f, .5f };

	private final KeyboardTest t = new KeyboardTest();

	@Before
	public void french() {
		t.french();
	}

	private static List<KeyNeighbours.Key> keys(float dx, float dy) {
		List<KeyNeighbours.Key> l = new ArrayList<KeyNeighbours.Key>();
		for (int row = 0; row < ROWS.length; row++) for (int i = 0; i < ROWS[row].length(); i++) l.add(
			new KeyNeighbours.Key(ROWS[row].substring(i, i + 1), INDENT[row] + i, row, 1, 1).aimed(dx, dy)
		);
		return l;
	}

	/** What « fot » becomes, with fingers that fall this far from the middle of the keys. */
	private String corrected(float dx, float dy, float[] touches) throws Exception {
		android.content.Context c = org.robolectric.RuntimeEnvironment.getApplication();
		Letters letters = new Letters(Store.asset(c, "words/charset.txt"));
		Rules rules = new Rules(Store.asset(c, "words/context.toml"));
		List<Vocabulary> english = Collections.singletonList(
			new Vocabulary(Store.bytes(c, "words/en.txt"), Store.bytes(c, "words/en-context.txt"), letters)
		);
		WordEngine.Correction k = new WordEngine(
			letters,
			rules,
			english,
			english,
			new KeyNeighbours(keys(dx, dy)),
			new UserWords(letters, rules)
		).correct(Context.of("fot", rules.elisions("en"), letters), Rules.Strength.NORMAL, touches);
		return k == null ? "fot" : k.text;
	}

	/** In the middle of « t » as drawn, the touch is a « t »; for fingers that fall to the right, it lies between « r » and « t ». */
	@Test
	public void theHabitDecides() throws Exception {
		Assert.assertEquals("fot", corrected(0, 0, ON_T));
		Assert.assertEquals("for", corrected(.3f, 0, ON_T));
		// Fingers that fall to the left meant « t » all the more; it is « f » they missed.
		Assert.assertEquals("got", corrected(-.3f, 0, ON_T));
	}

	/** Which keys touch each other is a matter of drawing, not of habit. */
	@Test
	public void neighboursStay() {
		KeyNeighbours n = new KeyNeighbours(keys(.3f, .3f));
		Assert.assertTrue(n.touching('r', 't') && n.touching('r', 'e') && !n.touching('r', 'y'));
	}

	private float[] centre(char x) throws Exception {
		Layout l = (Layout) t.g("layout");
		for (Board.Key q : t.v.placed())
			if (q.kind == Board.CHAR && String.valueOf(x).equals(l.at(q.code, 0))) return t.at(q.kind, q.code);
		throw new AssertionError("no key for " + x);
	}

	private void touch(char x, float dx) throws Exception {
		float[] at = x == ' ' ? t.at(Board.SPACE, null) : centre(x);
		float by = x == ' ' ? 0 : dx * (float) t.g("unit");
		t.ev(0, at[0] + by, at[1]);
		t.ev(1, at[0] + by, at[1]);
	}

	/** The keyboard gives the engine what it learned, and only then. */
	@Test
	public void theKeyboardTellsTheEngine() throws Exception {
		t.start(1170);
		Aims.forget(t.k);
		Store.prefs(t.k).edit().putBoolean("caps", false).putInt("reach", 0).putString(Clavier.CORRECT, "off").commit();
		ShadowLooper.idleMainLooper();
		t.lay();
		t.ready();
		String word = "maintenant ";
		Predictor words = (Predictor) t.f(t.k, "words");
		float before = distance(words, 't');
		for (int i = 0; i < 25; i++) for (char x : word.toCharArray()) touch(x, .3f);
		Assert.assertEquals(before, distance(words, 't'), 0);
		t.k.onStartInput(t.k.i, false);
		t.k.onStartInputView(t.k.i, false);
		Assert.assertTrue(t.v.aims.ready());
		float after = distance(words, 't');
		Assert.assertTrue(before + " " + after, after < before - .3f);
		Store.prefs(t.k).edit().putBoolean(Aims.ON, false).commit();
		ShadowLooper.idleMainLooper();
		Assert.assertEquals(before, distance(words, 't'), .001f);
	}

	/** How much nearer to the typed key than to the one at its left a touch in the drawn middle of the typed key is. */
	private float distance(Predictor words, char typed) throws Exception {
		java.lang.reflect.Field f = Predictor.class.getDeclaredField("keys");
		f.setAccessible(true);
		KeyNeighbours n = (KeyNeighbours) f.get(words);
		float[] at = centre(typed);
		float unit = (float) t.g("unit"),
			x = (at[0] - (float) t.g("side")) / unit,
			y = (at[1] - (float) t.g("bar")) / unit;
		char left = left(typed);
		return n.squareFrom(left, x, y) - n.squareFrom(typed, x, y);
	}

	private char left(char x) throws Exception {
		Layout l = (Layout) t.g("layout");
		Board.Key at = null;
		for (Board.Key q : t.v.placed()) if (String.valueOf(x).equals(l.at(q.code == null ? "" : q.code, 0))) at = q;
		for (Board.Key q : t.v.placed())
			if (q.kind == Board.CHAR && q.y == at.y && Math.abs(q.x + q.w - at.x) < .01f) return l.at(q.code, 0).charAt(0);
		throw new AssertionError("nothing at the left of " + x);
	}
}
