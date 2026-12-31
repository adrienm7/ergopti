package keyboard;

import static org.junit.Assert.*;

import android.graphics.Bitmap;
import android.text.InputType;
import android.view.*;
import android.widget.FrameLayout;
import java.util.*;
import org.junit.*;
import org.robolectric.Robolectric;
import org.robolectric.annotation.*;
import org.robolectric.util.ReflectionHelpers;

/** What the keys do when the text, the field or the hand changes at the wrong moment, and what they then show. */
@Config(sdk = 34, qualifiers = "w390dp-h860dp-notnight-480dpi")
public class KeyTurnsTest extends KeysBench {

	private static final int SECOND = MotionEvent.ACTION_POINTER_DOWN | (1 << 8),
		SECOND_UP = MotionEvent.ACTION_POINTER_UP | (1 << 8);

	private Layout layout() throws Exception {
		return (Layout) g("layout");
	}

	private void set(Object... pairs) {
		android.content.SharedPreferences.Editor e = prefs().edit();
		for (int i = 0; i < pairs.length; i += 2) {
			String key = (String) pairs[i];
			Object x = pairs[i + 1];
			if (x instanceof Boolean) e.putBoolean(key, (Boolean) x);
			else if (x instanceof Integer) e.putInt(key, (Integer) x);
			else e.putString(key, (String) x);
		}
		e.commit();
		lay();
	}

	private Bitmap anew() {
		v.forgetDrawings();
		return draw();
	}

	private Spoken.Part over(float[] at) throws Exception {
		Spoken.Part found = null;
		for (Object o : (List<?>) call("parts"))
			if (((Spoken.Part) o).place.contains((int) at[0], (int) at[1])) found = (Spoken.Part) o;
		assertNotNull(names().toString(), found);
		return found;
	}

	private static float[] both(float[] a, float[] b) {
		return new float[] { a[0], a[1], b[0], b[1] };
	}

	/** The third layer's key takes a sign or a text; a choice nobody knows, from another version, leaves it bare. */
	@Test
	public void theKeyOfTheThirdLayer() throws Exception {
		Set<String> seen = new HashSet<>();
		for (String third : new String[] { "signs", "hash", "Fn", "from another version" }) {
			set("rowFold", "alt,shift,space,enter", "third", third);
			ReflectionHelpers.setField(v, "third", third);
			Bitmap b = anew();
			int[] all = new int[b.getWidth() * b.getHeight()];
			b.getPixels(all, 0, b.getWidth(), 0, 0, b.getWidth(), b.getHeight());
			assertTrue(third, seen.add("" + Arrays.hashCode(all)));
			tap(Board.ALT, null);
			assertEquals(third, 1, g("alt"));
			tap(Board.ALT, null);
			ReflectionHelpers.setField(v, "alt", 0);
		}
	}

	/** Signs asked by a screen reader once the layer has changed: a key that has none left opens nothing. */
	@Test
	public void theLayerChangedBeforeTheSigns() throws Exception {
		Spoken.Part e = over(middle(key(Board.CHAR, code("e"))));
		assertNotNull(e.hold);
		// Its signs are taken away in the settings while the reader stays on the key.
		Held.choose(prefs(), layout().id, code("e"), "");
		e.hold.run();
		assertNull("nothing to choose", call("chosen"));
		for (Board.Key k : ((Board) g("board")).keys) {
			if (k.kind != Board.CHAR) continue;
			Spoken.Part p = over(middle(k));
			if (p.hold == null) continue;
			for (int alt = 0; alt < 3; alt++) for (int shift = 0; shift < 3; shift++) {
				v.shift = shift;
				ReflectionHelpers.setField(v, "alt", alt);
				boolean some =
					(
						(Set<?>) ReflectionHelpers.callInstanceMethod(
							v,
							"held",
							ReflectionHelpers.ClassParameter.from(Board.Key.class, k)
						)
					).size() > 1;
				p.hold.run();
				assertEquals(k.code + alt + shift, some, call("chosen") != null);
				ReflectionHelpers.<Map<Integer, ?>>getField(v, "fingers").clear();
			}
			v.shift = 0;
			ReflectionHelpers.setField(v, "alt", 0);
		}
	}

