package keyboard;

import static org.junit.Assert.*;

import android.graphics.*;
import android.text.InputType;
import android.view.MotionEvent;
import ergopti.dictionary.KeyNeighbours;
import java.util.*;
import org.junit.*;
import org.robolectric.annotation.*;
import org.robolectric.util.ReflectionHelpers;
import org.robolectric.util.ReflectionHelpers.ClassParameter;

/** The keyboard as each setting, field and layout draws it, and what its keys then tell the words. */
@Config(sdk = 34, qualifiers = "w390dp-h860dp-notnight-480dpi")
public class ViewEdgesTest extends KeysBench {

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

	private Board board() throws Exception {
		return (Board) g("board");
	}

	/** In every layout the words know which letters stand side by side; a dead key or a capital is no other sign of a key. */
	@Test
	public void theNeighboursInEveryLayout() throws Exception {
		int signs = 0;
		for (Store.Item t : Store.items(c)) {
			open(t.id);
			List<KeyNeighbours.Key> all = v.neighbours();
			assertFalse(t.id, all.isEmpty());
			assertSame("asked again, the same list", all, v.neighbours());
			for (KeyNeighbours.Key k : all) {
				String others = ReflectionHelpers.getField(k, "others");
				assertFalse(t.id + " " + others, Layout.isDead(others) || Layout.letter(others));
				if (!others.isEmpty()) signs++;
			}
		}
		assertTrue(signs > 0);
	}

	/** The keys learned anew, or made again, have other neighbours. */
	@Test
	public void theNeighboursAreAskedAgain() throws Exception {
		List<KeyNeighbours.Key> all = v.neighbours();
		ReflectionHelpers.setField(v, "nearAims", ReflectionHelpers.<Integer>getField(v, "nearAims") + 1);
		assertNotSame(all, v.neighbours());
		all = v.neighbours();
		v.rebuild();
		assertNotSame(all, v.neighbours());
	}

	/** Where the bar is: over the keys, under them, or nowhere. A touch there is no key, and elsewhere is none of its own. */
	@Test
	public void whereTheBarIs() throws Exception {
		for (String how : new String[] { "over", "under", "none" }) {
			set("bar", !how.equals("none"), KeyboardView.BAR_BELOW, how.equals("under"));
			draw();
			float top = (float) g("barTop"),
				high = (float) g("bar");
			float[] e = middle(key(Board.CHAR, code("e")));
			float[][] all = { { e[0], top + high / 2 }, e, { e[0], v.getHeight() - 1 }, { e[0], 1 } };
			for (float[] p : all) {
				boolean on = high > 0 && p[1] >= top && p[1] < top + high;
				assertEquals(
					how + p[1],
					on,
					ReflectionHelpers.callInstanceMethod(v, "onBar", ClassParameter.from(float.class, p[1]))
				);
			}
			asked.all.clear();
			tap(e);
			assertEquals(how, "[touched e]", asked.all.toString());
		}
	}

	/** On an open phone the digits stand where the user wants them, whatever the hand that types. */
	@Test
	@Config(qualifiers = "w840dp-h900dp-xhdpi")
	public void theDigitsOnAnOpenPhone() throws Exception {
		Pad.Kind kind = Pad.of(InputType.TYPE_CLASS_NUMBER);
		Set<Float> sides = new HashSet<>();
		for (String place : Pad.PLACES)
			for (int width : new int[] { 50, 100 }) {
				set(Pad.PLACE, place, Pad.WIDTH, width);
				v.pad(kind);
				lay();
				draw();
				if (width == 50) assertTrue(place, sides.add((float) g("side")));
				asked.all.clear();
				tap(middle(key(Board.TEXT, "5")));
				assertEquals(1, asked.all.size());
			}
	}

