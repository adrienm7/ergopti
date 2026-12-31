package keyboard;

import android.content.Context;
import android.content.SharedPreferences;
import android.graphics.*;
import android.os.SystemClock;
import android.view.*;
import java.util.*;
import java.util.concurrent.TimeUnit;
import org.junit.*;
import org.robolectric.shadows.ShadowLooper;

/** The keys alone, without a keyboard behind them: what each one asks for, with a finger, a screen reader or a pen. */
public class ViewLimitsTest extends KeysBench {

	// ----- The last row -----

	/** What each key of the row asks for: its name in the settings, then the request. */
	private static final String[][] ROW = {
		{ "globe", "globe" },
		{ "hide", "hide" },
		{ "speak", "speak" },
		{ "settings", "settings" },
		{ "hands", "act hands" },
		{ "redo", "act redo" },
		{ "selectword", "act selectword" },
		{ "stand", "act stand" },
		{ "layouts", "list" },
		{ "emoji", "emojis" },
		{ "voice", "voice" },
		{ "clips", "clips" },
		{ "tab", "tab" },
		{ "undo", "tool 0" },
		{ "all", "tool 1" },
		{ "copy", "tool 2" },
		{ "paste", "tool 3" },
		{ "cut", "act cut" },
		{ "caps", "act lock" },
		{ "escape", "act escape" },
		{ "star", "value ★" },
		{ "enter", "enter" },
		{ "word", "word" },
		{ "back", "back" },
		{ "left", "move -1" },
		{ "right", "move 1" },
		{ "delete", "act delete" },
		{ "deleteword", "act deleteword" },
		{ "up", "act lineup" },
		{ "down", "act linedown" },
		{ "wordleft", "act wordleft" },
		{ "wordright", "act wordright" },
		{ "nextkeyboard", "act nextkeyboard" },
	};

	@Test
	public void everyKeyAsksForItsAction() throws Exception {
		Set<String> tried = new HashSet<>();
		for (String[] r : ROW) {
			if (!Bottom.has(r[0])) throw new AssertionError(r[0] + " not in " + Arrays.toString(Bottom.IDS));
			tried.add(r[0]);
			prefs()
				.edit()
				.putString("rowFold", "space," + r[0])
				.commit();
			lay();
			asked.all.clear();
			tap(Bottom.kind(r[0]), null);
			Assert.assertEquals(r[0], "[" + r[1] + "]", asked.all.toString());
			// A screen reader asks for the same, by the name of the key.
			asked.all.clear();
			press(Bottom.name(r[0]).equals("Entrée") ? null : Bottom.name(r[0]), Bottom.kind(r[0]));
			Assert.assertEquals("read aloud " + r[0], "[" + r[1] + "]", asked.all.toString());
		}
		for (String id : Bottom.IDS)
			if (Bottom.has(id) && !tried.contains(id)) Assert.assertTrue(
				id,
				Arrays.asList("space", "shift", "alt", "page", "ctrl", "altkey", "text").contains(id)
			);
	}

	/** A key of the user's own writes its text whole; without a label, its text is typed. */
	@Test
	public void keysOfTheUser() throws Exception {
		prefs().edit().putString("rowFold", "space,text=Bien%20%C3%A0%20vous=Fin,text=%C3%A6=").commit();
		lay();
		tap(Board.TEXT, "Bien à vous");
		Assert.assertEquals("[paste Bien à vous]", asked.all.toString());
		asked.all.clear();
		tap(Board.TEXT, "æ");
		Assert.assertEquals("[touched æ]", asked.all.toString().replace("paste", "touched"));
		List<String> names = names();
		Assert.assertTrue(names.toString(), names.contains("Fin") && names.contains("æ"));
	}

	// ----- A picture of the keyboard -----

	/** In the settings, a tap on a letter asks to change it, one on the bar to choose a layout; no other key does anything. */
	@Test
	public void aPictureOfTheKeys() throws Exception {
		v.preview(Mode.NARROW);
		lay();
		tap(Board.CHAR, "KeyF");
		Assert.assertEquals("[edit KeyF]", asked.all.toString());
		asked.all.clear();
		ev(MotionEvent.ACTION_DOWN, 5f, 5f);
		Assert.assertEquals("only once it lifts", 0, asked.all.size());
		ev(MotionEvent.ACTION_UP, 500f, 10f);
		Assert.assertEquals("[list]", asked.all.toString());
		asked.all.clear();
		tap(Board.BACK, null);
		tap(new float[] { W / 2f, v.getHeight() + 500 });
		Assert.assertEquals("[]", asked.all.toString());
		press(null, Board.BACK);
		Assert.assertEquals("[]", asked.all.toString());
		String first = ((Board) g("board")).keys.get(0).code;
		for (Object p : (List<?>) call("parts")) {
			((Spoken.Part) p).press.run();
			break;
		}
		Assert.assertEquals("[edit " + first + "]", asked.all.toString());
	}

