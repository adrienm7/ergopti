package keyboard;

import static org.junit.Assert.*;

import android.graphics.*;
import android.view.*;
import ergopti.dictionary.*;
import java.nio.ByteBuffer;
import java.util.*;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.*;
import org.robolectric.util.ReflectionHelpers;
import org.robolectric.util.ReflectionHelpers.ClassParameter;

/** The small rules at their edges: the end of a file, a letter out of the alphabet, a list that is empty by the time it is used. */
@Config(sdk = 34, qualifiers = "w390dp-h860dp-notnight-480dpi")
public class CoreEdgesTest extends Bench {

	private static ClassParameter<?> s(String x) {
		return ClassParameter.from(String.class, x);
	}

	private static ClassParameter<?> n(int x) {
		return ClassParameter.from(int.class, x);
	}

	// ----- The engine of the words -----

	/** A letter held too long: the word once or more of each letter, and nothing after it. */
	@Test
	public void aLetterHeldTooLong() {
		for (String[] x : new String[][] {
			{ "bonnnjour", "bonjour", "true" },
			{ "bonjourrr", "bonjour", "true" },
			{ "bbbon", "bonj", "false" },
			{ "bonjour", "bonjour", "false" },
			{ "xbonjour", "bonjour", "false" },
			{ "bonjouras", "bonjour", "false" },
		})
			assertEquals(
				x[0],
				x[2],
				"" + ReflectionHelpers.callStaticMethod(WordEngine.class, "isRepeating", s(x[0]), s(x[1]))
			);
	}

	/** Small letters without an accent are kept as they are; the bytes just before « a » and just after « z » are none. */
	@Test
	public void theBytesOfTheLetters() {
		for (String x : new String[] { "az", "a`", "a{", "aé", "" }) {
			byte[] b = x.getBytes(java.nio.charset.StandardCharsets.UTF_8);
			assertEquals(
				x,
				x.equals("az") || x.isEmpty(),
				ReflectionHelpers.callStaticMethod(
					Vocabulary.class,
					"isPlain",
					ClassParameter.from(byte[].class, b),
					n(0),
					n(b.length)
				)
			);
		}
		int[] all = { 'a', 'z', '`', '{' };
		for (int i : all)
			for (int j : all) {
				int at = ReflectionHelpers.callStaticMethod(
					Vocabulary.class,
					"startOf",
					ClassParameter.from(byte.class, (byte) i),
					ClassParameter.from(byte.class, (byte) j)
				);
				assertEquals(i + " " + j, i >= 'a' && i <= 'z' && j >= 'a' && j <= 'z', at >= 0);
			}
	}

	/** A line ends at its sign, or with the file. */
	@Test
	public void theEndOfALine() {
		for (String x : new String[] { "abc\nd", "abc" })
			assertEquals(
				3,
				(int) ReflectionHelpers.callStaticMethod(
					Vocabulary.class,
					"lineEnd",
					ClassParameter.from(ByteBuffer.class, ByteBuffer.wrap(x.getBytes())),
					n(1)
				)
			);
	}

	/** A sign that is no letter has no place; one that folds into nothing stands for itself. */
	@Test
	public void aSignThatIsNoLetter() throws Exception {
		Letters l = Tiny.letters();
		assertEquals(
			-1,
			(int) ReflectionHelpers.callInstanceMethod(l, "indexOf", ClassParameter.from(char.class, '\uffff'))
		);
		assertTrue((int) ReflectionHelpers.callInstanceMethod(l, "indexOf", ClassParameter.from(char.class, 'e')) >= 0);
	}

	/** The words of the user come among those of the keys, when they are as long and written enough. */
	@Test
	public void theWordsOfTheUserUnderTheKeys() throws Exception {
		Vocabulary v = Tiny.words(Tiny.dictionary("60\tde", "de\tde", ""), Tiny.context("60:de", "^\t60:0", 0));
		UserWords l = new UserWords(
			Tiny.letters(),
			new Rules("[learning]\nmin_times = 1\nmax_entries = 50\nmax_word_length = 30")
		);
		for (String w : new String[] { "fée", "xyz", "f" }) l.learn(Tiny.place(""), w);
		KeySearch k = new KeySearch(Tiny.letters(), Tiny.rules(), Collections.singletonList(v), l);
		for (int i = 0; i < 3; i++) k.add("def");
		List<String> found = new ArrayList<>();
		for (KeySearch.Found x : k.words(Tiny.place(""), 9)) found.add(x.text);
		assertEquals("[fée]", found.toString());
	}

