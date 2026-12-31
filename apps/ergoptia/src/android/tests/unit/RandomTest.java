package keyboard;

import android.content.*;
import android.graphics.RectF;
import android.os.SystemClock;
import android.text.*;
import android.view.*;
import android.view.inputmethod.*;
import java.util.*;
import org.junit.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.*;

/** Chance as a user: it types, slides, changes its mind and its field. The seed of a failure is in its message. */
@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
public class RandomTest extends Bench {

	static final String[] SNIPPETS = {
		"a",
		"e",
		"é",
		"n",
		"s",
		"t",
		" ",
		" ",
		".",
		",",
		"?",
		"'",
		"’",
		"-",
		"@",
		"★",
		"★",
		"1",
		"😀",
		"👨‍👩‍👧",
		"\u0301",
		"ß",
		"İ",
		"ﬁ",
		"ع",
		"עָ",
		"\u00a0",
		"\u202f",
		":",
		";",
		"bjr★",
		"ct★",
		"etait ",
		"maisno ",
		"zq★",
		"mel ",
	};

	/** What a field tells the keyboard after each change, as Android does. */
	void tell() {
		int s = Selection.getSelectionStart(k.f.e),
			e = Selection.getSelectionEnd(k.f.e);
		k.onUpdateSelection(0, 0, Math.min(s, e), Math.max(s, e), -1, -1);
	}

	/** No half of a character may stand alone in the text. */
	static void whole(String where, CharSequence s) {
		for (int i = 0; i < s.length(); i++) {
			boolean high = Character.isHighSurrogate(s.charAt(i));
			if (high && i + 1 < s.length() && Character.isLowSurrogate(s.charAt(i + 1))) i++;
			else Assert.assertFalse(
				where + " leaves half a character in " + s,
				high || Character.isLowSurrogate(s.charAt(i))
			);
		}
	}

	/** Whether the form that adds a hotstring is over the keys. */
	private boolean formed() {
		return fr.getChildAt(fr.getChildCount() - 1) instanceof OwnForm;
	}

	/** Everything the keyboard can do to a text. */
	void change(Random r) throws Exception {
		// The form that ★ opens over a selection takes what is typed: it is given up before long, for the field to change again.
		if (formed() && r.nextInt(3) == 0) k.close();
		int what = r.nextInt(20);
		int n = k.f.e.length();
		if (what < 9) k.value(SNIPPETS[r.nextInt(SNIPPETS.length)]);
		else if (what == 9) k.back();
		else if (what == 10) k.word();
		else if (what == 11) k.act("deleteword");
		else if (what == 12) k.act("delete");
		else if (what == 13) k.emoji("🦊");
		else if (what == 14) k.paste("collé\nlà");
		else if (what == 15 && !v.tips.isEmpty()) v.tips.get(r.nextInt(v.tips.size())).run();
		else if (what == 16) k.enter();
		else if (what == 17) {
			// A tap in the text: never inside a character.
			int at = n == 0 ? 0 : r.nextInt(n + 1);
			if (at > 0 && at < n && Character.isLowSurrogate(k.f.e.charAt(at))) at--;
			Selection.setSelection(k.f.e, at);
			k.move(0);
		} else if (what == 18) k.act("selectword");
		else if (what == 19) {
			k.heard("je", false);
			k.heard("je dicte", r.nextBoolean());
			k.heard("je dicte ceci", true);
		}
		tell();
	}

	void open() throws Exception {
		start(1170);
		Store.prefs(k).edit().putString("mine", "zq★ = premier\\ndeuxième 😀\n").commit();
		ready();
		k.i.inputType = InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_MULTI_LINE;
		k.i.imeOptions = EditorInfo.IME_FLAG_NO_ENTER_ACTION;
	}

	/** Undo pressed long enough gives the first text back, and Redo the last one, whatever happened between. */
	@Test
	public void undoneToTheStart() throws Exception {
		open();
		for (int seed = 0; seed < 60; seed++) {
			Random r = new Random(seed);
			String from = seed % 3 == 0 ? "" : "Un texte déjà là. 😀 fin";
			k.f.e.clear();
			k.f.e.append(from);
			Selection.setSelection(k.f.e, r.nextInt(5) == 0 ? 0 : from.length());
			k.onStartInput(k.i, false);
			k.onStartInputView(k.i, false);
			tell();
			StringBuilder did = new StringBuilder("seed " + seed + ":");
			for (int i = 0; i < 40; i++) {
				change(r);
				did.append(" [").append(k.f.e).append("]");
				whole(did.toString(), k.f.e);
			}
			// Undo would go in the form that ★ opened over a selection.
			if (formed()) k.close();
			String to = k.f.e.toString();
			for (int i = 0; i < 60; i++) k.tool(0);
			Assert.assertEquals(did.toString(), from, k.f.e.toString());
			for (int i = 0; i < 60; i++) k.act("redo");
			Assert.assertEquals("redo of " + did, to, k.f.e.toString());
		}
	}