	/** Before it has a size, a keyboard has no key: nothing is read, touched or measured. */
	@Test
	public void beforeItHasASize() throws Exception {
		v = new KeyboardView(c, asked);
		Assert.assertEquals("[]", ((List<?>) call("parts")).toString());
		Assert.assertEquals("[]", v.neighbours().toString());
		tap(new float[] { 10, 10 });
		v.draw(new Canvas(Bitmap.createBitmap(10, 10, Bitmap.Config.ARGB_8888)));
		Assert.assertEquals("[]", asked.all.toString());
		Assert.assertTrue(v.high() >= 0);
		v.measure(View.MeasureSpec.makeMeasureSpec(W, View.MeasureSpec.EXACTLY), 0);
		v.preview(Mode.NARROW);
		tap(new float[] { 10, 10 });
		Assert.assertEquals("[]", asked.all.toString());
	}

	// ----- Fingers -----

	/** A second finger before the first one lifts: the first letter is written, then the second. */
	@Test
	public void twoFingers() throws Exception {
		float[] a = middle(key(Board.CHAR, "KeyF")),
			b = middle(key(Board.CHAR, "KeyJ"));
		ev(MotionEvent.ACTION_DOWN, a);
		ev(MotionEvent.ACTION_POINTER_DOWN | (1 << MotionEvent.ACTION_POINTER_INDEX_SHIFT), a[0], a[1], b[0], b[1]);
		ev(MotionEvent.ACTION_POINTER_UP, a[0], a[1], b[0], b[1]);
		ev(MotionEvent.ACTION_UP, 1, b);
		Layout l = (Layout) g("layout");
		Assert.assertEquals("[touched " + l.at("KeyF", 0) + ", touched " + l.at("KeyJ", 0) + "]", asked.all.toString());
	}

	/** What another view took from the finger, or a finger nobody saw land, writes nothing. */
	@Test
	public void aFingerThatIsTaken() throws Exception {
		float[] a = middle(key(Board.CHAR, "KeyF"));
		ev(MotionEvent.ACTION_DOWN, a);
		ev(MotionEvent.ACTION_CANCEL, a);
		ev(MotionEvent.ACTION_UP, a);
		ev(MotionEvent.ACTION_MOVE, a);
		ev(MotionEvent.ACTION_OUTSIDE, a);
		Assert.assertEquals("[]", asked.all.toString());
	}

	/** Shift held is a layer; used or not, it is left as it was found. */
	@Test
	public void shiftHeld() throws Exception {
		float[] s = middle(key(Board.SHIFT, null)),
			a = middle(key(Board.CHAR, "KeyF"));
		Layout l = (Layout) g("layout");
		ev(MotionEvent.ACTION_DOWN, s);
		ev(MotionEvent.ACTION_POINTER_DOWN | (1 << MotionEvent.ACTION_POINTER_INDEX_SHIFT), s[0], s[1], a[0], a[1]);
		ev(MotionEvent.ACTION_POINTER_UP | (1 << MotionEvent.ACTION_POINTER_INDEX_SHIFT), s[0], s[1], a[0], a[1]);
		v.used();
		Assert.assertEquals("still held", 1, v.shift);
		ev(MotionEvent.ACTION_UP, s);
		Assert.assertEquals("[touched " + l.at("KeyF", 1) + "]", asked.all.toString());
		Assert.assertEquals(0, v.shift);
		tap(s);
		Assert.assertEquals(1, v.shift);
		Assert.assertTrue(v.held());
		tap(s);
		Assert.assertEquals("locked by two taps", 2, v.shift);
		pass(500);
		tap(s);
		Assert.assertEquals(0, v.shift);
	}

