package keyboard;

import static org.junit.Assert.*;

import android.view.MotionEvent;
import android.view.View;
import java.util.ArrayList;
import java.util.List;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.ShadowLooper;

/** The boards of big keys in every style, under a finger, held, in a picture and beside the other layouts. */
@Config(sdk = 34, qualifiers = "w390dp-h860dp-xhdpi")
public class BigLooksTest extends BigBench {

	private android.graphics.Bitmap drawn() {
		android.graphics.Bitmap b = android.graphics.Bitmap.createBitmap(
			fr.getWidth(),
			fr.getHeight(),
			android.graphics.Bitmap.Config.ARGB_8888
		);
		fr.draw(new android.graphics.Canvas(b));
		return b;
	}

	/** How many pixels differ within a key. */
	private int changed(android.graphics.Bitmap a, android.graphics.Bitmap b, Board.Key q) throws Exception {
		float unit = (float) g("unit"),
			high = (float) g("rowH");
		int n = 0;
		for (
			int x = (int) ((float) g("side") + q.x * unit) + 1;
			x < (float) g("side") + (q.x + q.w) * unit - 1;
			x += 2
		) for (
			int y = (int) ((float) g("keysTop") + q.y * high) + 1;
			y < (float) g("keysTop") + (q.y + q.h) * high - 1;
			y += 2
		) if (a.getPixel(x, y) != b.getPixel(x, y)) n++;
		return n;
	}

	/** Whatever the style, a finger on a key shows on it, and shows the letter it would write. */
	@Test
	public void theLetterUnderTheFingerIsShown() throws Exception {
		for (String id : new String[] { "board-thumb-fr", "board-honeycomb", "board-wheel" })
			for (String look : KeyboardView.LOOKS) {
				board(id, NARROW);
				Store.prefs(k).edit().putString("look", look).putBoolean("bubble", false).commit();
				settle();
				android.graphics.Bitmap rest = drawn();
				Board.Key q = find("d");
				float[] at = middle(q);
				ev(MotionEvent.ACTION_DOWN, at[0], at[1]);
				android.graphics.Bitmap touched = drawn();
				assertTrue(id + " " + look, changed(rest, touched, q) > 50);
				ev(MotionEvent.ACTION_MOVE, at[0], at[1] + (float) g("rowH") * .6f);
				assertTrue(id + " " + look + " slides", changed(touched, drawn(), q) > 20);
				ev(MotionEvent.ACTION_CANCEL, 0, 0);
				assertEquals("nothing is left of it", 0, changed(rest, drawn(), q));
			}
	}

	/** The letter to learn shows on its key at once, and leaves it at once. */
	@Test
	public void theLetterToLearnShowsAtOnce() throws Exception {
		board("board-honeycomb", NARROW);
		Board.Key q = find("s");
		android.graphics.Bitmap rest = drawn();
		v.light(q.code);
		assertTrue(changed(rest, drawn(), q) > 20);
		v.light(null);
		assertEquals(0, changed(rest, drawn(), q));
	}

	/** A struck hexagon or slice moves within its own outline, not in the rectangle around it. */
	@Test
	public void aStruckKeyMovesInItsOutline() throws Exception {
		for (String id : new String[] { "board-honeycomb", "board-wheel" })
			for (String how : Motion.MOTIONS) {
				board(id, NARROW);
				Store.prefs(k).edit().putString(Motion.MOTION, how).commit();
				settle();
				android.graphics.Bitmap rest = drawn();
				Board.Key q = find("s");
				float[] at = middle(q);
				ev(MotionEvent.ACTION_DOWN, at[0], at[1]);
				ev(MotionEvent.ACTION_UP, at[0], at[1]);
				org.robolectric.shadows.ShadowLooper.idleMainLooper(
					Motion.LASTS_MS / 4,
					java.util.concurrent.TimeUnit.MILLISECONDS
				);
				android.graphics.Bitmap moved = drawn();
				int in = 0,
					out = 0;
				android.graphics.Bitmap own = outlined(q, rest);
				for (int y = (int) (float) g("keysTop"); y < rest.getHeight(); y++) for (
					int x = 0;
					x < rest.getWidth();
					x++
				) if (rest.getPixel(x, y) != moved.getPixel(x, y)) if (own.getPixel(x, y) != 0) in++;
				else out++;
				if (how.equals(Motion.MOTIONS[0])) assertEquals(id + " rests", 0, in + out);
				else assertTrue(id + " " + how + " moves: " + in, in > 200);
				// The wave leaves the key on purpose.
				if (!how.equals("wave")) assertEquals(id + " " + how + " stays in its key", 0, out);
			}
	}

