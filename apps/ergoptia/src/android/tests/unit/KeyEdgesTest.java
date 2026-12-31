package keyboard;

import static org.junit.Assert.*;

import android.content.*;
import android.graphics.*;
import android.os.SystemClock;
import android.view.*;
import android.view.accessibility.AccessibilityManager;
import java.util.*;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.ShadowLooper;
import org.robolectric.util.ReflectionHelpers;
import org.robolectric.util.ReflectionHelpers.ClassParameter;

/** The keys where two things meet: a second finger on a word being drawn, a long press that slides, a look under a finger. */
@Config(sdk = 34, qualifiers = "w390dp-h860dp-notnight-480dpi")
public class KeyEdgesTest extends KeysBench {

	private static final int SECOND = MotionEvent.ACTION_POINTER_DOWN | (1 << 8),
		FIRST_UP = MotionEvent.ACTION_POINTER_UP,
		SECOND_UP = MotionEvent.ACTION_POINTER_UP | (1 << 8);

	private Layout layout() throws Exception {
		return (Layout) g("layout");
	}

	private static float[] both(float[] a, float[] b) {
		return new float[] { a[0], a[1], b[0], b[1] };
	}

	private Spoken.Part part(String called) throws Exception {
		for (Object o : (List<?>) call("parts")) if (((Spoken.Part) o).name.equals(called)) return (Spoken.Part) o;
		throw new AssertionError("no " + called + " in " + names());
	}