	/** Alt opens the signs as Shift does the capitals, and two taps lock it. */
	@Test
	public void altHeld() throws Exception {
		prefs().edit().putString("rowFold", "alt,space,shift,back").commit();
		lay();
		float[] s = middle(key(Board.ALT, null)),
			a = middle(key(Board.CHAR, "KeyF"));
		Layout l = (Layout) g("layout");
		ev(MotionEvent.ACTION_DOWN, s);
		ev(MotionEvent.ACTION_POINTER_DOWN | (1 << MotionEvent.ACTION_POINTER_INDEX_SHIFT), s[0], s[1], a[0], a[1]);
		draw();
		ev(MotionEvent.ACTION_POINTER_UP | (1 << MotionEvent.ACTION_POINTER_INDEX_SHIFT), s[0], s[1], a[0], a[1]);
		v.used();
		ev(MotionEvent.ACTION_UP, s);
		String sign = l.at("KeyF", 2);
		Assert.assertEquals("[touched " + (sign == null ? l.at("KeyF", 0) : sign) + "]", asked.all.toString());
		Assert.assertEquals(0, v.alt);
		for (int n : new int[] { 1, 2, 0 }) {
			tap(s);
			Assert.assertEquals(n, v.alt);
		}
		tap(s);
		pass(500);
		tap(s);
		Assert.assertEquals("too late to lock", 0, v.alt);
	}

	/** An action given to a key with Shift is done again while it is held, as the key itself would be. */
	@Test
	public void anActionThatRepeats() throws Exception {
		prefs().edit().putString(Layers.key(Layers.SHIFT, "back"), "delete").commit();
		lay();
		tap(Board.SHIFT, null);
		float[] b = middle(key(Board.BACK, null));
		ev(MotionEvent.ACTION_DOWN, b);
		Assert.assertEquals("[act delete]", asked.all.toString());
		pass(3000);
		int slow = asked.all.size();
		Assert.assertTrue("" + slow, slow > 13);
		ev(MotionEvent.ACTION_UP, b);
		pass(3000);
		Assert.assertEquals("it stops with the finger", slow, asked.all.size());
	}

	/** Backspace takes back an accent that waits for its letter, before any text. */
	@Test
	public void backspaceAndAnAccent() throws Exception {
		Layout l = (Layout) g("layout");
		String name = l.dead.keySet().iterator().next();
		v.dead = name;
		draw();
		tap(Board.BACK, null);
		Assert.assertNull(v.dead);
		Assert.assertEquals("[]", asked.all.toString());
		tap(Board.BACK, null);
		Assert.assertEquals("[back]", asked.all.toString());
	}

	// ----- The bar -----

	/** A suggestion is written when the finger leaves, or does what a long press asks; the one that was seen counts. */
	@Test
	public void aSuggestion() throws Exception {
		tips("un", "deux", "trois");
		float[] p = box(1);
		tap(p);
		Assert.assertEquals("[tip deux]", asked.all.toString());
		asked.all.clear();
		ev(MotionEvent.ACTION_DOWN, p);
		pass(1000);
		Assert.assertEquals("[held deux]", asked.all.toString());
		ev(MotionEvent.ACTION_UP, p);
		pass(1000);
		Assert.assertEquals("[held deux]", asked.all.toString());
		asked.all.clear();
		// A letter still held is written first: it changes the suggestions, not what the finger chose.
		float[] a = middle(key(Board.CHAR, "KeyF"));
		ev(MotionEvent.ACTION_DOWN, a);
		ev(MotionEvent.ACTION_POINTER_DOWN | (1 << MotionEvent.ACTION_POINTER_INDEX_SHIFT), a[0], a[1], p[0], p[1]);
		ev(MotionEvent.ACTION_POINTER_UP | (1 << MotionEvent.ACTION_POINTER_INDEX_SHIFT), a[0], a[1], p[0], p[1]);
		ev(MotionEvent.ACTION_UP, a);
		Assert.assertEquals("[touched " + ((Layout) g("layout")).at("KeyF", 0) + ", tip deux]", asked.all.toString());
		Assert.assertEquals("deux", v.numbered(1).label);
		Assert.assertNull(v.numbered(7));
		// Not drawn yet: those of now have the numbers.
		v.tips = new ArrayList<>(Arrays.asList(tip("neuf")));
		Assert.assertEquals("neuf", v.numbered(0).label);
	}

