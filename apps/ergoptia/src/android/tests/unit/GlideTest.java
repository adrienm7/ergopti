package keyboard;

import android.text.InputType;
import java.nio.file.Files;
import java.nio.file.Paths;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import org.junit.Assert;
import org.junit.Test;
import org.robolectric.annotation.Config;

/** Words drawn over the keys: by hands of the public traces, then on the keyboard itself. */
public class GlideTest extends Bench {

	/** The least share of the real traces whose word is the first one, then among the three first, in percent. It only rises. */
	private static final int FIRST = 83,
		AMONG = 92;

	private void open() throws Exception {
		Store.prefs(org.robolectric.RuntimeEnvironment.getApplication()).edit().putBoolean(Drawn.ON, true).commit();
		start(1080);
		ready();
	}

	private static List<String> lines(String file) throws Exception {
		List<String> r = new ArrayList<String>();
		for (String l : Files.readAllLines(Paths.get("tests", "data", file))) if (!l.startsWith("#")) r.add(l);
		return r;
	}

	private static String plain(String w) {
		return Words.fold(w).replaceAll("[^a-z]", "");
	}

	/** No word is longer than the letters the search has room for. */
	@Test
	public void aWordHasAnEnd() {
		Glide g = new Glide();
		int longest = org.robolectric.util.ReflectionHelpers.getStaticField(Glide.class, "LONGEST");
		// Without a tree, one step more would fail.
		org.robolectric.util.ReflectionHelpers.callInstanceMethod(
			g,
			"next",
			org.robolectric.util.ReflectionHelpers.ClassParameter.from(int.class, 0),
			org.robolectric.util.ReflectionHelpers.ClassParameter.from(float[].class, new float[2]),
			org.robolectric.util.ReflectionHelpers.ClassParameter.from(int.class, longest),
			org.robolectric.util.ReflectionHelpers.ClassParameter.from(float.class, 0f)
		);
	}

	/** A word of thirty-two letters is still drawn, one letter more is not. */
	@Test
	public void theLongestWordDrawn() {
		String longest = new String(new char[31]).replace('\0', 'a') + "b";
		final Glide.Keys keys = new Glide.Keys() {
			public float[] of(char letter) {
				return new float[] { letter == 'a' ? 0 : 3, 0 };
			}
		};
		// In the order of String: the longer one comes first.
		Glide.Tree tree = new Glide.Tree(new String[] { "a" + longest, longest }, new byte[] { 9, 1 });
		List<Glide.Found> found = new Glide().find(new float[] { 0, 3 }, new float[] { 0, 0 }, 2, keys, 3, tree);
		Assert.assertEquals(1, found.size());
		Assert.assertEquals(longest, found.get(0).word);
	}

	@Test
	public void realTracesFindTheirWord() throws Exception {
		open();
		Map<String, Map<Character, float[]>> keys = new HashMap<String, Map<Character, float[]>>();
		for (String l : lines("futo-keys.tsv")) {
			String[] f = l.split("\t");
			if (!keys.containsKey(f[0])) keys.put(f[0], new HashMap<Character, float[]>());
			keys
				.get(f[0])
				.put(f[1].charAt(0), new float[] {
					Float.parseFloat(f[2]),
					Float.parseFloat(f[3]),
					2 * Float.parseFloat(f[4]),
				});
		}
		Drawn d = (Drawn) f(k, "drawing");
		Predictor words = (Predictor) f(k, "words");
		int all = 0,
			first = 0,
			among = 0;
		for (String l : lines("futo-swipes.tsv")) {
			String[] f = l.split("\t");
			Map<Character, float[]> at = keys.get(f[0]);
			float wide = at.get('a')[2],
				tall = Float.parseFloat(f[4]) / Float.parseFloat(f[3]) / wide;
			final Map<Character, float[]> middles = new HashMap<Character, float[]>();
			for (Map.Entry<Character, float[]> e : at.entrySet())
				middles.put(e.getKey(), new float[] { e.getValue()[0] / wide, e.getValue()[1] * tall });
			String[] points = f[6].split(" ");
			float[] x = new float[points.length],
				y = new float[points.length];
			for (int i = 0; i < x.length; i++) {
				x[i] = Float.parseFloat(points[i].split(",")[0]) / wide;
				y[i] = Float.parseFloat(points[i].split(",")[1]) * tall;
			}
			// A name or a rare word that no dictionary holds cannot be found, whatever the trace.
			if (!words.knows(f[2])) continue;
			List<String> found = d.find(
				x,
				y,
				x.length,
				new Glide.Keys() {
					public float[] of(char letter) {
						return middles.get(letter);
					}
				},
				f[5],
				words
			);
			all++;
			for (int i = 0; i < Math.min(3, found.size()); i++) if (plain(found.get(i)).equals(plain(f[2]))) {
				if (i == 0) first++;
				among++;
				break;
			}
		}
		String said = first + " first and " + among + " among three, of " + all;
		System.out.println("GlideTest: " + said);
		Assert.assertTrue(said, all > 250 && 100 * first >= FIRST * all && 100 * among >= AMONG * all);
	}