	/** The last pair of a word goes with its word. */
	@Test
	public void theLastPairOfAWord() throws Exception {
		UserWords l = new UserWords(
			Tiny.letters(),
			new Rules("[learning]\nmin_times = 1\nmax_entries = 2\nmax_word_length = 30")
		);
		l.learn(Tiny.place("un "), "deux");
		for (String w : new String[] { "trois", "quatre", "cinq", "six" }) l.learn(Tiny.place("le "), w);
		assertFalse(l.save(), l.save().contains("un deux"));
		assertTrue(l.save(), l.save().contains("six"));
	}

	// ----- The keyboard -----

	/** An unordered touch inside a word: a Shift nobody meant gives back its letter, one past the end or in the way changes nothing. */
	@Test
	public void theCapitalNobodyMeant() throws Exception {
		Class<?> slip = ReflectionHelpers.loadClass(getClass().getClassLoader(), "keyboard.Predictor$Slip"),
			fell = ReflectionHelpers.loadClass(getClass().getClassLoader(), "keyboard.Predictor$Fell");
		for (Object[] x : new Object[][] {
			{ 2, "", "bojour" },
			{ 9, "", "boJour" },
			{ 2, "a", "boJour" },
		}) {
			Object one = ReflectionHelpers.callConstructor(
				slip,
				n((int) x[0]),
				ClassParameter.from(float[].class, new float[] { 1, 2 }),
				s((String) x[1])
			);
			Object all = ReflectionHelpers.callConstructor(
				fell,
				ClassParameter.from(float[].class, new float[12]),
				ClassParameter.from(List.class, Collections.singletonList(one))
			);
			assertEquals(x[2], ReflectionHelpers.callInstanceMethod(all, "meant", s("boJour")));
		}
	}

	/** A finger that explores: by the time it stayed long enough, its key may be gone, or have nothing to open. */
	@Test
	public void aFingerThatStays() throws Exception {
		start(1080);
		final List<Spoken.Part> all = new ArrayList<>();
		final int[] held = new int[1];
		Spoken x = new Spoken(v, () -> all);
		Runnable stays = ReflectionHelpers.getField(x, "stays");
		all.add(new Spoken.Part("a", new Rect(0, 0, 9, 9), () -> {}));
		for (int i = 0; i < 4; i++) {
			ReflectionHelpers.setField(x, "under", i == 0 ? -1 : i == 1 ? 5 : 0);
			all.get(0).hold = i == 3 ? () -> held[0]++ : null;
			stays.run();
			assertEquals(i == 3 ? 1 : 0, held[0]);
		}
		// A view that left tells nothing of its keys, nor of one that is gone.
		View alone = new View(k);
		for (View w : new View[] { alone, v })
			for (int id : new int[] { 0, 5 }) {
				Spoken y = new Spoken(w, () -> all);
				ReflectionHelpers.callInstanceMethod(
					y,
					"send",
					n(id),
					n(android.view.accessibility.AccessibilityEvent.TYPE_VIEW_HOVER_ENTER)
				);
			}
	}

	/** Above the keys, a search hides what was chosen: every line is a result. */
	@Test
	public void theFiltersDuringASearch() throws Exception {
		start(1080);
		for (int filter : new int[] { 0, 1 }) {
			Store.prefs(k).edit().putInt("pickFilter", filter).commit();
			Chooser c = new Chooser(k, k, v.colors, 1080, true);
			View clear = ReflectionHelpers.getField(c, "clear"),
				active = ReflectionHelpers.getField(c, "active");
			for (int seen : new int[] { View.GONE, View.VISIBLE }) {
				if (clear == null) continue;
				clear.setVisibility(seen);
				ReflectionHelpers.callInstanceMethod(c, "fill");
				assertEquals(
					filter + " " + seen,
					filter > 0 && seen == View.GONE ? View.VISIBLE : View.GONE,
					active.getVisibility()
				);
			}
		}
	}

