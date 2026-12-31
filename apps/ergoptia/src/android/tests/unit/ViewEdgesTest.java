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
		for (String id : new String[] { Shared.Defaults.LAYOUT, "board-scan" }) {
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

	/** The bar of a physical keyboard says which key takes a word; unfolded, the keys are made again. */
	@Test
	public void whatMakesTheBarAndTheKeysAgain() throws Exception {
		tips("un", "deux");
		v.alone("Ctrl");
		lay();
		draw();
		v.alone("Alt");
		lay();
		draw();
		boolean told = false;
		for (Object o : (List<?>) ReflectionHelpers.callInstanceMethod(v, "parts"))
			told |= ((Spoken.Part) o).name.endsWith("Alt1");
		assertTrue("the key it tells of", told);
		v.alone(null);
		lay();
		Board b = board();
		v.onSizeChanged(v.getWidth(), 1, 0, 0);
		assertSame(b, board());
		ReflectionHelpers.setField(v, "unfolded", !((boolean) g("unfolded")));
		v.onSizeChanged(v.getWidth(), 1, 0, 0);
		assertNotSame(b, board());
	}

	/** The GIF needs room for two words beside it; whatever the width, no button lies over another. */
	@Test
	public void theGifInEachWidth() throws Exception {
		set("bar", true, "barStay", false, "gifs", true, "gif", true);
		Set<Boolean> seen = new HashSet<>();
		for (int w = 700; w < 2000; w += 30) {
			v.rebuild();
			v.measure(
				android.view.View.MeasureSpec.makeMeasureSpec(w, android.view.View.MeasureSpec.EXACTLY),
				android.view.View.MeasureSpec.makeMeasureSpec(3000, android.view.View.MeasureSpec.AT_MOST)
			);
			v.layout(0, 0, w, v.getMeasuredHeight());
			tips("un", "deux");
			v.forgetDrawings();
			draw();
			seen.add(((RectF) g("gifBox")).isEmpty());
			assertTrue(((RectF) g("emojiBox")).isEmpty() || !((RectF) g("emojiBox")).intersect((RectF) g("gifBox")));
		}
		assertTrue(seen.toString(), seen.contains(true));
	}

	/** Without words, the globe stands at the end of the tools, on the side of the hand. */
	@Test
	@Config(qualifiers = "w840dp-h900dp-xhdpi")
	public void theGlobeOnEachSide() throws Exception {
		v.signs = true;
		v.tips = new ArrayList<>();
		float[] at = new float[2];
		for (int i = 0; i < 2; i++) {
			set("bar", true);
			v.stand(i == 0 ? Stand.FULL : Stand.LEFT, 1);
			lay();
			v.forgetDrawings();
			draw();
			RectF world = (RectF) g("worldBox");
			assertFalse(world.isEmpty());
			at[i] = world.centerX();
		}
		assertTrue(at[0] + " " + at[1], at[1] < at[0]);
	}

	/** The big keys under each theme and look: the letters around keep a color of their own. */
	@Test
	public void theLettersAroundABigKey() throws Exception {
		Set<Integer> all = new HashSet<>();
		for (String look : KeyboardView.LOOKS)
			for (int back : new int[] { 0xff000000, 0xffffffff }) {
				prefs()
					.edit()
					.putString("look", look)
					.putString("theme", "own")
					.putInt("cBack", back)
					.putInt("cTop", back)
					.putInt("cKey", 0xff888888)
					.putInt("cText", 0xff102030)
					.commit();
				open("board-wheel");
				Bitmap b = anew();
				int[] p = new int[b.getWidth() * b.getHeight()];
				b.getPixels(p, 0, b.getWidth(), 0, 0, b.getWidth(), b.getHeight());
				all.add(Arrays.hashCode(p));
			}
		assertTrue("" + all.size(), all.size() >= KeyboardView.LOOKS.length);
	}

	/** A key that writes nothing on this layer shows no bubble. */
	@Test
	public void theBubbleOfAnEmptyKey() throws Exception {
		set("bubble", true);
		int empty = 0;
		for (Store.Item t : Store.items(c)) {
			if (empty > 3) break;
			open(t.id);
			if (layout().big != null) continue;
			for (Board.Key k : board().keys) {
				if (k.kind != Board.CHAR || layout().at(k.code, 2) != null) continue;
				ReflectionHelpers.setField(v, "alt", 1);
				ev(MotionEvent.ACTION_DOWN, middle(k));
				draw();
				ev(MotionEvent.ACTION_UP, middle(k));
				assertFalse(t.id, asked.all.toString().contains("null"));
				ReflectionHelpers.setField(v, "alt", 0);
				empty++;
				break;
			}
		}
		assertTrue("" + empty, empty > 0);
	}

	/** Two fingers one after the other, on boards that write by touch, by signal or by chord: each lets go of its key. */
	@Test
	public void twoFingersOnEveryBoard() throws Exception {
		for (String id : new String[] {
			"board-thumb-fr",
			"board-morse-one",
			"board-morse-two",
			"board-chords",
			"board-braille",
			"board-nine",
			"board-wheel",
			"board-pen",
			Shared.Defaults.LAYOUT,
		}) {
			open(id);
			List<Board.Key> l = new ArrayList<>();
			for (Board.Key k : board().keys) if (k.kind == Board.CHAR) l.add(k);
			if (l.size() < 2) continue;
			float[] a = middle(l.get(0)),
				b = middle(l.get(1));
			asked.all.clear();
			ev(MotionEvent.ACTION_DOWN, a);
			ev(MotionEvent.ACTION_POINTER_DOWN | (1 << MotionEvent.ACTION_POINTER_INDEX_SHIFT), a[0], a[1], b[0], b[1]);
			ev(MotionEvent.ACTION_POINTER_UP | (1 << MotionEvent.ACTION_POINTER_INDEX_SHIFT), a[0], a[1], b[0], b[1]);
			ev(MotionEvent.ACTION_UP, a);
			pass(3000);
			assertEquals(id, 0, ReflectionHelpers.<Map<?, ?>>getField(v, "fingers").size());
			assertFalse(id, asked.all.isEmpty());
		}
	}

	// ----- The big keys -----

	private Object call(String name, ReflectionHelpers.ClassParameter<?>... with) {
		return ReflectionHelpers.callInstanceMethod(v, name, with);
	}

	private Board.Key first() throws Exception {
		for (Board.Key k : board().keys) if (k.kind == Board.CHAR) return k;
		throw new AssertionError();
	}

	/** Before its layout is read, the keyboard has no board of big keys. */
	@Test
	public void noLayoutYet() {
		KeyboardView x = new KeyboardView(c, v.host);
		assertNull(ReflectionHelpers.getField(x, "layout"));
		assertNull(ReflectionHelpers.callInstanceMethod(x, "big"));
	}

	/** The word engine is told the sign a Shift gives, and never a dead key nor a letter. */
	@Test
	public void theSignOfAShift() throws Exception {
		open(Shared.Defaults.LAYOUT);
		Board.Key k = first();
		String[] row = layout().at(k.code, 0) == null ? new String[4] : layout().rows.get(k.code).clone();
		String[] shifted = { "\u0001^", "A", ";", null };
		String[] told = { "", "", ";", "§" };
		for (int i = 0; i < shifted.length; i++) {
			row[0] = "§";
			row[1] = shifted[i];
			layout().rows.put(k.code, row.clone());
			Object near = null;
			ReflectionHelpers.setField(v, "near", null);
			for (Object o : v.neighbours()) if (ReflectionHelpers.getField(o, "letter").equals("§")) near = o;
			assertNotNull(near);
			String others = ReflectionHelpers.getField(near, "others");
			assertEquals(shifted[i], told[i], others);
		}
	}

	/** After a dead key, a big key shows what it would write. */
	@Test
	public void aDeadKeyOverTheBigKeys() throws Exception {
		open("board-thumb-fr");
		Map<String, String> after = new HashMap<>();
		after.put("e", "ê");
		layout().dead.put("^", after);
		ReflectionHelpers.setField(v, "dead", "^");
		assertEquals(
			"ê",
			call(
				"shown",
				ReflectionHelpers.ClassParameter.from(String.class, "e"),
				ReflectionHelpers.ClassParameter.from(int.class, 0)
			)
		);
		assertEquals(
			"t",
			call(
				"shown",
				ReflectionHelpers.ClassParameter.from(String.class, "t"),
				ReflectionHelpers.ClassParameter.from(int.class, 0)
			)
		);
	}

	/** A key without anything on this layer draws nothing, shows no bubble and writes nothing, touched or pressed. */
	@Test
	public void aKeyThatWritesNothing() throws Exception {
		set("bubble", true);
		for (String id : new String[] { "board-thumb-fr", "board-pen", "board-loops", Shared.Defaults.LAYOUT }) {
			open(id);
			Board.Key k = first();
			draw();
			float[] at = middle(k);
			asked.all.clear();
			ev(MotionEvent.ACTION_DOWN, at);
			layout().rows.put(k.code, new String[4]);
			v.forgetDrawings();
			draw();
			ev(MotionEvent.ACTION_CANCEL, at);
			ev(MotionEvent.ACTION_DOWN, at);
			draw();
			ev(MotionEvent.ACTION_UP, at);
			call("press", ReflectionHelpers.ClassParameter.from(Board.Key.class, k));
			draw();
			pass(2000);
			assertFalse(id + asked.all, asked.all.toString().contains("null"));
		}
	}

	/** Another layout took the place of the big keys while a finger was still on one. */
	@Test
	public void theKeysChangeUnderAFinger() throws Exception {
		for (String id : BigBench.BOARDS) {
			open(id);
			float[] at = middle(first());
			ev(MotionEvent.ACTION_DOWN, at);
			v.setLayout(Store.layout(c, Shared.Defaults.LAYOUT));
			lay();
			asked.all.clear();
			draw();
			ev(MotionEvent.ACTION_MOVE, at[0] + 50, at[1]);
			draw();
			ev(MotionEvent.ACTION_UP, at[0] + 50, at[1]);
			pass(2000);
			assertEquals(id, 0, ReflectionHelpers.<Map<?, ?>>getField(v, "fingers").size());
			assertTrue("its key is no more: " + asked.all, asked.all.isEmpty());
		}
	}

	/** The pen draws over its key: the letters come back once the ink is dry. */
	@Test
	public void theInkOverTheKey() throws Exception {
		open("board-pen");
		Bitmap rest = anew();
		float[] at = middle(first());
		ev(MotionEvent.ACTION_DOWN, at);
		ev(MotionEvent.ACTION_MOVE, at[0] + 90, at[1] + 60);
		Bitmap wet = draw();
		assertFalse(rest.sameAs(wet));
		ev(MotionEvent.ACTION_UP, at[0] + 90, at[1] + 60);
		ReflectionHelpers.callInstanceMethod(v, "stop");
		assertEquals(false, call("inked"));
	}

	/** A loop on a key that no longer draws a letter: only the line of the finger is seen. */
	@Test
	public void aLoopOnAnEmptyKey() throws Exception {
		open("board-loops");
		Board.Key key = first();
		float[] at = middle(key);
		ev(MotionEvent.ACTION_DOWN, at);
		for (int i = 0; i <= 20; i++) ev(
			MotionEvent.ACTION_MOVE,
			at[0] + (float) Math.cos(i * .2) * 150,
			at[1] + (float) Math.sin(i * .2) * 150
		);
		Bitmap full = draw();
		String[] row = layout().rows.get(key.code);
		String[] was = row.clone();
		Arrays.fill(row, "a");
		v.forgetDrawings();
		assertFalse(full.sameAs(draw()));
		System.arraycopy(was, 0, row, 0, row.length);
		ev(MotionEvent.ACTION_CANCEL, at);
	}

	/** Over a picture of the user, a key without a ground writes in the color of what is around it. */
	@Test
	public void theLettersOverAPicture() throws Exception {
		set("look", "bare");
		open("board-wheel");
		Bitmap plain = anew();
		ReflectionHelpers.setField(v, "around", 0xffff0000);
		v.forgetDrawings();
		Bitmap red = draw();
		assertFalse(plain.sameAs(red));
	}
}