	/** A picture of nothing but this key, its line included. */
	private android.graphics.Bitmap outlined(Board.Key q, android.graphics.Bitmap like) throws Exception {
		float unit = (float) g("unit"),
			high = (float) g("rowH"),
			left = (float) g("side") + q.x * unit,
			top = (float) g("keysTop") + q.y * high;
		android.graphics.RectF r = new android.graphics.RectF(left, top, left + q.w * unit, top + q.h * high);
		android.graphics.Bitmap b = android.graphics.Bitmap.createBitmap(
			like.getWidth(),
			like.getHeight(),
			android.graphics.Bitmap.Config.ARGB_8888
		);
		android.graphics.Paint p = new android.graphics.Paint();
		p.setStyle(android.graphics.Paint.Style.FILL_AND_STROKE);
		p.setStrokeWidth(8);
		new android.graphics.Canvas(b).drawPath(layout().big.outline(q, r, unit, high), p);
		return b;
	}

	@Test
	public void theLineCanBeTurnedOffAndTheLettersMadeCapitals() throws Exception {
		board("board-honeycomb", NARROW);
		android.graphics.Bitmap usual = drawn();
		Store.prefs(k).edit().putString(Palette.EDGE, "none").putBoolean("capitals", true).commit();
		settle();
		assertTrue(changed(usual, drawn(), find("e")) > 20);
	}

	/** The bubble over the finger follows the slide. */
	@Test
	public void theBubbleTellsTheLetter() throws Exception {
		board("board-thumb-fr", NARROW);
		Board.Key q = find("p");
		float[] at = middle(q);
		ev(MotionEvent.ACTION_DOWN, at[0], at[1]);
		android.graphics.Bitmap one = drawn();
		ev(MotionEvent.ACTION_MOVE, at[0], at[1] - 100);
		android.graphics.Bitmap two = drawn();
		int above = 0;
		for (int y = 0; y < 400; y++) for (int x = 100; x < 700; x++) if (one.getPixel(x, y) != two.getPixel(x, y)) above++;
		assertTrue("« l » in place of « p »", above > 20);
		ev(MotionEvent.ACTION_UP, at[0], at[1] - 100);
		assertEquals("l", k.f.e.toString());
	}

	/** Held: the accents and the digit of a letter, or each letter of a group. */
	@Test
	public void aLongPressOffersTheRest() throws Exception {
		board("board-thumb-fr", NARROW);
		String sign = ((Layout) g("layout")).at(find("e").code, 2);
		assertEquals(java.util.Arrays.asList("e", "E", sign, "é", "è", "ê", "ë"), held(find("e")));
		board("board-nine", NARROW);
		List<String> group = held(keys().get(0));
		assertEquals(java.util.Arrays.asList("a", "b", "c"), group.subList(0, 3));
		assertTrue("" + group, group.contains("1"));
	}

	@SuppressWarnings("unchecked")
	private List<String> held(Board.Key q) throws Exception {
		after("");
		float[] at = middle(q);
		ev(MotionEvent.ACTION_DOWN, at[0], at[1]);
		ShadowLooper.idleMainLooper(KeyboardView.HOLD_MS + 1, java.util.concurrent.TimeUnit.MILLISECONDS);
		Object finger = ((java.util.Map<Integer, Object>) g("fingers")).values().iterator().next();
		java.lang.reflect.Field pick = finger.getClass().getDeclaredField("pick");
		pick.setAccessible(true);
		List<String> l = new ArrayList<String>((List<String>) pick.get(finger));
		ev(MotionEvent.ACTION_UP, at[0], at[1]);
		assertEquals("the second one is chosen when the finger does not move", l.get(1), k.f.e.toString());
		return l;
	}