	/** A preview of the settings: neither words, nor « quiet », nor one button; a tap tells the key. */
	@Test
	public void thePreviews() throws Exception {
		for (String id : new String[] { Store.LAYOUT, "board-scan" }) {
			v = new KeyboardView(c, asked);
			v.preview(Mode.NARROW);
			v.setLayout(Store.layout(c, id));
			lay();
			tips("un", "deux");
			anew();
			assertNull("nothing moves by itself", g("scan"));
			assertTrue("no arrow for words nobody can take", ((RectF) g("moreBox")).isEmpty());
			assertTrue(((RectF) g("quietBox")).isEmpty());
			ReflectionHelpers.setField(
				ReflectionHelpers.getField(ReflectionHelpers.getField(v, "aims"), "place"),
				"touches",
				100000
			);
			asked.all.clear();
			Board.Key k = key(Board.CHAR, null);
			tap(middle(k));
			assertEquals("[edit " + k.code + "]", asked.all.toString());
		}
	}

	/** The words of the bar stay beside its buttons, or not; the GIF comes near with room, and leaves while one writes. */
	@Test
	@Config(qualifiers = "w840dp-h900dp-xhdpi")
	public void theButtonsBesideTheWords() throws Exception {
		for (int i = 0; i < 64; i++) {
			set(
				"bar",
				true,
				"barStay",
				(i & 1) != 0,
				"gifs",
				(i & 2) != 0,
				"gif",
				(i & 2) != 0,
				KeyboardView.QUIET,
				(i & 4) != 0
			);
			v.writing = (i & 8) != 0;
			v.discreet((i & 16) != 0);
			v.signs = (i & 32) != 0;
			for (String place : new String[] { Stand.FULL, Stand.LEFT }) {
				v.stand(place, 1);
				lay();
				tips("un", "deux");
				v.forgetDrawings();
				draw();
				assertFalse(
					"" + i,
					ReflectionHelpers.<List<?>>getField(v, "tipBoxes").isEmpty() &&
						ReflectionHelpers.<List<?>>getField(v, "toolBoxes").isEmpty()
				);
				if (v.writing) assertTrue("" + i, ((RectF) g("gifBox")).isEmpty());
				if ((i & 4) == 0 || v.discreet) assertTrue("" + i, ((RectF) g("quietBox")).isEmpty());
				// No two of what the bar shows lie one over the other.
				List<RectF> all = new ArrayList<>(ReflectionHelpers.<List<RectF>>getField(v, "tipBoxes"));
				all.addAll(ReflectionHelpers.<List<RectF>>getField(v, "toolBoxes"));
				for (String box : new String[] {
					"moreBox",
					"gifBox",
					"quietBox",
					"emojiBox",
					"worldBox",
					"gearBox",
					"nameBox",
				})
					if (!((RectF) g(box)).isEmpty()) all.add((RectF) g(box));
				for (int a = 0; a < all.size(); a++) for (int b = 0; b < a; b++) assertFalse(
					i + place + a + b,
					all.get(a).left + 1 < all.get(b).right &&
						all.get(b).left + 1 < all.get(a).right &&
						all.get(a).top + 1 < all.get(b).bottom &&
						all.get(b).top + 1 < all.get(a).bottom &&
						!all.get(a).equals(all.get(b))
				);
			}
		}
	}

	/** A key without letters under a finger, in the look that draws none of them. */
	@Test
	public void theOtherKeysInEachLook() throws Exception {
		for (String style : Dress.STYLES)
			for (String look : KeyboardView.LOOKS) {
				set("look", look, "style", style, "rowFold", "shift,page,space,back,enter");
				for (int kind : new int[] { Board.PAGE, Board.SPACE }) {
					Bitmap rest = anew();
					float[] at = middle(key(kind, null));
					ev(MotionEvent.ACTION_DOWN, at);
					assertFalse(style + look + kind, rest.sameAs(draw()));
					ev(MotionEvent.ACTION_CANCEL, at);
					assertTrue(style + look + kind, rest.sameAs(anew()));
				}
			}
	}