	/** Enter says what it does in this field; on a layer, that the layer is on. A key given another action says it. */
	@Test
	public void whatTheKeysSay() throws Exception {
		set(
			"rowFold",
			"shift,alt,space,back,enter",
			Layers.key(Layers.SHIFT, "back"),
			"delete",
			Layers.key(Layers.ALT, "enter"),
			"tab",
			Layers.LOCKED,
			true
		);
		float[] enter = middle(key(Board.ENTER, null)),
			back = middle(key(Board.BACK, null));
		String usual = over(enter).name;
		assertNotEquals("", usual);
		String erase = over(back).name;
		v.shift = 2;
		assertNotEquals("what it does on this layer", erase, over(back).name);
		assertNotEquals("the usual action of this layer", usual, over(enter).name);
		over(back).press.run();
		assertNotEquals("[]", asked.all.toString());
		assertNotEquals("back", asked.all.get(0));
		v.shift = 0;
		ReflectionHelpers.setField(v, "alt", 2);
		assertNotEquals(usual, over(enter).name);
	}

	/** A layer held by one finger while another presses a key that acts there: the held layer counts it. */
	@Test
	public void anActionOnAHeldLayer() throws Exception {
		for (String action : new String[] { "delete", "enter", "home" }) {
			set("rowFold", "shift,alt,space,back,enter", Layers.key(Layers.SHIFT, "back"), action);
			v.shift = 0;
			float[] s = middle(key(Board.SHIFT, null)),
				b = middle(key(Board.BACK, null)),
				a = middle(key(Board.CHAR, code("e")));
			ev(MotionEvent.ACTION_DOWN, s);
			pass(1000);
			asked.all.clear();
			ev(SECOND, both(s, b));
			ev(SECOND_UP, both(s, b));
			assertFalse(action, asked.all.isEmpty());
			ev(SECOND, both(s, a));
			ev(SECOND_UP, both(s, a));
			ev(MotionEvent.ACTION_UP, s);
			assertEquals(action + " the layer leaves with its finger", 0, v.shift);
		}
	}

	/** A pad of digits narrowed for one hand keeps the same places as the wide one. */
	@Test
	public void theDigitsForOneHand() throws Exception {
		set("handFold", 1, "sizeFold", 70, "hand", 1, "size", 70);
		for (Pad.Kind kind : new Pad.Kind[] { null, Pad.of(InputType.TYPE_CLASS_NUMBER), null }) {
			v.pad(kind);
			lay();
			assertEquals(kind != null, call("padded"));
			assertNotNull(draw());
			asked.all.clear();
			tap(middle(kind == null ? key(Board.CHAR, code("e")) : key(Board.TEXT, "5")));
			assertEquals(1, asked.all.size());
			assertTrue(asked.last(), asked.last().endsWith(kind == null ? " e" : " 5"));
		}
	}

	/** See-through keys do not swell: there is nothing to shade. */
	@Test
	public void seeThroughKeys() throws Exception {
		set("look", "swell", "back", "photo", "solid", 100);
		Bitmap full = anew();
		set("solid", 20);
		assertFalse(full.sameAs(anew()));
		set("solid", 100);
		assertTrue(full.sameAs(anew()));
	}

	/** The picture that is carried to another place neither moves nor glows by itself. */
	@Test
	public void aCarriedKeyboard() throws Exception {
		set(
			"rowFold",
			"star,space,back",
			Dress.STAR,
			"shift",
			KeyboardView.GLOW_WHEN,
			"always",
			Motion.MOTION,
			Motion.MOTIONS[1]
		);
		for (boolean carried : new boolean[] { false, true }) {
			pass(3000);
			v.carried = carried;
			ReflectionHelpers.setField(v, "glowing", false);
			tap(Board.CHAR, code("e"));
			draw();
			assertEquals(!carried, g("glowing"));
		}
	}