	/** Every button of the bar does with a screen reader what it does with a finger. */
	@Test
	public void theButtonsReadAloud() throws Exception {
		tips("un");
		int done = 0;
		for (Object o : (List<?>) call("parts")) {
			Spoken.Part p = (Spoken.Part) o;
			if (p.place.top >= (float) g("keysTop")) continue;
			asked.all.clear();
			boolean buttons = (boolean) g("shownTools");
			p.press.run();
			if (p.name.equals("Boutons de la barre")) Assert.assertNotEquals(buttons, (boolean) g("shownTools"));
			else Assert.assertEquals(p.name, 1, asked.all.size());
			done++;
		}
		Assert.assertTrue(done > 1);
		draw();
		Assert.assertNull("the buttons hide the numbers", v.numbered(0));
		asked.all.clear();
		for (Object o : (List<?>) call("parts")) {
			Spoken.Part p = (Spoken.Part) o;
			if (p.place.top >= (float) g("keysTop")) continue;
			p.press.run();
			done--;
		}
		Assert.assertTrue(asked.all.toString(), asked.all.toString().contains("tool") && asked.all.contains("settings"));
		tips();
		asked.all.clear();
		for (Object o : (List<?>) call("parts")) {
			Spoken.Part p = (Spoken.Part) o;
			if (p.name.startsWith("Disposition : ")) p.press.run();
		}
		Assert.assertTrue(asked.all.toString(), asked.all.contains("list"));
	}

	// ----- Looks -----

	/** Whatever its color, look and content, no key is drawn without what it writes. */
	@Test
	public void everyLookOfTheKeys() throws Exception {
		tips("un", "deux");
		float[] a = middle(key(Board.CHAR, "KeyF")),
			star;
		for (String look : KeyboardView.LOOKS)
			for (int back : new int[] { 0xffffffff, 0xff101010 }) {
				prefs()
					.edit()
					.putString("look", look)
					.putInt("cBack", back)
					.putString("rowFold", "alt,shift,star,space,enter,back")
					.commit();
				v.rebuild();
				lay();
				star = middle(key(Board.STAR, null));
				Bitmap rest = draw();
				ev(MotionEvent.ACTION_DOWN, a);
				Assert.assertFalse(look + ": the key under the finger is seen", rest.sameAs(draw()));
				ev(MotionEvent.ACTION_CANCEL, a);
				pass(2000);
				ev(MotionEvent.ACTION_DOWN, star);
				Assert.assertFalse(look + ": the star too", rest.sameAs(draw()));
				ev(MotionEvent.ACTION_CANCEL, star);
				pass(2000);
				for (String third : KeyboardView.THIRDS) {
					prefs().edit().putString("third", third).commit();
					v.rebuild();
					lay();
				}
				prefs().edit().putString("third", KeyboardView.THIRDS[0]).commit();
			}
	}

	/** A dead key waits: the letters show what they would become, and those it leaves alone fade. */
	@Test
	public void anAccentWaits() throws Exception {
		Bitmap rest = draw();
		Layout l = (Layout) g("layout");
		for (String name : l.dead.keySet()) {
			v.dead = name;
			for (int shift = 0; shift < 3; shift++) {
				v.shift = shift;
				v.forgetDrawings();
				Assert.assertFalse(name, rest.sameAs(draw()));
				Assert.assertTrue(names().size() > 30);
			}
			v.shift = 0;
		}
	}

	// ----- A finger that stays, slides or draws -----

	/** A finger that stays on a letter opens its accents, slides to one and writes it once it lifts. */
	@Test
	public void theAccentsOfALetter() throws Exception {
		float[] e = middle(key(Board.CHAR, code("e")));
		ev(MotionEvent.ACTION_DOWN, e);
		pass(KeyboardView.HOLD_MS + 50);
		Bitmap open = draw();
		ev(MotionEvent.ACTION_MOVE, e[0] + 46 * dp(), e[1]);
		Assert.assertFalse("the next one is lit", open.sameAs(draw()));
		ev(MotionEvent.ACTION_UP, e[0] + 46 * dp(), e[1]);
		Assert.assertEquals(1, asked.all.size());
		String slid = asked.last();
		ev(MotionEvent.ACTION_DOWN, e);
		pass(KeyboardView.HOLD_MS + 50);
		ev(MotionEvent.ACTION_UP, e);
		Assert.assertTrue(slid, slid.startsWith("value ") && asked.last().startsWith("value "));
		Assert.assertNotEquals("the finger chose another one", slid, asked.last());
		asked.all.clear();
		// Beyond both ends, it is still the last or the first of them.
		for (float far : new float[] { 5000, -5000 }) {
			ev(MotionEvent.ACTION_DOWN, e);
			pass(KeyboardView.HOLD_MS + 50);
			ev(MotionEvent.ACTION_MOVE, e[0] + far, e[1]);
			ev(MotionEvent.ACTION_UP, e[0] + far, e[1]);
		}
		Assert.assertEquals(2, new HashSet<>(asked.all).size());
	}