	/** A dead key that waits is lit on its own key, among those it changes and those it leaves alone; under a finger too. */
	@Test
	public void theDeadKeyThatWaits() throws Exception {
		set("bubble", true);
		int lit = 0;
		for (Store.Item t : Store.items(c)) {
			if (lit > 6) break;
			open(t.id);
			for (int alt = 0; alt < 2; alt++) for (Board.Key k : board().keys) {
				String s = k.kind == Board.CHAR ? layout().at(k.code, 2 * alt) : null;
				if (!Layout.isDead(s)) continue;
				ReflectionHelpers.setField(v, "alt", alt);
				Bitmap rest = anew();
				v.dead = s.substring(1);
				assertFalse(t.id + s, rest.sameAs(anew()));
				for (String at : new String[] { k.code, code0() }) {
					ev(MotionEvent.ACTION_DOWN, middle(key(Board.CHAR, at)));
					draw();
					ev(MotionEvent.ACTION_CANCEL, middle(key(Board.CHAR, at)));
				}
				v.dead = null;
				lit++;
			}
			ReflectionHelpers.setField(v, "alt", 0);
		}
		assertTrue("" + lit, lit > 0);
	}

	private String code0() throws Exception {
		for (Board.Key k : board().keys) if (k.kind == Board.CHAR && Layout.letter(layout().at(k.code, 0))) return k.code;
		throw new AssertionError();
	}

	/** Around the circle, on each layer: the letter that would be written now, a capital when it would be one; the loop to learn. */
	@Test
	public void theLoopUnderTheFinger() throws Exception {
		open("board-loops");
		Board.Key k = null;
		for (Board.Key x : board().keys) if (x.kind == Board.CHAR && Loops.draws(layout().at(x.code, 0))) k = x;
		float[] m = middle(k);
		for (boolean capitals : new boolean[] { true, false })
			for (int level = 0; level < 4; level++) {
				set("capitals", capitals);
				v.shift = level & 1;
				ReflectionHelpers.setField(v, "alt", level >> 1);
				Bitmap rest = anew();
				v.ask("s");
				Bitmap learn = anew();
				assertEquals(capitals + "" + level, level < 2, !rest.sameAs(learn));
				v.ask(null);
				ev(MotionEvent.ACTION_DOWN, m);
				for (int i = 1; i <= 10; i++) {
					ev(
						MotionEvent.ACTION_MOVE,
						m[0] + (float) (300 * Math.sin((i * Math.PI) / 8)),
						m[1] - (float) (300 * Math.cos((i * Math.PI) / 8))
					);
					Bitmap now = draw();
					if (level == 0) assertFalse(rest.sameAs(now));
					ReflectionHelpers.setField(v, "alt", 1);
					draw();
					ReflectionHelpers.setField(v, "alt", level >> 1);
				}
				ev(MotionEvent.ACTION_CANCEL, m);
			}
	}

	/** A letter near its neighbour, on a layout whose key writes two signs or none there. */
	@Test
	public void theEdgeOfAKeyInEveryLayout() throws Exception {
		set("reach", 60);
		for (Store.Item t : Store.items(c)) {
			open(t.id);
			v.drawable = true;
			v.likely.put('e', .9f);
			List<Board.Key> all = new ArrayList<>();
			for (Board.Key k : board().keys) if (k.kind == Board.CHAR) all.add(k);
			for (int alt = 0; alt < 2; alt++) for (int i = 0; i < all.size(); i += 7) {
				float[] p = middle(all.get(i));
				float edge = p[0] + all.get(i).w * (float) g("unit") * .45f;
				ReflectionHelpers.setField(v, "alt", alt);
				asked.all.clear();
				tap(new float[] { edge, p[1] });
				assertTrue(t.id + asked.all, asked.all.size() <= 2 && !asked.all.toString().contains("null"));
				ReflectionHelpers.setField(v, "sym", false);
			}
			ReflectionHelpers.setField(v, "alt", 0);
			v.dead = null;
			if (layout().big != null) continue;
			float[] a = middle(all.get(all.size() / 2)),
				s = middle(key(Board.SPACE, null));
			ev(MotionEvent.ACTION_DOWN, a);
			for (int i = 1; i <= 9; i++) ev(MotionEvent.ACTION_MOVE, a[0] + (i * (s[0] - a[0])) / 9, a[1] - 5);
			ev(MotionEvent.ACTION_UP, s[0], a[1] - 5);
			ev(MotionEvent.ACTION_DOWN, s);
			ev(MotionEvent.ACTION_CANCEL, s);
		}
	}
}