	/** On the screen the star asks to be drawn again; off it, it does not. */
	@Test
	public void theStarOnTheScreen() throws Exception {
		android.app.Activity a = Robolectric.buildActivity(android.app.Activity.class).setup().get();
		FrameLayout f = new FrameLayout(a);
		a.setContentView(f);
		f.addView(v, 1170, 900);
		Runnable glow = (Runnable) g("glow");
		for (int how : new int[] { View.VISIBLE, View.GONE }) {
			v.setVisibility(how);
			pass(100);
			assertEquals(how == View.VISIBLE, v.isShown());
			ReflectionHelpers.setField(v, "glowing", true);
			org.robolectric.shadows.ShadowView s = org.robolectric.Shadows.shadowOf(v);
			s.clearWasInvalidated();
			glow.run();
			assertEquals(false, g("glowing"));
			assertEquals("asks for a drawing", how == View.VISIBLE, s.wasInvalidated());
		}
	}

	/** Above a letter, what it gives after a dead key; nothing in a password, nor once the letter is written. */
	@Test
	public void theBubble() throws Exception {
		set("bubble", true);
		Board.Key k = key(Board.CHAR, code("e"));
		float[] at = middle(k);
		Map<String, Bitmap> seen = new HashMap<>();
		for (String how : new String[] { "plain", "dead", "alone", "secret", "off" }) {
			v.dead = how.equals("dead") ? "^" : how.equals("alone") ? "none of them" : null;
			v.discreet(how.equals("secret"));
			if (how.equals("off")) set("bubble", false);
			v.forgetDrawings();
			ev(MotionEvent.ACTION_DOWN, at);
			seen.put(how, draw());
			ev(MotionEvent.ACTION_CANCEL, at);
		}
		assertFalse(seen.get("plain").sameAs(seen.get("dead")));
		assertFalse(seen.get("plain").sameAs(seen.get("off")));
		assertTrue(
			"a password shows no letter",
			seen.get("secret").sameAs(seen.get("off")) || !seen.get("secret").sameAs(seen.get("plain"))
		);
	}

	/** A bare star is a key again under a finger. */
	@Test
	public void aStarUnderAFinger() throws Exception {
		for (String how : Shared.Look.STARS_ID) {
			set("rowFold", "star,space,back", Dress.STAR, how, KeyboardView.GLOW_WHEN, Shared.Choices.GLOW_WHEN_ID[0]);
			Bitmap rest = anew();
			float[] at = middle(key(Board.STAR, null));
			ev(MotionEvent.ACTION_DOWN, at);
			assertFalse(how, rest.sameAs(draw()));
			ev(MotionEvent.ACTION_CANCEL, at);
			assertTrue(how, rest.sameAs(anew()));
		}
	}

	/** The words of the bar: what Space writes says so, and wears its key by day and by night. */
	@Test
	public void theWordSpaceWrites() throws Exception {
		Set<Integer> seen = new HashSet<>();
		for (String key : Shared.Choices.TIP_KEY_ID)
			for (String theme : new String[] { "light", "dark" }) {
				set(KeyboardView.TIP_KEY, key, "theme", theme);
				v.colors = Palette.of(c, theme);
				Tip sure = tip("maison"),
					other = tip("maisons");
				sure.sure = true;
				v.tips = Arrays.asList(sure, other);
				Bitmap b = anew();
				int[] all = new int[b.getWidth() * 100];
				b.getPixels(all, 0, b.getWidth(), 0, 0, b.getWidth(), 100);
				assertTrue(key + theme, seen.add(Arrays.hashCode(all)));
				assertTrue(names().toString(), names().contains("Correction, avec Espace : maison"));
				assertTrue(names().toString(), names().contains("Suggestion : maisons"));
			}
	}