	/** Near its edge, Shift or Backspace may have been meant for the letter beside: who listens is told, others are not. */
	@Test
	public void nearTheEdgeOfAKey() throws Exception {
		Board.Key back = key(Board.BACK, null);
		float[] m = middle(back);
		float x = m[0] - .45f * back.w * (float) g("unit");
		ev(MotionEvent.ACTION_DOWN, x, m[1]);
		ev(MotionEvent.ACTION_UP, x, m[1]);
		Assert.assertEquals("[back]", asked.all.toString());
		// It slides: words are asked for, and no letter goes by itself any more.
		ev(MotionEvent.ACTION_DOWN, m);
		ev(MotionEvent.ACTION_MOVE, m[0] - 200, m[1]);
		ev(MotionEvent.ACTION_MOVE, m[0] - 200, m[1]);
		pass(2000);
		ev(MotionEvent.ACTION_UP, m[0] - 200, m[1]);
		Assert.assertEquals("[back, back]", asked.all.toString());
	}

	/** Space moves the cursor under a finger that slides, and then writes no space. */
	@Test
	public void theCursorUnderSpace() throws Exception {
		prefs().edit().putBoolean("glide", true).commit();
		float[] s = middle(key(Board.SPACE, null));
		ev(MotionEvent.ACTION_DOWN, s);
		ev(MotionEvent.ACTION_MOVE, s[0] + 5, s[1]);
		Assert.assertEquals("[]", asked.all.toString());
		ev(MotionEvent.ACTION_MOVE, s[0] + 80, s[1]);
		ev(MotionEvent.ACTION_MOVE, s[0] - 80, s[1]);
		ev(MotionEvent.ACTION_UP, s[0] - 80, s[1]);
		int moved = 0;
		for (String a : asked.all) moved += Integer.parseInt(a.substring("move ".length()));
		Assert.assertTrue(asked.all.toString(), asked.all.size() >= 2 && moved < 0);
		asked.all.clear();
		prefs().edit().putBoolean("glide", false).commit();
		ev(MotionEvent.ACTION_DOWN, s);
		ev(MotionEvent.ACTION_MOVE, s[0] + 80, s[1]);
		ev(MotionEvent.ACTION_UP, s[0] + 80, s[1]);
		Assert.assertEquals("[value  ]", asked.all.toString());
	}

	/** Slid up, a letter is its capital; down, its sign. */
	@Test
	public void aLetterThatSlides() throws Exception {
		prefs().edit().putBoolean("swipe", true).commit();
		Layout l = (Layout) g("layout");
		float[] a = middle(key(Board.CHAR, "KeyF"));
		float far = .8f * (float) g("rowH");
		ev(MotionEvent.ACTION_DOWN, a);
		ev(MotionEvent.ACTION_MOVE, a[0], a[1] - far);
		draw();
		ev(MotionEvent.ACTION_UP, a[0], a[1] - far);
		ev(MotionEvent.ACTION_DOWN, a);
		ev(MotionEvent.ACTION_MOVE, a[0], a[1] + far);
		ev(MotionEvent.ACTION_UP, a[0], a[1] + far);
		ev(MotionEvent.ACTION_DOWN, a);
		ev(MotionEvent.ACTION_MOVE, a[0], a[1] + 1);
		ev(MotionEvent.ACTION_UP, a[0], a[1] + 1);
		Assert.assertEquals(
			"[touched " + l.at("KeyF", 1) + ", touched " + l.at("KeyF", 2) + ", touched " + l.at("KeyF", 0) + "]",
			asked.all.toString()
		);
	}

	/** Words are drawn only where the field takes some; a second finger ends the word, and who does not know them ignores it. */
	@Test
	public void aWordThatIsDrawn() throws Exception {
		v.drawable = true;
		float[] a = middle(key(Board.CHAR, "KeyF")),
			b = middle(key(Board.CHAR, "KeyL"));
		Bitmap rest = draw();
		ev(MotionEvent.ACTION_DOWN, a);
		for (int i = 1; i <= 200; i++) ev(MotionEvent.ACTION_MOVE, a[0] + ((b[0] - a[0]) * i) / 200, a[1]);
		Assert.assertFalse("its trace is seen", rest.sameAs(draw()));
		ev(MotionEvent.ACTION_UP, b[0], a[1]);
		Assert.assertEquals("no letter of its own", "[]", asked.all.toString());
	}