	/** The place read for one width is read again for another. */
	@Test
	public void thePlaceForEachWidth() throws Exception {
		start(1080);
		k.setInputView(fr);
		lay();
		Stage s = (Stage) f(k, "stage");
		Stand one = ReflectionHelpers.callInstanceMethod(s, "stand", n(1080));
		assertSame(one, ReflectionHelpers.callInstanceMethod(s, "stand", n(1080)));
		assertNotSame(one, ReflectionHelpers.callInstanceMethod(s, "stand", n(3000)));
	}

	/** The spell checker reads its words once for a file, and again when another one comes. */
	@Test
	public void theWordsOfTheSpellChecker() throws Exception {
		Speller.lives(null);
		Speller x = Robolectric.buildService(Speller.class).create().get();
		Object first = ReflectionHelpers.callInstanceMethod(x, "lexicon", s("fr"));
		assertSame(first, ReflectionHelpers.callInstanceMethod(x, "lexicon", s("fr")));
		assertNotSame(first, ReflectionHelpers.callInstanceMethod(x, "lexicon", s("en")));
	}

	/** The words of a country are those of the dictionary; what holds no letter stays as it is. */
	@Test
	public void theWordsOfACountry() throws Exception {
		Region r = ReflectionHelpers.callConstructor(
			Region.class,
			s("en"),
			ClassParameter.from(String[].class, new String[] { "colo colou" }),
			ClassParameter.from(String[].class, new String[] { "r" })
		);
		assertEquals(
			"colour",
			ReflectionHelpers.callInstanceMethod(r, "write", s("color"), ClassParameter.from(Letters.class, Tiny.letters()))
		);
		assertEquals(
			"12",
			ReflectionHelpers.callInstanceMethod(r, "write", s("12"), ClassParameter.from(Letters.class, Tiny.letters()))
		);
	}

	/** On an open phone, a page kept as « the menu » by a closed one opens the layouts beside it. */
	@Test
	@Config(qualifiers = "w840dp-h900dp-xhdpi")
	public void theMenuOnceOpen() {
		for (int page : new int[] { Reglages.MENU, Reglages.ROW }) {
			android.os.Bundle b = new android.os.Bundle();
			b.putInt("page", page);
			b.putString("mode", Mode.values()[0].name());
			Reglages a = Robolectric.buildActivity(Reglages.class).setup(b).get();
			assertEquals(
				page == Reglages.MENU ? Reglages.LAYOUTS : page,
				(int) ReflectionHelpers.<Integer>getField(a, "page")
			);
		}
	}

	/** What the menu asks to allow, and what the page of the layouts teaches, follow the settings. */
	@Test
	public void whatTheSettingsOffer() throws Exception {
		for (String id : new String[] { Shared.Defaults.LAYOUT, "board-thumb-fr", "board-nine", "board-pen" })
			for (boolean captures : new boolean[] { false, true }) {
				android.content.Context c = RuntimeEnvironment.getApplication();
				Store.prefs(c).edit().putString("layout", id).putBoolean("captures", captures).commit();
				Reglages a = page();
				assertEquals(
					captures,
					Options.words((View) ReflectionHelpers.getField(a, "menu")).contains("captures d’écran")
				);
				a.show(Reglages.LAYOUTS);
				Big b = Store.layout(c, id).big;
				assertEquals(
					id,
					b != null && b.teaches(),
					Options.words((View) ReflectionHelpers.getField(a, "body")).contains("Apprendre les gestes")
				);
			}
		Shadows.shadowOf(RuntimeEnvironment.getApplication()).grantPermissions(Captures.asked());
		assertFalse(
			"once allowed, nothing to ask",
			Options.words((View) ReflectionHelpers.getField(page(), "menu")).contains("captures d’écran")
		);
	}