	/** The arrow of the bar shows the buttons, then the words again. */
	@Test
	public void theArrowOfTheBar() throws Exception {
		set("barMore", true, "bar", true);
		tips("un", "deux");
		for (int i = 0; i < 4; i++) {
			android.graphics.RectF more = (android.graphics.RectF) g("moreBox");
			assertFalse(more.isEmpty());
			tap(new float[] { more.centerX(), more.centerY() });
			assertEquals(i % 2 == 0, g("shownTools"));
			draw();
		}
		assertEquals("[]", asked.all.toString());
	}

	/** Two fingers that land together are a gesture only while both are still where they landed. */
	@Test
	public void twoFingersAreNoGesture() throws Exception {
		set("swipe", true);
		android.content.SharedPreferences.Editor e = prefs().edit();
		for (String key : gestures()) e.putString(key, "enter");
		e.commit();
		float[] a = middle(key(Board.CHAR, code("e"))),
			b = middle(key(Board.CHAR, code("t"))),
			sp = middle(key(Board.SPACE, null)),
			back = middle(key(Board.BACK, null));
		for (String how : new String[] { "together", "late", "slid", "glided", "on backspace" }) {
			asked.all.clear();
			float[] first = how.equals("glided") ? sp : how.equals("on backspace") ? back : a;
			ev(MotionEvent.ACTION_DOWN, first);
			if (how.equals("late")) pass(150);
			if (how.equals("slid")) ev(MotionEvent.ACTION_MOVE, a[0], a[1] - (float) g("rowH") * .7f);
			if (how.equals("glided")) ev(MotionEvent.ACTION_MOVE, sp[0] - 200, sp[1]);
			ev(SECOND, both(first, b));
			assertEquals(how, how.equals("together"), !((Collection<?>) g("group")).isEmpty());
			ev(SECOND_UP, both(first, b));
			ev(MotionEvent.ACTION_UP, first);
			assertFalse(how, asked.all.isEmpty());
		}
	}

	/** Without any gesture, two fingers are two keys, written at once. */
	@Test
	public void noGestureAtAll() throws Exception {
		android.content.SharedPreferences.Editor e = prefs().edit();
		for (int n = 2; n <= Gestes.MOST; n++) for (String m : Gestes.MOVES) e.putString(Gestes.key(n, m), Gestes.NONE);
		e.commit();
		float[] a = middle(key(Board.CHAR, code("e"))),
			b = middle(key(Board.CHAR, code("t")));
		ev(MotionEvent.ACTION_DOWN, a);
		ev(SECOND, both(a, b));
		assertEquals("[touched e]", asked.all.toString());
		ev(SECOND_UP, both(a, b));
		ev(MotionEvent.ACTION_UP, a);
		assertEquals("[touched e, touched t]", asked.all.toString());
	}

	/** The letters around a big key are places of their own for a screen reader; in a password none is named. */
	@Test
	public void theSidesOfABigKeyInAPassword() throws Exception {
		android.view.accessibility.AccessibilityManager m =
			(android.view.accessibility.AccessibilityManager) c.getSystemService(
				android.content.Context.ACCESSIBILITY_SERVICE
			);
		org.robolectric.Shadows.shadowOf(m).setEnabled(true);
		org.robolectric.Shadows.shadowOf(m).setTouchExplorationEnabled(true);
		open("board-thumb-fr");
		int named = 0;
		for (boolean secret : new boolean[] { false, true }) {
			v.discreet(secret);
			List<String> all = names();
			int hidden = Collections.frequency(all, "Touche masquée");
			if (secret) assertTrue(hidden + " of " + named, hidden > 0 && !all.contains("e"));
			else {
				assertEquals(0, hidden);
				assertTrue(all.toString(), all.contains("e"));
				named = all.size();
			}
		}
	}