	/** Draws a word through the middle of its keys. */
	private void draw(String word) throws Exception {
		Layout l = (Layout) g("layout");
		List<float[]> way = new ArrayList<float[]>();
		for (int i = 0; i < word.length(); i++) for (Board.Key q : ((Board) g("board")).keys)
			if (q.kind == Board.CHAR && word.substring(i, i + 1).equals(l.at(q.code, 0))) way.add(at(0, q.code));
		Assert.assertEquals(word, word.length(), way.size());
		float[] a = way.get(0);
		ev(0, a[0], a[1]);
		for (int i = 1; i < way.size(); i++) {
			float[] b = way.get(i);
			for (int s = 1; s <= 8; s++) ev(2, a[0] + ((b[0] - a[0]) * s) / 8, a[1] + ((b[1] - a[1]) * s) / 8);
			a = b;
		}
		shot(fr, "drawing");
		ev(1, a[0], a[1]);
		lay();
	}

	@Test
	public void wordsAreWrittenOneAfterTheOther() throws Exception {
		open();
		draw("bonjour");
		eq("Bonjour");
		draw("maison");
		eq("Bonjour maison");
		type(",");
		draw("merci");
		eq("Bonjour maison, merci");
		k.back();
		eq("Bonjour maison,");
		// The word with an accent, on its own key or on that of the plain letter.
		draw("été");
		Assert.assertTrue(k.f.e.toString(), k.f.e.toString().endsWith(" été"));
	}

	/** An apostrophe has no key on the way: the finger goes from the letter before it to the one after. */
	@Test
	public void aWordAndWhatIsElidedBeforeItAreOneMove() throws Exception {
		open();
		for (String word : new String[] { "c'est", "j'ai", "qu'il", "d'accord", "n'est", "s'il", "l'eau", "aujourd'hui" }) {
			k.f.e.clear();
			type("oui, ");
			draw(word.replace("'", ""));
			Assert.assertEquals("oui, " + word, k.f.e.toString().replace('\u2019', '\''));
		}
		// The same keys as « comme » on this layout: it is offered at least.
		k.f.e.clear();
		type("oui, ");
		draw("lhomme");
		Assert.assertTrue(bar(), bar().contains("l’homme"));
		// One trace, two words: the text before decides.
		k.f.e.clear();
		type("je pense ");
		draw("quelle");
		eq("je pense qu’elle");
		// A word that is one without an apostrophe stays it.
		for (String word : new String[] { "maison", "les", "cette", "dans", "journal", "ma" }) {
			k.f.e.clear();
			type("oui, ");
			draw(word);
			eq("oui, " + word);
		}
	}

	/** Backspace takes the whole word back as long as nothing was typed after it, whatever the time and the undoing of hotstrings. */
	@Test
	public void backspaceTakesAWordBackHoweverLate() throws Exception {
		open();
		Store.prefs(k).edit().putBoolean("undo", false).commit();
		draw("bonjour");
		draw("maison");
		android.os.SystemClock.setCurrentTimeMillis(android.os.SystemClock.uptimeMillis() + 60000);
		k.back();
		eq("Bonjour");
		// The word before it was not drawn last: it goes letter by letter.
		k.back();
		eq("Bonjou");
		// A word typed on is a word like any other.
		draw("maison");
		type("s");
		eq("Bonjou maison s");
		k.back();
		k.back();
		eq("Bonjou maison");
		k.back();
		eq("Bonjou maiso");
	}

