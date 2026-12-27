package keyboard;

import android.text.Selection;
import org.junit.Assert;
import org.junit.Before;
import org.junit.Test;
import org.robolectric.shadows.ShadowLooper;

/** Backspace held, and the finger that slides from it. */
public class EraserTest extends Bench {

	private float x, y, step;

	@Before
	public void open() throws Exception {
		start(1080);
		Store.prefs(k).edit().putBoolean("caps", false).commit();
		ShadowLooper.idleMainLooper();
		float[] p = at(Board.BACK, null);
		x = p[0];
		y = p[1];
		step = Eraser.STEP * k.getResources().getDisplayMetrics().density;
	}

	private void text(String s) {
		k.f.e.clear();
		k.f.e.append(s);
		Selection.setSelection(k.f.e, s.length());
		k.onUpdateSelection(0, 0, s.length(), s.length(), -1, -1);
	}

	private void to(float words) {
		ev(2, x - words * step, y);
	}

	/** To the left a word more at each step, to the right they come back, the first letter too. */
	@Test
	public void slides() {
		text("il fait très beau");
		ev(0, x, y);
		eq("il fait très bea");
		to(.5f);
		eq("il fait très bea");
		to(1.1f);
		eq("il fait très ");
		to(3.2f);
		eq("il ");
		to(2.1f);
		eq("il fait ");
		to(9);
		eq("");
		to(1.1f);
		eq("il fait très ");
		to(0);
		eq("il fait très beau");
		to(2.1f);
		ev(1, x - 2.1f * step, y);
		eq("il fait ");
		// One step for Undo, whatever the finger did.
		k.tool(0);
		eq("il fait très beau");
	}

	/** Back on its key, the finger erases nothing more; a touch Android takes away leaves the text as it is. */
	@Test
	public void backOnTheKey() {
		text("il fait beau");
		ev(0, x, y);
		to(2.1f);
		to(0);
		ShadowLooper.idleMainLooper(3, java.util.concurrent.TimeUnit.SECONDS);
		eq("il fait beau");
		to(1.1f);
		ev(android.view.MotionEvent.ACTION_CANCEL, x, y);
		ShadowLooper.idleMainLooper(3, java.util.concurrent.TimeUnit.SECONDS);
		eq("il fait ");
	}

	/** Emojis, lines and signs come back as they were. */
	@Test
	public void whateverIsThere() {
		for (String s : new String[] { "un\ndeux trois 😀", "ligne\n", "eh bien…", "a", "l’été, enfin !" }) {
			text(s);
			ev(0, x, y);
			for (int i = 1; i < 9; i++) to(i + .1f);
			eq("");
			to(0);
			ev(1, x, y);
			if (s.endsWith("\n")) eq(s.substring(0, s.length() - 1));
			else eq(s);
		}
	}

	/** A finger that slides no more removes nothing by itself; the switch off, sliding changes nothing. */
	@Test
	public void still() {
		text("il fait très beau");
		ev(0, x, y);
		to(1.1f);
		ShadowLooper.idleMainLooper(3, java.util.concurrent.TimeUnit.SECONDS);
		eq("il fait très ");
		ev(1, x, y);
		Store.prefs(k).edit().putBoolean(Eraser.SLIDE, false).commit();
		text("il fait très beau");
		ev(0, x, y);
		to(3.1f);
		eq("il fait très bea");
		ev(1, x, y);
	}

	/** What is hidden is not kept to be given back. */
	@Test
	public void notInAPassword() throws Exception {
		field(android.text.InputType.TYPE_CLASS_TEXT | android.text.InputType.TYPE_TEXT_VARIATION_PASSWORD);
		text("mon secret");
		float[] p = at(Board.BACK, null);
		x = p[0];
		y = p[1];
		ev(0, x, y);
		to(2.1f);
		ev(1, x, y);
		eq("mon secre");
	}

	private int after(int ms) {
		StringBuilder b = new StringBuilder();
		for (int i = 0; i < 100; i++) b.append("abcdefghi ");
		text(b.toString());
		ev(0, x, y);
		ShadowLooper.idleMainLooper(ms, java.util.concurrent.TimeUnit.MILLISECONDS);
		ev(1, x, y);
		return 1000 - k.f.e.length();
	}

	/** Held, it goes by letters, then by words; as fast as the user asks. */
	@Test
	public void held() {
		int letters = after(1200);
		Assert.assertTrue("" + letters, letters > 8 && letters < 20);
		int words = after(4000);
		Store.prefs(k).edit().putBoolean(Eraser.WORDS, false).commit();
		int without = after(4000);
		Assert.assertTrue(words + " " + without, words > without + 20);
		Store.prefs(k).edit().putInt(Eraser.SPEED, 200).commit();
		int fast = after(4000);
		Assert.assertTrue(fast + " " + without, fast > (3 * without) / 2);
	}

	/** After a word drawn: the word, or one letter of it. */
	@Test
	public void afterADrawnWord() throws Exception {
		for (String how : new String[] { "word", "letter" }) {
			Store.prefs(k).edit().putBoolean(Drawn.ON, true).putString(Eraser.DRAWN, how).commit();
			ShadowLooper.idleMainLooper();
			text("");
			field(k.i.inputType);
			Assert.assertTrue(v.drawable);
			draw("bonjour");
			String all = k.f.e.toString();
			Assert.assertTrue(all, all.length() > 2);
			k.back();
			eq(how.equals("word") ? "" : all.substring(0, all.length() - 1));
		}
	}

	private void draw(String word) throws Exception {
		Layout l = (Layout) g("layout");
		float[] was = null;
		for (char c : word.toCharArray()) {
			float[] p = null;
			for (Board.Key q : v.placed())
				if (q.kind == Board.CHAR && String.valueOf(c).equals(l.at(q.code, 0))) p = at(Board.CHAR, q.code);
			if (was == null) ev(0, p[0], p[1]);
			else for (int i = 1; i <= 8; i++) ev(2, was[0] + ((p[0] - was[0]) * i) / 8, was[1] + ((p[1] - was[1]) * i) / 8);
			was = p;
		}
		ev(1, was[0], was[1]);
	}
}