	/** The star of a hotstring, in the bar, wears what the key wears: its fill, or that of the other keys when it is bare. */
	@Test
	public void theStarInTheBar() throws Exception {
		Set<Integer> seen = new HashSet<>();
		for (String how : new String[] { "blue", "plain", "outline", "style" }) {
			set("look", "bare", Dress.STAR, how, KeyboardView.TIP_KEY, Shared.Choices.TIP_KEY_ID[0], "tipInput", false);
			Tip t = tip("maison");
			t.left = Hotstrings.MAGIC;
			v.tips = Arrays.asList(t);
			Bitmap b = anew();
			int[] all = new int[b.getWidth() * 100];
			b.getPixels(all, 0, b.getWidth(), 0, 0, b.getWidth(), 100);
			seen.add(Arrays.hashCode(all));
		}
		assertTrue("" + seen.size(), seen.size() > 1);
	}

	private List<String> gestures() {
		List<String> all = new ArrayList<>();
		for (String key : new String[] { "2_left", "2_right", "2_up", "2_down", "3_left", "3_right", "3_up", "3_down" })
			all.add("gesture_" + key);
		return all;
	}

	/** A finger that may draw a word does not while a dead key waits, nor beside another finger. */
	@Test
	public void whenNoWordIsDrawn() throws Exception {
		v.drawable = true;
		float[] a = middle(key(Board.CHAR, "KeyF")),
			b = middle(key(Board.CHAR, "KeyL"));
		for (String how : new String[] { "free", "dead", "two" }) {
			v.dead = how.equals("dead") ? "^" : null;
			ev(MotionEvent.ACTION_DOWN, a);
			if (how.equals("two")) {
				pass(200);
				ev(SECOND, both(a, b));
			}
			Object[] traced = new Object[2];
			for (Map.Entry<Integer, ?> f : ReflectionHelpers.<Map<Integer, ?>>getField(v, "fingers").entrySet())
				traced[f.getKey()] = ReflectionHelpers.getField(f.getValue(), "tx");
			assertEquals(how, !how.equals("dead"), traced[0] != null);
			assertNull(how, traced[1]);
			ev(MotionEvent.ACTION_CANCEL, a);
		}
	}

	// ----- Big keys -----

	/** Under a second finger, with its signs open, with a capital or as a sign: each big key shows what it would write. */
	@Test
	public void bigKeysInHand() throws Exception {
		for (String id : new String[] { "board-thumb-fr", "board-honeycomb", "board-loops" })
			for (String look : KeyboardView.LOOKS) {
				open(id);
				set("look", look, "capitals", true);
				Bitmap rest = anew();
				List<Board.Key> keys = new ArrayList<>();
				for (Board.Key k : ((Board) g("board")).keys) if (k.kind == Board.CHAR) keys.add(k);
				float[] a = middle(keys.get(0)),
					b = keys.size() > 1 ? middle(keys.get(1)) : new float[] { a[0] + 20, a[1] };
				ev(MotionEvent.ACTION_DOWN, a);
				ev(MotionEvent.ACTION_MOVE, a[0] + 60, a[1] + 60);
				Bitmap one = draw();
				assertFalse(id + look, rest.sameAs(one));
				ev(SECOND, both(a, b));
				draw();
				ev(MotionEvent.ACTION_CANCEL, a);
				Map<Integer, Bitmap> levels = new HashMap<>();
				for (int alt = 0; alt < 2; alt++) for (int shift = 0; shift < 2; shift++) {
					v.shift = shift;
					ReflectionHelpers.setField(v, "alt", alt);
					Bitmap x = anew();
					for (Bitmap was : levels.values())
						assertFalse(id + look + shift + alt, was.sameAs(x) && !id.equals("board-loops"));
					levels.put(2 * alt + shift, x);
					ev(MotionEvent.ACTION_DOWN, a);
					ev(MotionEvent.ACTION_MOVE, a[0] + 60, a[1] + 60);
					draw();
					ev(MotionEvent.ACTION_CANCEL, a);
				}
				v.shift = 0;
				ReflectionHelpers.setField(v, "alt", 0);
				set("capitals", false);
				anew();
				ev(MotionEvent.ACTION_DOWN, a);
				ev(MotionEvent.ACTION_MOVE, a[0] + 60, a[1] + 60);
				draw();
				ev(MotionEvent.ACTION_CANCEL, a);
				Spoken.Part first = over(a);
				if (first.hold != null) {
					first.hold.run();
					draw();
					assertNotNull(call("chosen"));
				}
			}
	}