	@Test
	public void shiftAndTheSelectionCountAsForALetter() throws Exception {
		open();
		v.shift = 2;
		draw("maison");
		eq("MAISON");
		v.shift = 0;
		select(0, 6);
		draw("temps");
		eq("temps");
	}

	/** Erased, then drawn again: the next guess comes first, and the refused one last. */
	@Test
	public void aRefusedWordIsNotDrawnAgain() throws Exception {
		open();
		v.shift = 0;
		draw("maison");
		eq("maison");
		k.back();
		eq("");
		v.shift = 0;
		draw("maison");
		Assert.assertNotEquals("maison", k.f.e.toString());
		k.f.e.clear();
		v.shift = 0;
		draw("maison");
		eq("maison");
	}

	/** A word sent away is not written by drawing it either. */
	@Test
	public void aWordSentAwayIsNotDrawn() throws Exception {
		open();
		k.learned().ban("maison");
		draw("maison");
		Assert.assertFalse(k.f.e.toString(), k.f.e.toString().equalsIgnoreCase("maison"));
	}

	private void names(String... all) throws Exception {
		Names n = new Names();
		for (String s : all) n.add(s);
		((Names.Reader) f(k, "named")).ended(null, n);
	}

	/** The words of the user that no dictionary holds are drawn as well, until the learning is turned off. */
	@Test
	public void aWordTypedOftenIsDrawn() throws Exception {
		open();
		v.shift = 0;
		draw("zorblax");
		Assert.assertNotEquals("zorblax", k.f.e.toString());
		k.f.e.clear();
		for (int i = 0; i < 2; i++) k.learned().typed("zorblax");
		v.shift = 0;
		draw("zorblax");
		eq("zorblax");
		Store.prefs(k).edit().putBoolean(Learned.ON, false).commit();
		k.f.e.clear();
		v.shift = 0;
		draw("zorblax");
		Assert.assertNotEquals("zorblax", k.f.e.toString());
	}

	/** A name comes with its capital, and leaves with the choice that brought it. */
	@Test
	public void aNameIsDrawnAsItIsWritten() throws Exception {
		open();
		v.shift = 0;
		names("Jean-Luc Kowalczyk", "Rose", "Isabeau");
		draw("kowalczyk");
		eq("Kowalczyk");
		k.f.e.clear();
		v.shift = 0;
		draw("jeanluc");
		eq("Jean-Luc");
		k.f.e.clear();
		type("oui, ");
		draw("disabeau");
		eq("oui, d’Isabeau");
		// A name that is a word too: the word first, then the name.
		k.f.e.clear();
		v.shift = 0;
		draw("rose");
		eq("rose");
		Assert.assertEquals("Rose", v.tips.get(0).label);
		Assert.assertNotNull(f(f(k, "drawing"), Drawn.class, "named"));
		Store.prefs(k).edit().putBoolean(Names.CONTACTS, true).commit();
		Assert.assertNull("not kept", f(f(k, "drawing"), Drawn.class, "named"));
	}

	private static Object f(Object o, Class<?> of, String name) throws Exception {
		java.lang.reflect.Field f = of.getDeclaredField(name);
		f.setAccessible(true);
		return f.get(o);
	}

	/** A slow finger leaves hundreds of points, and Android gives several of them at once. */
	@Test
	public void everyPointOfALongTraceCounts() throws Exception {
		open();
		Layout l = (Layout) g("layout");
		List<float[]> way = new ArrayList<float[]>();
		for (String c : "bonjour".split(""))
			for (Board.Key q : ((Board) g("board")).keys)
				if (q.kind == Board.CHAR && c.equals(l.at(q.code, 0))) way.add(at(0, q.code));
		float[] a = way.get(0);
		ev(0, a[0], a[1]);
		long t = android.os.SystemClock.uptimeMillis();
		for (int i = 1; i < way.size(); i++) {
			float[] b = way.get(i);
			// One event for each side: all but its last point are history, without which only the corners would be left.
			android.view.MotionEvent e = android.view.MotionEvent.obtain(t, t, 2, a[0], a[1], 0);
			for (int s = 1; s <= 40; s++) e.addBatch(
				t,
				a[0] + ((b[0] - a[0]) * s) / 40,
				a[1] + ((b[1] - a[1]) * s) / 40,
				1,
				1,
				0
			);
			v.dispatchTouchEvent(e);
			e.recycle();
			a = b;
		}
		ev(1, a[0], a[1]);
		eq("Bonjour");
	}