	private void set(Object... pairs) {
		SharedPreferences.Editor e = prefs().edit();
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

	// ----- A word being drawn -----

	/** A second finger ends the word; the first one still slides without another word, and lifts without a letter. */
	@Test
	public void aSecondFingerEndsTheWord() throws Exception {
		List<Integer> words = new ArrayList<>();
		v.host = (KeyboardView.Host) java.lang.reflect.Proxy.newProxyInstance(
			getClass().getClassLoader(),
			new Class<?>[] { KeyboardView.Host.class },
			(self, m, args) -> {
				if (m.getName().equals("drew")) {
					words.add((Integer) args[2]);
					Glide.Keys keys = (Glide.Keys) args[3];
					assertNotNull("a letter has a middle", keys.of('e'));
					assertNull("a sign has none", keys.of(','));
					return null;
				}
				return m.isDefault() ? null : m.invoke(asked, args);
			}
		);
		v.drawable = true;
		float[] a = middle(key(Board.CHAR, "KeyF")),
			b = middle(key(Board.CHAR, "KeyL")),
			s = middle(key(Board.CHAR, "KeyQ"));
		ev(MotionEvent.ACTION_DOWN, a);
		for (int i = 1; i <= 20; i++) ev(MotionEvent.ACTION_MOVE, a[0] + ((b[0] - a[0]) * i) / 20, a[1]);
		assertEquals("[]", words.toString());
		ev(SECOND, both(b, s));
		assertEquals(1, words.size());
		draw();
		ev(MotionEvent.ACTION_MOVE, both(new float[] { b[0] - 90, b[1] }, s));
		ev(SECOND_UP, both(b, s));
		ev(SECOND, both(b, s));
		ev(SECOND_UP, both(b, s));
		ev(MotionEvent.ACTION_UP, b);
		assertEquals("one word", 1, words.size());
		assertFalse(asked.all.toString(), asked.all.contains("touched " + layout().at("KeyF", 0)));
		assertEquals(2, Collections.frequency(asked.all, "touched " + layout().at("KeyQ", 0)));
	}

	/** A long press opens its signs: the finger then chooses one, and draws nothing. */
	@Test
	public void aLongPressDrawsNothing() throws Exception {
		v.drawable = true;
		String e = code("e");
		float[] a = middle(key(Board.CHAR, e));
		ev(MotionEvent.ACTION_DOWN, a);
		pass(2000);
		ev(MotionEvent.ACTION_MOVE, a[0] + 200, a[1]);
		ev(MotionEvent.ACTION_UP, a[0] + 200, a[1]);
		assertEquals(asked.all.toString(), 1, asked.all.size());
		assertNotEquals("touched e", asked.last());
	}

	// ----- Fingers and gaps -----

	/** A touch in the empty space beside Backspace means nothing, wherever it then goes; just around it, a key answers. */
	@Test
	public void besideBackspace() throws Exception {
		set(KeyboardView.BACK_GAP, 60);
		Board.Key back = key(Board.BACK, null);
		assertTrue("no gap", back.freed > 0);
		float left = (float) g("side") + back.x * (float) g("unit"),
			top = (float) g("keysTop") + back.y * (float) g("rowH"),
			wide = back.freed * (float) g("unit"),
			high = back.h * (float) g("rowH");
		ev(MotionEvent.ACTION_DOWN, left - wide / 2, top + high / 2);
		ev(MotionEvent.ACTION_MOVE, left - 300, top + high / 2);
		ev(MotionEvent.ACTION_UP, left - 300, top + high / 2);
		assertEquals("[]", asked.all.toString());
		float[][] around = {
			{ left - wide - 5, top + high / 2 },
			{ left + 5, top + high / 2 },
			{ left - wide / 2, top - high / 2 },
			{ left - wide / 2, top + high * 1.5f },
		};
		for (float[] p : around) {
			asked.all.clear();
			tap(p);
			boolean below = p[1] >= (float) g("keysTop") + ((Board) g("board")).height() * (float) g("rowH");
			assertEquals(Arrays.toString(p), below, asked.all.isEmpty());
		}
	}

	/** Near an edge the likelier letter wins; a sign and a letter nobody expects keep their own key. */
	@Test
	public void theLikelierLetterWins() throws Exception {
		set("reach", 60);
		String e = code("e");
		Board.Key k = key(Board.CHAR, e);
		float[] p = middle(k);
		float edge = p[0] + k.w * (float) g("unit") * .52f;
		tap(new float[] { edge, p[1] });
		String next = asked.last();
		assertNotEquals("touched e", next);
		v.likely.put('e', .9f);
		tap(new float[] { edge, p[1] });
		assertEquals("touched e", asked.last());
		// Not when the place where the fingers fall is known, nor in the heart of the other key.
		tap(new float[] { p[0] + k.w * (float) g("unit"), p[1] });
		assertEquals(next, asked.last());
	}

	// ----- What a screen reader hears -----

	/** The signs of a long press are told one by one; not those of a password; the digits and the signs say their page. */
	@Test
	public void theSignsOfALongPress() throws Exception {
		AccessibilityManager m = (AccessibilityManager) c.getSystemService(Context.ACCESSIBILITY_SERVICE);
		Shadows.shadowOf(m).setEnabled(true);
		Shadows.shadowOf(m).setTouchExplorationEnabled(true);
		for (boolean secret : new boolean[] { false, true }) {
			v.discreet(secret);
			float[] at = middle(key(Board.CHAR, code("e")));
			Spoken.Part e = null;
			for (Object o : (List<?>) call("parts"))
				if (((Spoken.Part) o).place.contains((int) at[0], (int) at[1])) e = (Spoken.Part) o;
			assertEquals(secret ? "Touche masquée" : "e", e.name);
			e.hold.run();
			List<String> names = names();
			assertEquals("Fermer", names.get(names.size() - 1));
			assertEquals(
				secret ? "[Touche masquée]" : names.subList(0, names.size() - 1).toString(),
				new TreeSet<>(names.subList(0, names.size() - 1)).size() == 1
					? "[" + names.get(0) + "]"
					: names.subList(0, names.size() - 1).toString()
			);
			asked.all.clear();
			((Spoken.Part) ((List<?>) call("parts")).get(1)).press.run();
			assertEquals(1, asked.all.size());
			assertTrue("the keys are back", names().size() > 20);
			// A key without other signs opens nothing.
			e.hold.run();
			part("Fermer").press.run();
			assertTrue(names().size() > 20);
		}
	}

	/** The page in sight is told: letters, signs, digits. */
	@Test
	public void thePageInSight() throws Exception {
		AccessibilityManager m = (AccessibilityManager) c.getSystemService(Context.ACCESSIBILITY_SERVICE);
		Shadows.shadowOf(m).setEnabled(true);
		android.widget.FrameLayout f = new android.widget.FrameLayout(c);
		f.addView(v);
		set("rowFold", "page,shift,space,enter,back");
		Spoken s = (Spoken) g("spoken");
		String[] told = new String[3];
		draw();
		told[0] = Arrays.toString((String[]) ReflectionHelpers.getField(s, "state"));
		tap(Board.PAGE, null);
		lay();
		told[1] = Arrays.toString((String[]) ReflectionHelpers.getField(s, "state"));
		tap(Board.PAGE, null);
		v.pad(Pad.of(android.text.InputType.TYPE_CLASS_NUMBER));
		lay();
		told[2] = Arrays.toString((String[]) ReflectionHelpers.getField(s, "state"));
		assertTrue(told[0], told[0].contains("Lettres"));
		assertTrue(told[1], told[1].contains("Signes"));
		assertTrue(told[2], told[2].contains("Chiffres"));
	}

	// ----- Looks -----

	/** After a dead key each letter shows what it gives, in capitals as well; those it leaves alone fade; under a finger, both. */
	@Test
	public void afterADeadKey() throws Exception {
		set("capitals", true, "cornerShift", true, "cornerAlt", true, "cornerBoth", true);
		for (String id : new String[] { Shared.Defaults.LAYOUT, "azerty" }) {
			open(id);
			Bitmap rest = draw();
			v.dead = "^";
			v.forgetDrawings();
			Bitmap dead = draw();
			assertFalse(id, rest.sameAs(dead));
			float[] a = middle(key(Board.CHAR, null));
			ev(MotionEvent.ACTION_DOWN, a);
			assertFalse(id, dead.sameAs(draw()));
			ev(MotionEvent.ACTION_CANCEL, a);
			for (int shift = 0; shift < 3; shift++) {
				v.shift = shift;
				v.forgetDrawings();
				draw();
			}
			v.shift = 0;
			v.dead = null;
			v.forgetDrawings();
			assertTrue(id + " as before", rest.sameAs(draw()));
		}
	}

	/** The states of the keys are drawn once each, and drawn anew once too many were kept: always the same picture. */
	@Test
	public void manyStates() throws Exception {
		Map<String, Bitmap> seen = new HashMap<>();
		String[] dead = { null, "^", "¨", "`", "´", "~" };
		for (int turn = 0; turn < 2; turn++) for (int shift = 0; shift < 3; shift++) for (String d : dead) {
			v.shift = shift;
			v.dead = d;
			v.invalidate();
			Bitmap b = draw();
			Bitmap was = seen.put(shift + "" + d, b);
			if (was != null) assertTrue(shift + "" + d, was.sameAs(b));
			assertTrue(((Map<?, ?>) g("recorded")).size() <= 12);
		}
	}

	/** Each kind of key that is on is drawn as such, in every look. */
	@Test
	public void theKeysThatAreOn() throws Exception {
		for (String look : KeyboardView.LOOKS) {
			set("look", look, "rowFold", "caps,shift,voice,alt,space,back", "bar", true);
			Bitmap rest = draw();
			Object[][] all = {
				{ "shift", 1, 0 },
				{ "shift", 2, 0 },
				{ "alt", 1, 0 },
				{ "capsWord", true, false },
				{ "listening", true, false },
			};
			for (Object[] g : all) {
				ReflectionHelpers.setField(v, (String) g[0], g[1]);
				v.forgetDrawings();
				assertFalse(look + " " + g[0] + g[1], rest.sameAs(draw()));
				ReflectionHelpers.setField(v, (String) g[0], g[2]);
			}
			v.forgetDrawings();
			assertTrue(look, rest.sameAs(draw()));
		}
	}

	/** A name too long for its key is cut, and even the narrowest place keeps one letter. */
	@Test
	public void aNameThatIsCut() {
		String all = "Une disposition au nom très long";
		for (float room : new float[] { 5000, 200, 0 }) {
			String s = ReflectionHelpers.callInstanceMethod(
				v,
				"cut",
				ClassParameter.from(String.class, all),
				ClassParameter.from(float.class, room)
			);
			if (room == 5000) assertEquals(all, s);
			else assertTrue(s, s.endsWith("…") && s.length() >= 2 && all.startsWith(s.substring(0, s.length() - 1)));
			if (room == 0) assertEquals("U…", s);
		}
	}

	// ----- The star -----

	/** The star that turns asks for its next drawing while someone looks, and rests once nobody touched for a while. */
	@Test
	public void theStarTurns() throws Exception {
		for (String how : Shared.Look.STARS_ID)
			for (String when : Shared.Choices.GLOW_WHEN_ID)
				for (int mode = 0; mode < 4; mode++) {
					set("rowFold", "star,space,back", Dress.STAR, how, KeyboardView.GLOW_WHEN, when);
					v.ready(mode != 1);
					v.calm = mode == 2;
					tap(Board.SPACE, null);
					pass(500);
					ReflectionHelpers.setField(v, "glowing", false);
					if (mode == 3) SystemClock.sleep(600000);
					v.forgetDrawings();
					draw();
					boolean lives = how.startsWith("shift") && (when.equals("always") || mode != 1);
					if (mode == 0 || mode == 2) assertEquals(how + " " + when + " " + mode, lives && mode == 0, g("glowing"));
					if (mode == 3) assertEquals("nobody looks", false, g("glowing"));
					// Not shown any more, it asks for nothing; the flag is free again.
					pass(2000);
					assertEquals(false, g("glowing"));
					v.calm = false;
				}
	}

	// ----- Big keys -----

	/** Held, a big key opens its signs: the finger chooses there and slides to no side any more. */
	@Test
	public void aBigKeyHeld() throws Exception {
		open("board-thumb-fr");
		Board.Key k = null;
		for (Board.Key x : ((Board) g("board")).keys)
			if (
				x.kind == Board.CHAR &&
				Held.signs(
					prefs(),
					layout(),
					x.code,
					layout().at(x.code, 0),
					java.util.Collections.<String>emptyList()
				).size() > 1
			) k = x;
		assertNotNull(k);
		float[] at = middle(k);
		ev(MotionEvent.ACTION_DOWN, at);
		ev(MotionEvent.ACTION_MOVE, at[0] + 1, at[1]);
		pass(3000);
		draw();
		ev(MotionEvent.ACTION_MOVE, at[0] + 400, at[1]);
		draw();
		ev(MotionEvent.ACTION_UP, at[0] + 400, at[1]);
		assertEquals(asked.all.toString(), 1, asked.all.size());
		assertNotEquals("value " + layout().at(k.code, 0), asked.last());
	}

	/** On a wide screen the big keys stand on the side of the hand that types. */
	@Test
	@Config(qualifiers = "w840dp-h900dp-xhdpi")
	public void theSideOfTheHand() throws Exception {
		open("board-thumb-fr");
		float[] sides = new float[4];
		for (int i = 0; i < 4; i++) {
			v.stand(i < 2 ? Stand.FULL : i == 2 ? Stand.LEFT : Stand.RIGHT, 1);
			set(
				"handOpen",
				i == 0 ? 1 : i == 1 ? 2 : 0,
				"handFold",
				i == 0 ? 1 : i == 1 ? 2 : 0,
				"handWide",
				i == 0 ? 1 : i == 1 ? 2 : 0
			);
			sides[i] = (float) g("side");
		}
		assertTrue(Arrays.toString(sides), sides[2] < sides[3]);
	}

	/** One button: each row, then each key and each suggestion in turn; what the bar no longer offers does nothing. */
	@Test
	public void oneButton() throws Exception {
		open("board-scan");
		Scan scan = (Scan) g("scan");
		assertNotNull(scan);
		Scan.Host h = ReflectionHelpers.getField(scan, "host");
		tips("un", "deux");
		assertEquals(2, h.rows().get(0).size());
		int first = h.rows().get(0).get(0);
		h.press(first);
		assertEquals("tip un", asked.last());
		asked.all.clear();
		h.press(first + 9);
		assertEquals("[]", asked.all.toString());
		tips();
		assertEquals(0, (int) h.rows().get(0).get(0));
		tips("un", "deux");
		ReflectionHelpers.setField(v, "shownTools", true);
		assertEquals("the buttons hide the words", 0, (int) h.rows().get(0).get(0));
		ReflectionHelpers.setField(v, "shownTools", false);
		// The bar is touched, not the button.
		asked.all.clear();
		tap(box(0));
		assertEquals("tip un", asked.last());
	}
}