	/** The signs of a key held, for the layouts of every kind: those with a gesture, a dead key or nothing there are left out. */
	@Test
	public void theHeldSignsOfEachBoard() {
		Set<Integer> counts = new TreeSet<>();
		List<String> all = new ArrayList<>(
			Arrays.asList(
				"board-nine",
				"board-chords",
				"board-wheel",
				"board-morse-one",
				"board-pen",
				"board-twelve",
				"board-loops"
			)
		);
		android.content.Context c = RuntimeEnvironment.getApplication();
		int some = 0;
		for (Store.Item t : Store.items(c)) if (some++ % 9 == 0) all.add(t.id);
		Reglages a = page();
		for (String id : all) {
			Store.prefs(c).edit().putString("layout", id).commit();
			android.widget.LinearLayout into = new android.widget.LinearLayout(a);
			Ui ui = new Ui(a);
			ui.begin(into);
			new HeldPage(
				ui,
				new Act() {
					void run() {}
				},
				null
			).draw();
			String said = Options.words(into);
			assertFalse(id, said.contains("\u0001"));
			counts.add(said.length());
		}
		assertTrue(counts.toString(), counts.size() > 2);
	}

	/** What the settings say of emojis that are offered but not here yet: nothing, until something is known of them. */
	@Test
	public void theEmojisOnOffer() throws Exception {
		android.content.Context c = RuntimeEnvironment.getApplication();
		String all = Store.asset(c, "emoji-styles.tsv");
		String id = EmojiStyle.sets(c).get(0).id;
		Store.prefs(c).edit().putString(EmojiStyle.STYLE, id).commit();
		for (boolean offered : new boolean[] { false, true }) {
			EmojiStyle.list = offered
				? "https://example.org/" + all.substring(all.indexOf('\n'))
				: "sans adresse" + all.substring(all.indexOf('\n'));
			String said = EmojiStyle.status(c);
			assertEquals(offered, !said.contains("n’a pas ces emojis"));
		}
	}

	/** Two waits at once, of a role and of a letter of the home row: the first one decides when to look again. */
	@Test
	public void theFirstOfTwoWaits() throws Exception {
		start(1080);
		Physical p = (Physical) f(k, "physical");
		Store.prefs(k)
			.edit()
			.putBoolean(Roles.ON, true)
			.putBoolean(HomeKeys.ON, true)
			.putString(Roles.holdKey("caps_lock"), "ctrl")
			.putString(Roles.tapKey("caps_lock"), "enter")
			.commit();
		ShadowLooper.idleMainLooper();
		for (int order = 0; order < 2; order++) {
			k.f.e.clear();
			strike(true, order == 0 ? KeyEvent.KEYCODE_CAPS_LOCK : KeyEvent.KEYCODE_F, order == 0 ? 58 : 33);
			ShadowLooper.idleMainLooper(20, java.util.concurrent.TimeUnit.MILLISECONDS);
			strike(true, order == 0 ? KeyEvent.KEYCODE_F : KeyEvent.KEYCODE_CAPS_LOCK, order == 0 ? 33 : 58);
			ShadowLooper.idleMainLooper(5000, java.util.concurrent.TimeUnit.MILLISECONDS);
			strike(false, KeyEvent.KEYCODE_F, 33);
			strike(false, KeyEvent.KEYCODE_CAPS_LOCK, 58);
			ShadowLooper.idleMainLooper(5000, java.util.concurrent.TimeUnit.MILLISECONDS);
			k.f.e.clear();
			strike(true, KeyEvent.KEYCODE_J, 36);
			strike(false, KeyEvent.KEYCODE_J, 36);
			ShadowLooper.idleMainLooper(5000, java.util.concurrent.TimeUnit.MILLISECONDS);
			assertEquals("nothing stays held", 1, k.f.e.length());
		}
		assertNotNull(p);
	}

	private void strike(boolean pressed, int code, int scan) {
		long now = android.os.SystemClock.uptimeMillis();
		KeyEvent e = new KeyEvent(now, now, pressed ? 0 : 1, code, 0, 0, 1, scan);
		if (pressed) k.onKeyDown(code, e);
		else k.onKeyUp(code, e);
	}

	/** The hand a board is turned to, there and back. */
	@Test
	public void theHandOfTheLesson() throws Exception {
		android.content.Context c = RuntimeEnvironment.getApplication();
		Store.prefs(c).edit().putString("layout", "board-thumb-fr").commit();
		Practice p = Robolectric.buildActivity(Practice.class).setup().get();
		View root = p.findViewById(android.R.id.content);
		for (int i = 0; i < 3; i++) {
			for (int n = 0; n < 9 && labelled(root, "Passer à la main") == null; n++) {
				ReflectionHelpers.setField(p, "stage", 99);
				ReflectionHelpers.callInstanceMethod(p, "end");
			}
			View b = labelled(root, "Passer à la main");
			assertNotNull(Options.words(root), b);
			boolean left = ReflectionHelpers.callInstanceMethod(p, "left");
			b.performClick();
			assertNotEquals(left, ReflectionHelpers.callInstanceMethod(p, "left"));
		}
	}