	/** Shift and the layer of the digits together change nothing to a digit. */
	@Test
	public void aDigitHasNoCapital() throws Exception {
		board("board-thumb-fr", NARROW);
		after("");
		v.shift = 1;
		v.alt = 1;
		drawn();
		Board.Key q = find("e");
		String sign = layout().at(layout().big.side(q, 0), 2);
		assertNotNull(sign);
		slide(q, 0, 1.5f, false);
		assertEquals(sign, k.f.e.toString());
	}

	/** A screen reader names what a key gives on the layer in use. */
	@Test
	public void namesFollowTheLayer() throws Exception {
		board("board-thumb-fr", NARROW);
		v.alt = 1;
		v.shift = 1;
		java.lang.reflect.Method m = KeyboardView.class.getDeclaredMethod("parts");
		m.setAccessible(true);
		List<String> names = new ArrayList<String>();
		for (Object o : (List<?>) m.invoke(v)) names.add(((Spoken.Part) o).name);
		assertTrue("" + names, names.contains("€") && names.contains("0"));
		v.alt = 0;
		names.clear();
		for (Object o : (List<?>) m.invoke(v)) names.add(((Spoken.Part) o).name);
		assertTrue("" + names, names.contains("L majuscule"));
	}

	/** Several moves in one event, as a busy phone sends them, still make a circle. */
	@Test
	public void movesTogetherAreAllRead() throws Exception {
		board("board-thumb-fr", NARROW);
		after("");
		float[] at = middle(find("o"));
		ev(MotionEvent.ACTION_DOWN, at[0], at[1]);
		long t = android.os.SystemClock.uptimeMillis();
		MotionEvent e = MotionEvent.obtain(t, t, MotionEvent.ACTION_MOVE, at[0], at[1], 0);
		for (int i = 1; i <= 12; i++) e.addBatch(
			t + i,
			at[0] + 40 - 40 * (float) Math.cos((i * Math.PI) / 6),
			at[1] + 40 * (float) Math.sin((i * Math.PI) / 6),
			1,
			1,
			0
		);
		v.dispatchTouchEvent(e);
		e.recycle();
		ev(MotionEvent.ACTION_UP, at[0], at[1]);
		assertEquals("O", k.f.e.toString());
	}

	/** Backspace while a letter is still held: the letter comes first. */
	@Test
	public void aKeyThatActsWritesTheHeldLetterFirst() throws Exception {
		board("board-thumb-fr", NARROW);
		after("a");
		float[] one = middle(find("e")),
			two = at(Board.BACK, null);
		long t = android.os.SystemClock.uptimeMillis();
		ev(MotionEvent.ACTION_DOWN, one[0], one[1]);
		MotionEvent.PointerProperties[] who = { new MotionEvent.PointerProperties(), new MotionEvent.PointerProperties() };
		MotionEvent.PointerCoords[] where = { new MotionEvent.PointerCoords(), new MotionEvent.PointerCoords() };
		who[1].id = 1;
		where[0].x = one[0];
		where[0].y = one[1];
		where[1].x = two[0];
		where[1].y = two[1];
		int down = MotionEvent.ACTION_POINTER_DOWN | (1 << MotionEvent.ACTION_POINTER_INDEX_SHIFT);
		v.dispatchTouchEvent(MotionEvent.obtain(t, t, down, 2, who, where, 0, 0, 1, 1, 0, 0, 0, 0));
		v.stop();
		assertEquals("« e » written, then erased", "a", k.f.e.toString());
	}

	/** A physical keyboard falls back on the usual layout when no other was ever used, its dead keys included. */
	@Test
	public void deadKeysOfThePhysicalLayoutWork() throws Exception {
		board("board-thumb-fr", NARROW);
		Store.prefs(k).edit().putString("last", "board-thumb-fr,,").commit();
		settle();
		after("");
		scan(43);
		scan(31);
		scan(32);
		assertEquals("îe", k.f.e.toString());
		Store.choose(k, "azerty");
		Store.choose(k, "board-thumb-fr");
		settle();
		after("");
		scan(16);
		assertEquals("a", k.f.e.toString());
	}