	/** With nothing to help, what is tapped is what is written: no letter lost, none twice. */
	@Test
	public void exactly() throws Exception {
		open();
		SharedPreferences.Editor e = Store.prefs(k)
			.edit()
			.putBoolean("caps", false)
			.putBoolean("words_fr", false)
			.putBoolean("words_en", false)
			.putBoolean("point", false)
			.putInt("reach", 0)
			.putString("mine", "");
		for (Store.Family f : Store.FAMILIES) e.putBoolean("family_" + f.id, false);
		e.commit();
		settle();
		Random r = new Random(1);
		k.onStartInputView(k.i, false);
		v.shift = 0;
		lay();
		Layout l = (Layout) g("layout");
		List<Board.Key> letters = new ArrayList<>();
		for (Board.Key q : ((Board) g("board")).keys)
			if (
				q.kind == Board.SPACE || (q.kind == Board.CHAR && l.at(q.code, 0) != null && !Layout.isDead(l.at(q.code, 0)))
			) letters.add(q);
		StringBuilder want = new StringBuilder();
		// Fast fingers: the next one comes down before the last one is up.
		Board.Key held = null;
		for (int i = 0; i < 600; i++) {
			Board.Key q = letters.get(r.nextInt(letters.size()));
			String sign = q.kind == Board.SPACE ? " " : l.at(q.code, 0);
			if (sign.equals("★")) continue;
			float[] p = at(q.kind, q.code);
			if (held == null && r.nextInt(3) == 0 && q.kind != Board.SPACE) {
				float[] o = p;
				Board.Key next = letters.get(r.nextInt(letters.size()));
				String second = next.kind == Board.SPACE ? null : l.at(next.code, 0);
				if (second == null || second.equals("★") || next == q) continue;
				roll(o, at(next.kind, next.code), r.nextBoolean());
				want.append(sign).append(second);
			} else {
				ev(0, p[0], p[1]);
				ev(1, p[0], p[1]);
				want.append(sign);
			}
			Assert.assertEquals("after " + i + " taps", want.toString(), k.f.e.toString());
		}
	}

	/** A tap in the bar writes the suggestion that was seen, even when a letter still held changes them; or nothing. */
	@Test
	public void whatIsSeen() throws Exception {
		open();
		Store.prefs(k).edit().putBoolean("caps", false).commit();
		settle();
		k.onStartInputView(k.i, false);
		v.shift = 0;
		Layout l = (Layout) g("layout");
		int written = 0;
		for (String word : "bonjour maison voiture demain toujours personne regarder ensemble histoire".split(" "))
			for (int n = 2; n < word.length(); n++) for (int box = 0; box < 4; box++) {
				k.f.e.clear();
				write(word.substring(0, n));
				fr.draw(new android.graphics.Canvas(paper));
				List<?> boxes = (List<?>) g("tipBoxes");
				if (box >= boxes.size()) break;
				String label = v.tips.get(box).label;
				RectF at = (RectF) boxes.get(box);
				String next = word.substring(n, n + 1);
				Board.Key key = null;
				for (Board.Key q : ((Board) g("board")).keys) if (q.kind == Board.CHAR && next.equals(l.at(q.code, 0))) key = q;
				roll(at(Board.CHAR, key.code), new float[] { at.centerX(), at.centerY() }, true);
				String now = k.f.e.toString();
				if (now.equals(label + " ")) written++;
				else Assert.assertEquals(label + " was seen", word.substring(0, n + 1), now);
			}
		Assert.assertTrue("" + written, written > 20);
	}

	/** Two fingers that overlap: the first or the second leaves first. */
	void roll(float[] a, float[] b, boolean firstUp) {
		long t = SystemClock.uptimeMillis();
		MotionEvent.PointerProperties[] pp = { new MotionEvent.PointerProperties(), new MotionEvent.PointerProperties() };
		MotionEvent.PointerCoords[] pc = { new MotionEvent.PointerCoords(), new MotionEvent.PointerCoords() };
		for (int i = 0; i < 2; i++) {
			pp[i].id = i;
			pc[i].x = (i == 0 ? a : b)[0];
			pc[i].y = (i == 0 ? a : b)[1];
		}
		int up = firstUp ? 0 : 1;
		v.dispatchTouchEvent(MotionEvent.obtain(t, t, 0, 1, pp, pc, 0, 0, 1, 1, 0, 0, 0, 0));
		v.dispatchTouchEvent(MotionEvent.obtain(t, t + 60, 5 | (1 << 8), 2, pp, pc, 0, 0, 1, 1, 0, 0, 0, 0));
		v.dispatchTouchEvent(MotionEvent.obtain(t, t + 90, 6 | (up << 8), 2, pp, pc, 0, 0, 1, 1, 0, 0, 0, 0));
		MotionEvent.PointerProperties[] one = { pp[1 - up] };
		MotionEvent.PointerCoords[] there = { pc[1 - up] };
		v.dispatchTouchEvent(MotionEvent.obtain(t, t + 120, 1, 1, one, there, 0, 0, 1, 1, 0, 0, 0, 0));
	}