	private static View labelled(View v, String name) {
		if (
			v instanceof android.widget.TextView &&
			v.hasOnClickListeners() &&
			((android.widget.TextView) v).getText().toString().startsWith(name)
		) return v;
		if (v instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) v).getChildCount(); i++) {
			View found = labelled(((ViewGroup) v).getChildAt(i), name);
			if (found != null) return found;
		}
		return null;
	}

	// ----- Small rules, asked alone -----

	/** How much two words share at their start, one being the start of the other or not. */
	@Test
	public void whatTwoWordsShare() {
		Class<?> tree = ReflectionHelpers.loadClass(getClass().getClassLoader(), "keyboard.Glide$Tree");
		String[][] of = {
			{ "bon", "bonjour", "3" },
			{ "bonjour", "bon", "3" },
			{ "bon", "bal", "1" },
			{ "", "a", "0" },
		};
		for (String[] x : of)
			assertEquals(x[0] + x[1], x[2], "" + ReflectionHelpers.callStaticMethod(tree, "shared", s(x[0]), s(x[1])));
	}

	/** The number of a big key ends with its code, or before its side. */
	@Test
	public void theNumberOfABigKey() {
		String[][] of = {
			{ "k1", "1" },
			{ "k12", "12" },
			{ "k12n", "12" },
		};
		for (String[] x : of)
			assertEquals(x[0], x[1], "" + ReflectionHelpers.callStaticMethod(Big.class, "number", s(x[0])));
	}

	/** One letter wrong in a search: changed, missing, added, or two that changed places; at the end of a word too. */
	@Test
	public void oneLetterWrong() {
		Object[][] of = {
			{ "clavier", "clavier", true },
			{ "clavier", "clav", true },
			{ "clavier", "clqvier", true },
			{ "clavier", "claier", true },
			{ "clavier", "clavvier", true },
			{ "clavier", "calvier", true },
			{ "clavier", "claveir", true },
			{ "clav", "clavi", true },
			{ "clav", "clax", true },
			{ "cl", "clax", false },
			{ "clavier", "zzavier", false },
			{ "cla", "calx", false },
			{ "clavier", "cxyvier", false },
			{ "clavier", "cavxier", false },
		};
		for (Object[] x : of)
			assertEquals(
				x[0] + " " + x[1],
				x[2],
				ReflectionHelpers.callStaticMethod(Finder.class, "begins", s((String) x[0]), s((String) x[1]))
			);
	}

	/** What says nothing under its name has one line. */
	@Test
	public void aLineWithoutAnythingUnderIt() {
		Reglages a = page();
		android.widget.LinearLayout into = new android.widget.LinearLayout(a);
		Ui ui = new Ui(a);
		ui.begin(into);
		String[] said = { "", "dessous" };
		for (String x : said) {
			String all = Options.words(
				ui.entry(
					Icons.SETTINGS,
					"nom",
					x,
					false,
					new Act() {
						void run() {}
					}
				)
			);
			assertTrue(all, all.contains("nom"));
			assertEquals(all, !x.isEmpty(), all.contains("dessous"));
			assertFalse("no empty line: " + all, all.contains("nom  "));
		}
	}

	/** A language chosen, offered and not here yet: nothing is said until it is asked for; without an address, that it is missing. */
	@Test
	public void theWordsOnOffer() {
		android.content.Context c = RuntimeEnvironment.getApplication();
		Store.prefs(c)
			.edit()
			.putBoolean(Predictor.LANGUAGE + "it", true)
			.commit();
		for (boolean offered : new boolean[] { false, true }) {
			Languages.list = (offered ? "https://example.org/" : "sans adresse") + "\nit\tit.gz\t9\t" + "0".repeat(64) + "\n";
			assertEquals(!offered, Languages.status(c, "it").contains("n’a pas ces mots"));
		}
	}

	/** A letter that is nothing once unaccented stands for itself, as the end of a verb too short is no verb. */
	@Test
	public void theRestOfAWord() throws Exception {
		KeySearch k = new KeySearch(
			Tiny.letters(),
			Tiny.rules(),
			Collections.<Vocabulary>emptyList(),
			new UserWords(Tiny.letters(), Tiny.rules())
		);
		for (char[] x : new char[][] {
			{ '\u2019', '\u2019' },
			{ 'é', 'e' },
			{ 'œ', 'o' },
		})
			assertEquals(
				x[1],
				(char) ReflectionHelpers.<Character>callInstanceMethod(k, "plain", ClassParameter.from(char.class, x[0]))
			);
		Vocabulary french = Tiny.french();
		Object verbs = ReflectionHelpers.getField(
			Tiny.engine(french, null, new ArrayList<KeyNeighbours.Key>()),
			"conjugations"
		);
		Map<String, Object> all = ReflectionHelpers.getField(verbs, "languages");
		Object fr = all.get("fr");
		@SuppressWarnings("unchecked")
		ClassParameter<?> in = new ClassParameter<>((Class<Object>) fr.getClass(), fr);
		Object[][] of = {
			{ "parlez", true },
			{ "ez", false },
			{ "ons", false },
			{ "e", false },
			{ "table", false },
		};
		for (Object[] x : of)
			assertEquals(
				"" + x[0],
				x[1],
				ReflectionHelpers.<Boolean>callInstanceMethod(
					verbs,
					"isVerb",
					in,
					ClassParameter.from(Vocabulary.class, french),
					s((String) x[0])
				)
			);
	}

	/** A gesture that would give a capital, where the key has nothing. */
	@Test
	public void theCapitalOfNothing() throws Exception {
		Layout l = Store.layout(RuntimeEnvironment.getApplication(), "board-thumb-fr");
		Board b = l.big.board(0, false);
		int empty = 0;
		for (String[] row : l.rows.values()) Arrays.fill(row, null);
		for (Board.Key key : b.keys) {
			if (key.kind != Board.CHAR) continue;
			Stroke s = new Stroke(100, 100, 20);
			s.to(200, 100);
			s.to(100, 100);
			assertNotEquals(Stroke.SLIDE, s.kind());
			assertNotEquals(Stroke.TAP, s.kind());
			assertNull(l.big.value(l, key, s, 0));
			empty++;
		}
		assertTrue(empty > 0);
	}

	/** Which hand types, on an open phone too; and the letters of the first and of the next stages of a lesson. */
	@Test
	@Config(qualifiers = "w840dp-h900dp-xhdpi")
	public void theLessonOnAnOpenPhone() {
		android.content.Context c = RuntimeEnvironment.getApplication();
		for (String id : new String[] { "board-thumb-fr", "board-nine", "board-morse-one", "board-wheel" }) {
			Store.prefs(c).edit().putString("layout", id).commit();
			Practice p = Robolectric.buildActivity(Practice.class).setup().get();
			ReflectionHelpers.callInstanceMethod(p, "end");
			View b = labelled(p.findViewById(android.R.id.content), "Passer à la main");
			if (b != null) {
				boolean left = ReflectionHelpers.callInstanceMethod(p, "left");
				b.performClick();
				assertNotEquals(left, ReflectionHelpers.callInstanceMethod(p, "left"));
			}
			int most = 0;
			for (int stage = 0; stage < 2; stage++) {
				ReflectionHelpers.setField(p, "stage", stage);
				String[] all = ReflectionHelpers.callInstanceMethod(p, "letters");
				assertTrue(id + stage, all[0].length() >= most);
				most = all[0].length();
			}
		}
	}

	/** Touches learned, then forgotten by the user before they were saved: nothing of them reaches the file. */
	@Test
	public void theTouchesForgotten() {
		android.content.Context c = RuntimeEnvironment.getApplication();
		for (boolean forgotten : new boolean[] { false, true }) {
			Aims.forget(c);
			Aims a = new Aims(c);
			a.at("test");
			a.field(true);
			a.touch("k1", "a", .5f, .5f, .1f, .1f);
			a.settle();
			if (forgotten) Aims.forget(c);
			a.save();
			assertEquals(!forgotten, c.getSharedPreferences(Aims.FILE, 0).contains("test"));
		}
	}
}