	/** The accents of a long press are chosen by sliding, which draws no word. */
	@Test
	public void slidingToAnAccentDrawsNothing() throws Exception {
		open();
		v.shift = 0;
		float[] p = at(0, "KeyD");
		ev(0, p[0], p[1]);
		org.robolectric.shadows.ShadowLooper.idleMainLooper(
			KeyboardView.HOLD_MS + 10,
			java.util.concurrent.TimeUnit.MILLISECONDS
		);
		for (int i = 1; i <= 5; i++) ev(2, p[0] + 40 * i, p[1]);
		ev(1, p[0] + 200, p[1]);
		lay();
		Assert.assertEquals(k.f.e.toString(), 1, k.f.e.length());
	}

	/** What waits for one letter takes one: a dead key is not followed by a word. */
	@Test
	public void afterADeadKeyAFingerWritesOneLetter() throws Exception {
		open();
		v.shift = 0;
		v.dead = "circumflex";
		draw("maison");
		Assert.assertTrue(k.f.e.toString(), k.f.e.length() <= 1);
		Assert.assertNull(v.dead);
	}

	/** From one row to the next, a finger moves less than a key sideways. */
	@Test
	public void aTraceMayGoStraightDown() throws Exception {
		open();
		v.shift = 0;
		float[] from = at(0, "KeyE"),
			to = at(0, "KeyC");
		ev(0, from[0], from[1]);
		for (int i = 1; i <= 8; i++) ev(2, from[0], from[1] + ((to[1] - from[1]) * i) / 8);
		// A second release of the same finger adds nothing.
		ev(1, from[0], to[1]);
		int written = k.f.e.length();
		ev(1, from[0], to[1]);
		Assert.assertTrue(bar(), written > 1 || bar().contains("Aucun mot reconnu"));
		Assert.assertEquals(written, k.f.e.length());
	}

	/** The search of a page takes its letters one by one: a finger that slides there is a tap. */
	@Test
	public void aSearchIsNotDrawn() throws Exception {
		open();
		Assert.assertTrue(v.drawable);
		k.aside(
			new PageInput(
				v,
				new Runnable() {
					public void run() {}
				}
			)
		);
		Assert.assertFalse(v.drawable);
		k.aside(null);
		Assert.assertTrue(v.drawable);
	}

	@Test
	public void theBarOffersWhatElseItCouldBe() throws Exception {
		open();
		draw("maison");
		String other = v.tips.get(0).label;
		Assert.assertNotEquals("Maison", other);
		v.tips.get(0).run();
		eq(other);
		draw("maison");
		type(" ");
		draw("temps");
		k.f.setSelection(0, 0);
		k.onUpdateSelection(0, 0, 0, 0, -1, -1);
		Assert.assertNull(f(k, "others"));
	}

	/** Before a text that goes on, the other words would replace it by halves: none is offered. */
	@Test
	public void insideATextNoOtherWordIsOffered() throws Exception {
		open();
		k.f.e.insert(0, " demain");
		k.f.setSelection(0, 0);
		k.onUpdateSelection(0, 0, 0, 0, -1, -1);
		draw("maison");
		Assert.assertTrue(k.f.e.toString(), k.f.e.toString().toLowerCase().startsWith("maison"));
		Assert.assertTrue(k.f.e.toString(), k.f.e.toString().endsWith(" demain"));
		Assert.assertNull(f(k, "others"));
	}

	/** The next word keeps its distance, whether it stood there before or is typed after. */
	@Test
	public void aDrawnWordSticksToNothing() throws Exception {
		open();
		k.f.e.insert(0, "le demain");
		k.f.setSelection(3, 3);
		k.onUpdateSelection(0, 0, 3, 3, -1, -1);
		draw("maison");
		Assert.assertEquals("le maison demain", k.f.e.toString().toLowerCase());
		k.back();
		eq("le demain");
		k.f.e.clear();
		k.onUpdateSelection(0, 0, 0, 0, -1, -1);
		draw("maison");
		type("a");
		Assert.assertEquals("maison a", k.f.e.toString().toLowerCase());
		draw("merci");
		k.value("'");
		Assert.assertEquals("maison a merci'", k.f.e.toString().toLowerCase().replace('’', '\''));
	}