	/** The points Android gives in one lot are followed one by one: a fast circle is no line, a fast letter keeps its shape. */
	@Test
	public void aFastFinger() throws Exception {
		for (String id : new String[] { "board-thumb-fr", "board-loops", "board-pen" }) {
			open(id);
			Board.Key k = null;
			for (Board.Key x : ((Board) g("board")).keys)
				if (
					x.kind == Board.CHAR &&
					(k == null || Loops.draws(layout().at(x.code, 0)) || Pen.draws(layout().at(x.code, 0)))
				) k = x;
			float[] m = middle(k);
			String[] wrote = new String[2];
			for (int lot = 0; lot < 2; lot++) {
				asked.all.clear();
				long t = android.os.SystemClock.uptimeMillis();
				ev(MotionEvent.ACTION_DOWN, m);
				MotionEvent e = null;
				for (int i = 1; i <= 24; i++) {
					float x = m[0] + (float) (120 * Math.sin((i * Math.PI) / 12)),
						y = m[1] - (float) (120 * (1 - Math.cos((i * Math.PI) / 12)));
					if (lot == 0) ev(MotionEvent.ACTION_MOVE, x, y);
					else if (e == null) e = MotionEvent.obtain(t, t + i, MotionEvent.ACTION_MOVE, x, y, 0);
					else e.addBatch(t + i, x, y, 1, 1, 0);
				}
				if (e != null) {
					assertEquals(23, e.getHistorySize());
					v.dispatchTouchEvent(e);
				}
				ev(MotionEvent.ACTION_UP, m);
				pass(3000);
				wrote[lot] = asked.all.toString();
			}
			assertNotEquals(id, "[]", wrote[0]);
			assertEquals(id, wrote[0], wrote[1]);
		}
	}

	/** Near an edge, a place that writes nothing or two signs is judged like a sign; the picture of the keys learns nothing. */
	@Test
	public void placesWithoutALetter() throws Exception {
		set("reach", 60);
		v.likely.put('e', .5f);
		for (int alt = 0; alt < 3; alt++) {
			ReflectionHelpers.setField(v, "alt", alt);
			for (Board.Key k : new ArrayList<>(((Board) g("board")).keys)) {
				if (k.kind != Board.CHAR) continue;
				asked.all.clear();
				float[] p = middle(k);
				tap(new float[] { p[0] + k.w * (float) g("unit") * .45f, p[1] });
				ReflectionHelpers.setField(v, "alt", alt);
				assertTrue(k.code + asked.all, asked.all.size() <= 1);
			}
		}
	}

	/** Big keys pressed without a finger or slid where nothing is written: no empty text. */
	@Test
	public void aBigKeyWithoutASign() throws Exception {
		for (String id : new String[] { "board-thumb-fr", "board-nine", "board-honeycomb" })
			for (int alt = 0; alt < 3; alt++) {
				open(id);
				for (Board.Key k : new ArrayList<>(((Board) g("board")).keys)) {
					if (k.kind != Board.CHAR) continue;
					ReflectionHelpers.setField(v, "alt", alt);
					asked.all.clear();
					ReflectionHelpers.callInstanceMethod(v, "press", ReflectionHelpers.ClassParameter.from(Board.Key.class, k));
					ReflectionHelpers.setField(v, "alt", alt);
					tap(middle(k));
					assertFalse(id + k.code + alt + asked.all, asked.all.toString().contains("null"));
				}
			}
	}
}
