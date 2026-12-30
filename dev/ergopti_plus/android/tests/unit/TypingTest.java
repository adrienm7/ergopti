package keyboard;

import android.content.*;
import android.graphics.*;
import android.os.*;
import android.text.*;
import android.view.*;
import android.view.inputmethod.*;
import android.widget.*;
import java.io.*;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.*;

/** What the keys write, and how touches find them. */
public class TypingTest extends Bench {

	@Test
	@Config(qualifiers = "w700dp-h780dp-night-420dpi")
	public void open() throws Exception {
		start(1838);
		shot(fr, "hands");
		Store.prefs(k).edit().putString("shapeOpen", "iso").putString("lastOpen", "show").commit();
		ShadowLooper.idleMainLooper();
		lay();
		chars("bjr");
		shot(fr, "open_night");
		chars("★");
		eq("bonjour ");
		chars(" il etait mel ");
		eq("bonjour il était Je te rappelle dans cinq minutes. ");
		tap(6, null);
		eq("bonjour il était mel ");
		tap(6, null);
		eq("bonjour il était mel");
		tap(0, "Backslash");
		chars("a");
		eq("bonjour il était melâ");
		tap(14, null);
		eq("bonjour il était ");
		tap(14, null);
		eq("bonjour il ");
		chars("zz★");
		eq("bonjour il zzz");
		k.tool(8);
		lay();
		ShadowLooper.idleMainLooper();
		lay();
		shot(fr, "emoji");
		k.emoji("😀");
		k.close();
		tap(6, null);
		tap(3, null);
		chars("s");
		tap(3, null);
		tap(3, null);
		tap(0, "KeyJ");
		tap(0, "KeyK");
		tap(3, null);
		Assert.assertEquals(0, v.alt);
		eq("bonjour il zzz(()");
		float[] p = at(0, "KeyD");
		ev(0, p[0], p[1]);
		ShadowLooper.idleMainLooper(400, java.util.concurrent.TimeUnit.MILLISECONDS);
		shot(fr, "long");
		ev(1, p[0], p[1]);
		Store.prefs(k).edit().putBoolean("digitsOpen", false).commit();
		ShadowLooper.idleMainLooper();
		lay();
		shot(fr, "open_nodigits");
		tap(4, null);
		tap(1, "7");
		shot(fr, "open_sym");
		Assert.assertTrue(k.f.e.toString().contains("7"));
	}

	@Test
	@Config(qualifiers = "w700dp-h780dp-night-420dpi")
	public void momentary() throws Exception {
		start(1838);
		v.shift = 0;
		Store.prefs(k).edit().putBoolean("momentary", true).putBoolean("caps", false).commit();
		ShadowLooper.idleMainLooper();
		lay();
		float[] a = at(3, null),
			n = at(0, "KeyJ");
		long t = SystemClock.uptimeMillis();
		MotionEvent.PointerProperties[] pp = { new MotionEvent.PointerProperties(), new MotionEvent.PointerProperties() };
		pp[0].id = 0;
		pp[1].id = 1;
		MotionEvent.PointerCoords[] pc = { new MotionEvent.PointerCoords(), new MotionEvent.PointerCoords() };
		pc[0].x = a[0];
		pc[0].y = a[1];
		pc[1].x = n[0];
		pc[1].y = n[1];
		ev(0, a[0], a[1]);
		Assert.assertEquals(1, v.alt);
		for (int i = 0; i < 2; i++) {
			v.dispatchTouchEvent(MotionEvent.obtain(t, t, 5 | (1 << 8), 2, pp, pc, 0, 0, 1, 1, 0, 0, 0, 0));
			v.dispatchTouchEvent(MotionEvent.obtain(t, t, 6 | (1 << 8), 2, pp, pc, 0, 0, 1, 1, 0, 0, 0, 0));
		}
		eq("((");
		Assert.assertEquals(1, v.alt);
		ev(1, a[0], a[1]);
		Assert.assertEquals(0, v.alt);
		tap(0, "KeyJ");
		eq("((s");
		tap(2, null);
		tap(0, "KeyJ");
		tap(0, "KeyJ");
		eq("((sSs");
	}