	// ----- Big keys -----

	/** On every board of big keys, each part named to a screen reader writes, acts or opens something. */
	@Test
	public void everyBigKeyReadAloud() throws Exception {
		for (String id : BigBench.BOARDS) {
			open(id);
			int all = names().size();
			Assert.assertTrue(id + " " + all, all > 8);
			for (int i = 0; i < all; i++) {
				List<?> parts = (List<?>) call("parts");
				if (i >= parts.size()) break;
				Spoken.Part p = (Spoken.Part) parts.get(i);
				Assert.assertFalse(id, p.name.isEmpty());
				if (p.name.equals("Touche vide")) continue;
				asked.all.clear();
				int shift = v.shift,
					alt = v.alt;
				Object sym = g("sym");
				p.press.run();
				boolean acts =
					!asked.all.isEmpty() || v.shift != shift || v.alt != alt || !sym.equals(g("sym")) || v.dead != null;
				Assert.assertTrue(id + " " + p.name, acts);
				v.dead = null;
				if (!sym.equals(g("sym"))) break;
			}
			// In the settings, only the letters ask for something.
			v.preview(Mode.NARROW);
			lay();
			asked.all.clear();
			for (Object o : (List<?>) call("parts")) {
				Spoken.Part p = (Spoken.Part) o;
				if (p.place.top >= (float) g("keysTop")) p.press.run();
			}
			for (String s : asked.all) Assert.assertTrue(id + " " + s, s.startsWith("edit "));
			Assert.assertTrue(id, asked.all.size() > 0);
		}
	}

	/** A letter to learn is lit on its side, and gone once it is found. */
	@Test
	public void aLetterThatIsLit() throws Exception {
		Assert.assertEquals("small keys have no side", -1, v.sideOf("KeyF"));
		for (String id : BigBench.LETTERS) {
			open(id);
			Bitmap rest = draw();
			Big big = ((Layout) g("layout")).big;
			Board.Key q = null;
			for (Board.Key x : ((Board) g("board")).keys)
				for (int i = 0; i < 8 && x.kind == Board.CHAR; i++) if (
					((Layout) g("layout")).at(big.side(x, i), 0) != null
				) q = x;
			Assert.assertEquals("its middle", -1, v.sideOf(q.code));
			int seen = 0;
			for (int i = 0; i < Big.SIDES.length; i++) {
				String side = big.side(q, i);
				if (((Layout) g("layout")).at(side, 0) == null) continue;
				Assert.assertEquals(i, v.sideOf(side));
				v.light(side);
				if (!rest.sameAs(draw())) seen++;
			}
			Assert.assertTrue(id, seen > 0);
			v.light(null);
			Assert.assertTrue(id, rest.sameAs(draw()));
		}
	}

	// ----- A password -----

	/** While a password is typed, the keys are not read aloud without headphones, nor their letters shown over the finger. */
	@Test
	public void aPasswordIsNotReadAloud() throws Exception {
		org.robolectric.Shadows.shadowOf(
			(android.view.accessibility.AccessibilityManager) c.getSystemService(Context.ACCESSIBILITY_SERVICE)
		).setTouchExplorationEnabled(true);
		prefs().edit().putBoolean("bubble", true).commit();
		lay();
		String letter = ((Layout) g("layout")).at("KeyF", 0);
		Assert.assertTrue(names().contains(letter));
		float[] a = middle(key(Board.CHAR, "KeyF"));
		Bitmap rest = draw();
		ev(MotionEvent.ACTION_DOWN, a);
		Bitmap plain = draw();
		ev(MotionEvent.ACTION_CANCEL, a);
		v.discreet(true);
		Assert.assertFalse(names().toString(), names().contains(letter));
		pass(3000);
		ev(MotionEvent.ACTION_DOWN, a);
		Assert.assertFalse("no bubble over the finger", plain.sameAs(draw()));
		ev(MotionEvent.ACTION_CANCEL, a);
		Assert.assertNotNull(rest);
		v.discreet(false);
		Assert.assertTrue(names().contains(letter));
	}
}