	/** Who often draws a word nearly right prefers to mend its end. */
	@Test
	public void backspaceMayTakeOneLetterOfADrawnWord() throws Exception {
		open();
		Store.prefs(k).edit().putBoolean(Extras.GLIDE, false).commit();
		draw("maison");
		k.back();
		Assert.assertEquals("maiso", k.f.e.toString().toLowerCase());
	}

	/** The word before the drawn one is learned as any other, unless nothing is learned. */
	@Test
	public void theWordBeforeIsLearnedOnlyWhereWordsAre() throws Exception {
		for (boolean learns : new boolean[] { false, true }) {
			open();
			if (!learns) k.i.imeOptions |= android.view.inputmethod.EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING;
			field(k.i.inputType);
			for (int i = 0; i < 3; i++) {
				k.f.e.clear();
				v.shift = 0;
				type("zorblax");
				draw("maison");
				eq("zorblax maison");
			}
			Assert.assertEquals(learns, ((Predictor) f(k, "words")).knows("zorblax"));
		}
	}

	/** The application may take its field away while the finger is on the keys. */
	@Test
	public void withoutAFieldNothingIsWritten() throws Exception {
		open();
		Fake field = k.f;
		k.f = null;
		k.drew(new float[] { 0 }, new float[] { 0 }, 1, null);
		Assert.assertEquals(0, field.e.length());
		Assert.assertNull(f(k, "others"));
	}

	@Test
	public void aTapStaysATap() throws Exception {
		open();
		Layout l = (Layout) g("layout");
		float[] p = at(0, "KeyF");
		ev(0, p[0], p[1]);
		ev(2, p[0] + 8, p[1] + 5);
		ev(1, p[0] + 8, p[1] + 5);
		Assert.assertEquals(1, k.f.e.length());
		k.f.e.clear();
		Store.prefs(k).edit().putBoolean(Drawn.ON, false).commit();
		draw("maison");
		Assert.assertEquals("turned off", 1, k.f.e.length());
	}

	/** Off, it holds no word in memory and follows no finger. */
	@Test
	public void turnedOffItCostsNothing() throws Exception {
		start(1080);
		Assert.assertFalse(v.drawable);
		java.lang.reflect.Field f = Drawn.class.getDeclaredField("trees");
		f.setAccessible(true);
		Assert.assertNull(f.get(f(k, "drawing")));
		Store.prefs(k).edit().putBoolean(Drawn.ON, true).commit();
		Assert.assertTrue(v.drawable);
		Assert.assertNotNull(f.get(f(k, "drawing")));
		Store.prefs(k).edit().putBoolean(Drawn.ON, false).commit();
		Assert.assertFalse(v.drawable);
		Assert.assertNull(f.get(f(k, "drawing")));
	}

	/** A password is never drawn: its words would be those of a dictionary. */
	@Test
	public void aPrivateFieldTakesNoDrawing() throws Exception {
		open();
		field(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD);
		draw("maison");
		Assert.assertEquals(1, k.f.e.length());
	}

	@Test
	public void aScribbleWritesNothing() throws Exception {
		open();
		float[] x = { 0, 30, -20, 40 },
			y = { 0, 50, -30, 60 };
		k.drew(
			x,
			y,
			4,
			new Glide.Keys() {
				public float[] of(char letter) {
					return null;
				}
			}
		);
		eq("");
		Assert.assertTrue(bar(), bar().contains("Aucun mot reconnu"));
	}

	@Test
	public void aSecondFingerEndsTheWord() throws Exception {
		open();
		v.shift = 0;
		float[] a = at(0, "KeyF");
		ev(0, a[0], a[1]);
		for (int i = 1; i < 6; i++) ev(2, a[0] - 60 * i, a[1]);
		many(5 | (1 << 8), 2, 0);
		Assert.assertTrue(k.f.e.length() > 1);
	}
}