	@Test
	@Config(qualifiers = "w700dp-h780dp-night-420dpi")
	public void phys() throws Exception {
		start(1838);
		k.onKeyDown(KeyEvent.KEYCODE_Q, new KeyEvent(0, 0, 0, KeyEvent.KEYCODE_Q, 0, 0, 1, 16));
		k.onKeyDown(KeyEvent.KEYCODE_E, new KeyEvent(0, 0, 0, KeyEvent.KEYCODE_E, 0, KeyEvent.META_SHIFT_ON, 1, 18));
		eq("èO");
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void habits() throws Exception {
		start(1170);
		Store.prefs(k).edit().putBoolean("caps", false).commit();
		ShadowLooper.idleMainLooper();
		v.shift = 0;
		chars("la  le");
		eq("la. le");
		Store.prefs(k).edit().putBoolean("point", false).putBoolean("undo", false).commit();
		ShadowLooper.idleMainLooper();
		k.f.e.clear();
		chars("la  bjr★");
		eq("la  bonjour ");
		tap(6, null);
		eq("la  bonjour");
		tap(6, null);
		eq("la  bonjou");
		Store.prefs(k).edit().putInt("tips", 0).commit();
		ShadowLooper.idleMainLooper();
		chars(" bjr");
		Assert.assertEquals("", bar());
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
	public void swipe() throws Exception {
		start(1170);
		Store.prefs(k).edit().putBoolean("swipe", true).putBoolean("caps", false).commit();
		ShadowLooper.idleMainLooper();
		lay();
		v.shift = 0;
		float[] p = at(0, "KeyJ");
		float h = (float) g("rowH");
		ev(0, p[0], p[1]);
		ev(2, p[0], p[1] - h);
		ev(1, p[0], p[1] - h);
		ev(0, p[0], p[1]);
		ev(2, p[0], p[1] + h);
		ev(1, p[0], p[1] + h);
		tap(0, "KeyJ");
		eq("S(s");
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
	public void aim() throws Exception {
		start(1170);
		ready();
		Store.prefs(k).edit().putBoolean("caps", false).putString(Clavier.CORRECT, "off").commit();
		ShadowLooper.idleMainLooper();
		v.shift = 0;
		lay();
		chars("bonjo");
		float[] a = at(0, "KeyR"),
			b = at(0, "KeyF");
		Layout l = (Layout) g("layout");
		String u = null,
			no = null;
		for (Board.Key q : ((Board) g("board")).keys) if ("u".equals(q.kind == 0 ? l.at(q.code, 0) : null)) u = q.code;
		float[] p = at(0, u);
		float w = (float) g("unit");
		String side = null;
		for (Board.Key q : ((Board) g("board")).keys)
			if (q.kind == 0 && Math.abs(at(0, q.code)[0] - p[0] - w) < 2 && Math.abs(at(0, q.code)[1] - p[1]) < 2) side =
				q.code;
		float[] n = at(0, side);
		String other = l.at(side, 0);
		float x = n[0] - w * .4f;
		ev(0, x, n[1]);
		ev(1, x, n[1]);
		eq("bonjou");
		tap(6, null);
		ev(0, n[0], n[1]);
		ev(1, n[0], n[1]);
		eq("bonjo" + other);
		tap(6, null);
		Store.prefs(k).edit().putInt("reach", 0).commit();
		ShadowLooper.idleMainLooper();
		ev(0, x, n[1]);
		ev(1, x, n[1]);
		eq("bonjo" + other);
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void deadLayer() throws Exception {
		start(1170);
		Store.prefs(k).edit().putBoolean("caps", false).commit();
		Store.choose(k, "ergol");
		ShadowLooper.idleMainLooper();
		v.shift = 0;
		lay();
		Layout l = (Layout) g("layout");
		Assert.assertEquals("★", l.show(l.at("KeyO", 0)));
		shot(fr, "ergol");
		tap(0, "KeyO");
		Assert.assertEquals("1dk", v.dead);
		Assert.assertEquals("é", l.after(v.dead, "s"));
		Assert.assertNull(l.after(v.dead, "w"));
		shot(fr, "ergol_dead");
		tap(0, "KeyS");
		eq("é");
		Assert.assertNull(v.dead);
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void neighbours() throws Exception {
		start(1170);
		Store.choose(k, "azerty");
		ShadowLooper.idleMainLooper();
		lay();
		ergopti.dictionary.KeyNeighbours n = new ergopti.dictionary.KeyNeighbours(v.neighbours());
		Assert.assertTrue(n.touching('e', 'z') && n.touching('e', 'r') && !n.touching('e', 'p'));
		Assert.assertTrue(n.besideSpace('b'));
	}

	/** « ⍽? » : the space that no line breaks at is written with its sign. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void noBreakSpace() throws Exception {
		start(1170);
		Layout l = (Layout) g("layout");
		Assert.assertEquals(Layout.NO_BREAK + "?", l.show("\u202f?"));
		Assert.assertEquals(Layout.NO_BREAK + "!", l.show("\u00a0!"));
		Assert.assertEquals(String.valueOf(Layout.NO_BREAK), l.show("\u00a0"));
		Assert.assertEquals("a", l.show("a"));
		tap(2, null);
		shot(fr, "shift_layer");
	}

	/** Sentences typed with fingers that miss the center of the keys: the areas follow the letters expected. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
	public void missedTouches() throws Exception {
		start(1170);
		SharedPreferences p = Store.prefs(k);
		String[] said = {
			"je voudrais savoir si tu viens demain soir avec nous",
			"nous avons pris le train pour aller voir la mer",
			"il faut que je te parle de quelque chose",
			"elle a perdu ses clés dans la rue hier matin",
			"merci pour ton message je te rappelle plus tard",
			"on se retrouve devant la gare vers midi",
		};
		float[] wrong = new float[3];
		for (int way = 0; way < wrong.length; way++) {
			p.edit()
				.putBoolean("caps", false)
				.putInt("reach", way == 0 ? 0 : KeyboardView.REACH)
				.putString(Clavier.CORRECT, way == 2 ? "auto" : "off")
				.commit();
			ready();
			java.util.Random random = new java.util.Random(7);
			int all = 0,
				bad = 0;
			for (String s : said) {
				k.f.e.clear();
				k.onStartInput(k.i, false);
				k.onStartInputView(k.i, false);
				v.shift = 0;
				float unit = (float) g("unit");
				for (char x : (s + " ").toCharArray()) {
					float[] at = letterAt(x);
					float dx = x == ' ' ? 0 : (float) random.nextGaussian() * .3f * unit,
						dy = x == ' ' ? 0 : (float) random.nextGaussian() * .3f * unit;
					ev(0, at[0] + dx, at[1] + dy);
					ev(1, at[0] + dx, at[1] + dy);
				}
				all += s.length();
				bad += distance(s, k.f.e.toString().trim());
			}
			wrong[way] = (100f * bad) / all;
		}
		System.out.println("TypingTest letters wrong: " + java.util.Arrays.toString(wrong) + " %");
		Assert.assertTrue(wrong[1] < wrong[0] / 2);
		Assert.assertTrue(wrong[2] <= wrong[1]);
	}

	private float[] letterAt(char x) throws Exception {
		if (x == ' ') return at(Board.SPACE, null);
		Layout l = (Layout) g("layout");
		for (Board.Key q : ((Board) g("board")).keys)
			if (q.kind == Board.CHAR && String.valueOf(x).equals(l.at(q.code, 0))) return at(q.kind, q.code);
		throw new IllegalArgumentException("no key for " + x);
	}

	/** The letters to add, remove or change between two texts. */
	private static int distance(String a, String b) {
		int[] row = new int[b.length() + 1];
		for (int j = 0; j < row.length; j++) row[j] = j;
		for (int i = 1; i <= a.length(); i++) {
			int corner = row[0];
			row[0] = i;
			for (int j = 1; j < row.length; j++) {
				int up = row[j];
				row[j] = Math.min(Math.min(row[j], row[j - 1]) + 1, corner + (a.charAt(i - 1) == b.charAt(j - 1) ? 0 : 1));
				corner = up;
			}
		}
		return row[b.length()];
	}
}