	static final int[] TYPES = {
		0,
		InputType.TYPE_CLASS_TEXT,
		InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_MULTI_LINE | InputType.TYPE_TEXT_FLAG_CAP_SENTENCES,
		InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD,
		InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS,
		InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_URI,
		InputType.TYPE_CLASS_NUMBER,
		InputType.TYPE_CLASS_PHONE,
		InputType.TYPE_CLASS_DATETIME,
	};

	/** A finger anywhere, long or short, one or three at once, in fields that come and go and a screen that turns. */
	@Test
	public void anywhere() throws Exception {
		open();
		Store.prefs(k).edit().putBoolean("swipe", true).commit();
		for (int seed = 0; seed < 40; seed++) {
			Random r = new Random(seed);
			List<String> did = new ArrayList<>();
			try {
				for (int i = 0; i < 60; i++) once(r, did);
			} catch (RuntimeException | AssertionError e) {
				throw new AssertionError("seed " + seed + " after " + did, e);
			}
			ev(3, 1, 1);
		}
		// Alive after all that.
		k.f = new Fake(v);
		k.i = new EditorInfo();
		k.i.inputType = InputType.TYPE_CLASS_TEXT;
		k.onStartInput(k.i, false);
		k.onStartInputView(k.i, false);
		k.value("a");
		Assert.assertTrue(k.f.e.toString().equalsIgnoreCase("a"));
	}

	private void once(Random r, List<String> did) throws Exception {
		int what = r.nextInt(12);
		View on = fr.getChildCount() > 2 && r.nextInt(3) > 0 ? fr.getChildAt(2) : v;
		float x = r.nextFloat() * fr.getWidth(),
			y = r.nextFloat() * on.getHeight();
		if (what < 8) {
			long t = SystemClock.uptimeMillis();
			int moves = r.nextInt(3);
			did.add((on == v ? "tap " : "page ") + (int) x + "," + (int) y + (moves > 0 ? " slid" : ""));
			on.dispatchTouchEvent(MotionEvent.obtain(t, t, 0, x, y, 0));
			for (int i = 0; i < moves; i++) {
				x += r.nextFloat() * 400 - 200;
				y += r.nextFloat() * 400 - 200;
				on.dispatchTouchEvent(MotionEvent.obtain(t, t + 20 * i, 2, x, y, 0));
			}
			if (r.nextInt(4) == 0) ShadowLooper.idleMainLooper(600, java.util.concurrent.TimeUnit.MILLISECONDS);
			on.dispatchTouchEvent(MotionEvent.obtain(t, t + 80, r.nextInt(12) == 0 ? 3 : 1, x, y, 0));
		} else if (what == 8) {
			did.add("field");
			k.onFinishInputView(r.nextBoolean());
			k.onFinishInput();
			k.f = new Fake(v);
			k.f.mute = r.nextInt(4) == 0;
			k.i = new EditorInfo();
			k.i.inputType = TYPES[r.nextInt(TYPES.length)];
			k.i.imeOptions = r.nextInt(8);
			k.onStartInput(k.i, false);
			k.onStartInputView(k.i, false);
		} else if (what == 9) {
			did.add("turn");
			W = new int[] { 1170, 2532, 1838, 720 }[r.nextInt(4)];
		} else if (what == 10) {
			String a = Gestes.IDS[r.nextInt(Gestes.IDS.length)];
			did.add(a);
			if (!a.equals(Gestes.NONE) && !a.equals(Bottom.TEXT)) k.act(a);
		} else if (v.tips.size() > 0) {
			did.add("tip");
			v.tips.get(r.nextInt(v.tips.size())).run();
		}
		tell();
		ShadowLooper.idleMainLooper();
		lay();
		if (r.nextInt(10) == 0) fr.draw(new android.graphics.Canvas(paper));
		whole("" + did, k.f.e);
	}

	final android.graphics.Bitmap paper = android.graphics.Bitmap.createBitmap(
		300,
		300,
		android.graphics.Bitmap.Config.ARGB_8888
	);
}