	private void scan(int scan) {
		android.view.KeyEvent e = new android.view.KeyEvent(0, 0, 0, android.view.KeyEvent.KEYCODE_S, 0, 0, 1, scan);
		assertTrue(k.onKeyDown(android.view.KeyEvent.KEYCODE_S, e));
	}

	/** A suggestion replaces the letters of the keys, and those alone. */
	@Test
	public void aSuggestionTakesTheirPlace() throws Exception {
		board("board-nine", NARROW);
		after("(");
		touches("bon");
		assertEquals("(bon", k.f.e.toString());
		String other = v.tips.get(1).label;
		v.tips.get(1).run();
		assertEquals("(" + other + " ", k.f.e.toString());
	}

	/** Letters no word begins with are kept as they are touched, all in capitals when asked. */
	@Test
	public void unknownLettersStay() throws Exception {
		board("board-nine", NARROW);
		after("");
		v.shift = 2;
		touches("bon");
		assertEquals("BON", k.f.e.toString());
		v.shift = 0;
		after("");
		touches("yyyyy");
		assertEquals("yyyyy", k.f.e.toString());
		tap(Board.BACK, null);
		assertEquals("yyyy", k.f.e.toString());
		after("tab");
		tap(Board.BACK, null);
		assertEquals("a word the keys did not write loses its last letter", "ta", k.f.e.toString());
	}

	@Test
	public void theSettingsOpenTheTraining() throws Exception {
		Store.choose(RuntimeEnvironment.getApplication(), "board-thumb-fr");
		Reglages app = page();
		app.show(Reglages.LAYOUTS);
		ShadowLooper.idleMainLooper();
		View link = row(app.findViewById(android.R.id.content), "Apprendre les gestes");
		assertNotNull(link);
		link.performClick();
		assertEquals(
			Practice.class.getName(),
			Shadows.shadowOf(app).getNextStartedActivity().getComponent().getClassName()
		);
	}

	/** The row that holds this text. */
	private static View row(View v, String text) {
		if (v instanceof android.view.ViewGroup) for (int i = 0; i < ((android.view.ViewGroup) v).getChildCount(); i++) {
			View found = row(((android.view.ViewGroup) v).getChildAt(i), text);
			if (found != null) return found.hasOnClickListeners() ? found : v;
		}
		return v instanceof android.widget.TextView && ((android.widget.TextView) v).getText().toString().equals(text)
			? v
			: null;
	}

	@Test
	public void theDrawingOfABoardIsADrawable() throws Exception {
		BoardPicture p = new BoardPicture(
			Store.layout(RuntimeEnvironment.getApplication(), "board-wheel").big,
			2,
			android.graphics.Color.WHITE,
			android.graphics.Color.GRAY
		);
		p.setAlpha(255);
		p.setColorFilter(null);
		assertEquals(android.graphics.PixelFormat.TRANSLUCENT, p.getOpacity());
		android.graphics.Bitmap b = android.graphics.Bitmap.createBitmap(
			p.getIntrinsicWidth(),
			p.getIntrinsicHeight(),
			android.graphics.Bitmap.Config.ARGB_8888
		);
		p.draw(new android.graphics.Canvas(b));
		int[] all = new int[b.getWidth() * b.getHeight()];
		b.getPixels(all, 0, b.getWidth(), 0, 0, b.getWidth(), b.getHeight());
		int white = 0;
		for (int x : all) if (x == android.graphics.Color.WHITE) white++;
		assertTrue("the sectors take a good part of it: " + white, white > all.length / 5);
		assertEquals("nothing beside them", 0, all[0]);
	}

	@Test(expected = org.json.JSONException.class)
	public void anUnknownShapeIsRefused() throws Exception {
		new Big(
			new org.json.JSONObject(
				"{\"columns\":1,\"rows\":1,\"row\":60,\"most\":90,\"keys\":[{\"x\":0,\"y\":0,\"w\":1,\"h\":1,\"shape\":\"star\"}]}"
			)
		);
	}
}
