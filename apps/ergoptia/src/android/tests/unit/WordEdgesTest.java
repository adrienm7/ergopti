package keyboard;

import static org.junit.Assert.*;

import ergopti.dictionary.*;
import java.nio.charset.StandardCharsets;
import java.util.*;
import org.junit.*;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.annotation.Config;

/** The words at the edges of what they know: a memory that forgets, a key that is missing, a file that stops too soon. */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 34)
public class WordEdgesTest {

	private static final Rules.Strength NORMAL = Rules.Strength.NORMAL;
	private static Vocabulary french;

	@BeforeClass
	public static void once() throws Exception {
		french = Tiny.french();
	}

	@AfterClass
	public static void enough() {
		french = null;
	}

	private static UserWords memory(int most, int times) throws Exception {
		return new UserWords(
			Tiny.letters(),
			new Rules("[learning]\nmin_times = " + times + "\nmax_entries = " + most + "\nmax_word_length = 30")
		);
	}

	/** The three rows of a French keyboard, and the space bar below. */
	private static List<KeyNeighbours.Key> keys(String without) {
		List<KeyNeighbours.Key> l = new ArrayList<>();
		String[] rows = { "azertyuiop", "qsdfghjklm", "wxcvbn" };
		for (int row = 0; row < rows.length; row++) for (int i = 0; i < rows[row].length(); i++) {
			String s = rows[row].substring(i, i + 1);
			if (!without.contains(s)) l.add(new KeyNeighbours.Key(s, i, row, 1, 1));
		}
		l.add(new KeyNeighbours.Key(" ", 2, 3, 6, 1));
		return l;
	}

	/** A pair forgotten leaves the other words that follow the same one. */
	@Test
	public void onePairOfTwo() throws Exception {
		UserWords l = memory(5, 1);
		l.learn(Tiny.place("un "), "deux");
		l.learn(Tiny.place("un "), "trois");
		for (String w : new String[] { "deux", "trois", "quatre", "cinq" }) l.learn(Tiny.place(""), w);
		assertFalse(l.save(), l.save().contains("un deux"));
		assertTrue(l.save(), l.save().contains("un trois"));
	}

	/** What follows a word is offered once it is a word itself: a file may hold the pair alone. */
	@Test
	public void aPairWithoutItsWord() throws Exception {
		UserWords l = memory(500, 1);
		WordEngine e = Tiny.engine(french, l, keys(""));
		for (String[] g : new String[][] {
			{ "9\t1\tje zorbly", "" },
			{ "9\t1\tje zorbly\n9\t2\tzorbly", "zorbly" },
		}) {
			l.load(g[0]);
			StringBuilder b = new StringBuilder();
			for (WordEngine.Suggestion s : e.suggest(Tiny.place("je zorb"), NORMAL))
				if (s.text.equals("zorbly")) b.append(s.text);
			assertEquals(g[1], b.toString());
		}
	}

	/** A letter without a key of its own has no distance: the word is found without it. */
	@Test
	public void aLetterWithoutAKey() throws Exception {
		for (String without : new String[] { "", "k", "j", "kj" }) {
			WordEngine e = Tiny.engine(french, null, keys(without));
			// Each finger falls in the middle of its key, but the one that wrote « k » for « j ».
			float[] fell = new float[14];
			String typed = "bonkour";
			for (int i = 0; i < typed.length(); i++) for (KeyNeighbours.Key k : keys("")) {
				KeyNeighbours one = new KeyNeighbours(Collections.singletonList(k));
				for (int y = 0; y < 3; y++) for (int x = 0; x < 10; x++) if (
					one.squareFrom(typed.charAt(i), x + .5f, y + .5f) == 0
				) {
					fell[2 * i] = x + .5f;
					fell[2 * i + 1] = y + .5f;
				}
			}
			WordEngine.Correction c = e.correct(Tiny.place(typed), "à", NORMAL, fell);
			assertEquals(without, "bonjour", c == null ? null : c.text);
		}
	}

	/** A finger above the space bar meant a letter, beside it or below it the space. */
	@Test
	public void aroundTheSpaceBar() throws Exception {
		WordEngine e = Tiny.engine(french, null, keys(""));
		Object[][] all = {
			{ 1.8f, 3.5f, true },
			{ 8.2f, 3.5f, true },
			{ 5f, 4.2f, true },
			{ 5f, 2.5f, false },
			{ 5f, 4.6f, false },
			{ 1f, 3.5f, false },
			{ 9f, 3.5f, false },
		};
		for (Object[] g : all) {
			WordEngine.Correction c = e.correct(
				Tiny.place("avecelle"),
				"sont",
				null,
				NORMAL,
				null,
				Collections.singletonList(new Stray(4, (Float) g[0], (Float) g[1], ""))
			);
			boolean pushed =
				e.correct(Tiny.place("avecelle"), "sont", null, NORMAL, null, Collections.<Stray>emptyList()) == null;
			if (pushed) assertEquals(Arrays.toString(g), g[2], c != null && c.text.equals("avec elle"));
			else assertEquals("avec elle", c == null ? null : c.text);
		}
	}

	/** The same context, for the classes that a mark or an unknown word around has. */
	private static String wide(String context) {
		return context.replace(
			"@grammar\n00000000\n",
			"@grammar\n" + String.join("", Collections.nCopies(64, "00")) + "\n"
		);
	}

	/** A coarse word is written only for its own letters held: one that lacks its end is another word. */
	@Test
	public void aCoarseWordCutShort() throws Exception {
		String[][] typed = {
			{ "bonnnard", "bonnard", "bonnard" },
			{ "bonnnarf", "bonnard", null },
		};
		for (String[] g : typed) {
			for (int coarse = 0; coarse < 2; coarse++) {
				WordEngine e = Tiny.engine(
					Tiny.words(Tiny.dictionary("60\tbonnard", "bo\tbonnard", ""), wide(Tiny.context("60:bonnard", "^\t60:0", 0))),
					null,
					keys("")
				);
				if (coarse == 1) e.setCoarse(Collections.singletonMap("fr", Collections.singletonList("bonnard")));
				WordEngine.Correction c = e.correct(Tiny.place(g[0]), "est", Rules.Strength.EAGER, null);
				assertEquals(g[0] + coarse, coarse == 1 ? g[2] : g[1], c == null ? null : c.text);
			}
		}
	}

	/** In a language whose nouns have capitals, a possessive inside a sentence stays as it is. */
	@Test
	public void anApostropheInACapital() throws Exception {
		Vocabulary german = Tiny.words(
			Tiny.dictionary("60\tist", "is\tist", "").replace("@language fr", "@language de"),
			// The classes the German rules of the genders ask, so that the engine takes these words.
			wide(Tiny.context("60:ist", "^\t60:0", 0))
				.replace("@language fr", "@language de")
				.replace("@nouns\n", "@nouns\nf\t0\np\t0\nm\t0\nn\t0\n")
		);
		WordEngine e = Tiny.engine(german, null, keys(""));
		for (String s : new String[] { "das ist Andreas’", "das ist Zorblas’x", "das ist zorblas’x" })
			assertNull(s, e.correct(Tiny.place(s), "und", NORMAL, null));
	}

	/** A file cut in the middle of its first lines, or without its words, is refused. */
	@Test
	public void aFileThatStops() throws Exception {
		String words = Tiny.dictionary("60\tdes", "de\tdes", ""),
			context = Tiny.context("60:des", "^\t60:0", 0);
		assertNotNull(Tiny.words(words, context));
		String[][] all = {
			{ words.substring(0, words.indexOf("fr\n") + 2), context, "" },
			{ words.replace("@frequent\n", ""), context, "frequent" },
			{ words, context.replace("@words\n", ""), "words" },
			{ words, context.replace("@pairs\n", ""), "pairs" },
			{ words, context.substring(0, context.indexOf("@format 3") + 9), "" },
		};
		for (String[] g : all)
			try {
				Tiny.words(g[0], g[1]);
				fail("read: " + g[2]);
			} catch (IllegalArgumentException e) {
				assertTrue(e.getMessage(), e.getMessage().contains(g[2]));
			}
	}

	/** Every word is told once, those with a score and those only listed. */
	@Test
	public void everyWordIsToldOnce() throws Exception {
		Vocabulary v = Tiny.words(
			Tiny.dictionary("60\tdes", "de\tdes  dette\nzo\tzone", ""),
			Tiny.context("60:des", "^\t60:0", 0)
		);
		List<String> told = new ArrayList<>();
		v.each((text, score) -> told.add(text + score));
		assertEquals("[des60, dette0, zone0]", told.toString());
	}

	// ----- Keys of several letters -----

	private static List<String> found(KeySearch s, String before, String... keys) throws Exception {
		s.clear();
		for (String k : keys) s.add(k);
		List<String> l = new ArrayList<>();
		for (KeySearch.Found f : s.words(Tiny.place(before), 9)) l.add((f.whole ? "" : "+") + f.text);
		return l;
	}

	/** An accent chosen is asked for; what the user writes counts more, once it was written enough. */
	@Test
	public void whatTheKeysMean() throws Exception {
		Vocabulary v = Tiny.words(
			Tiny.dictionary("60\tde\n59\tdé\n40\tété\n30\tetes", "de\tde dé\net\tété etes", ""),
			Tiny.context("60:de\n59:dé\n40:été\n30:etes", "^\t60:0", 0)
		);
		UserWords l = memory(500, 2);
		KeySearch s = new KeySearch(Tiny.letters(), Tiny.rules(), Collections.singletonList(v), l);
		assertEquals("[de, dé]", found(s, "", "def", "def").toString());
		assertEquals("[dé]", found(s, "", "def", "é").toString());
		assertEquals("« l’ » is no word here", "[]", found(s, "", "jkl", "def").toString());
		for (int i = 0; i < 40; i++) l.learn(Tiny.place(""), "dé");
		l.learn(Tiny.place(""), "fee");
		assertEquals("[dé, de]", found(s, "", "def", "def").toString());
		assertEquals("written once", "[]", found(s, "", "def", "def", "def").toString());
		l.learn(Tiny.place(""), "fee");
		assertEquals("[fee]", found(s, "", "def", "def", "def").toString());
		assertEquals("[]", found(s, "", "def", "def", "def", "def").toString());
		s.remove();
		assertEquals(3, s.size());
	}

	/** The same place in the text, with other letters typed. */
	@Test
	public void otherLettersInTheSamePlace() throws Exception {
		WordEngine e = Tiny.engine(french, null, keys(""));
		List<String> a = new ArrayList<>(),
			b = new ArrayList<>();
		for (WordEngine.Suggestion x : e.suggest(Tiny.place("je suis cont"), NORMAL)) a.add(x.text);
		for (WordEngine.Suggestion x : e.suggest(
			org.robolectric.util.ReflectionHelpers.<Context>callInstanceMethod(
				Tiny.place("je suis "),
				"typing",
				org.robolectric.util.ReflectionHelpers.ClassParameter.from(String.class, "cont")
			),
			NORMAL
		))
			b.add(x.text);
		assertFalse(a.isEmpty());
		assertEquals(a, b);
	}

	private static WordEngine two(boolean guarded) throws Exception {
		WordEngine e = new WordEngine(
			Tiny.letters(),
			Tiny.rules(),
			Arrays.asList(french, french),
			guarded ? Arrays.asList(french) : Collections.<Vocabulary>emptyList(),
			new KeyNeighbours(keys("")),
			new UserWords(Tiny.letters(), Tiny.rules())
		);
		e.grammar(true);
		return e;
	}

	/** A verb agrees with its subject, whether a dictionary guards it or not; the same language twice changes nothing. */
	@Test
	public void aVerbAgreesInTwoLanguages() throws Exception {
		for (boolean guarded : new boolean[] { false, true }) {
			WordEngine.Correction c = two(guarded).correct(Tiny.place("tu a"), "mangé", NORMAL, null);
			assertNotNull("" + guarded, c);
			assertEquals("as", c.text);
		}
	}

	/** « ne vous mange »: what stands before « vous » is too short to be a verb, whatever its end. */
	@Test
	public void aShortWordIsNoVerb() throws Exception {
		WordEngine e = two(true);
		for (String before : new String[] { "e", "te", "es", "er", "ait", "ons", "ez", "ent", "a" }) {
			WordEngine.Correction c = e.correct(Tiny.place(before + " vous chante"), "bien", NORMAL, null);
			if (c != null) assertEquals(before, "chantez", c.text);
		}
	}

	/** A letter that is two once unaccented has no touch of its own: the word is found as if none was known. */
	@Test
	public void theTouchesOfADoubleLetter() throws Exception {
		WordEngine e = Tiny.engine(french, null, keys(""));
		for (String typed : new String[] { "manœuvrr", "sœurrs", "zœxkqvwt", "manœxtre" }) {
			float[] fell = new float[2 * typed.length()];
			Arrays.fill(fell, 1);
			WordEngine.Correction a = e.correct(Tiny.place(typed), null, NORMAL, null),
				b = e.correct(Tiny.place(typed), null, NORMAL, fell);
			if (a != null && b != null) assertEquals(typed, a.text, b.text);
		}
	}

	/** Two words, or signs no word holds, have no score of their own as the form of a verb. */
	@Test
	public void theScoreOfAForm() throws Exception {
		WordEngine e = Tiny.engine(french, null, keys(""));
		Integer never = org.robolectric.util.ReflectionHelpers.getStaticField(WordEngine.class, "NEVER");
		for (String x : new String[] { "à la", "\u4e00" })
			assertEquals(
				never,
				org.robolectric.util.ReflectionHelpers.callInstanceMethod(
					e,
					"formScore",
					org.robolectric.util.ReflectionHelpers.ClassParameter.from(List.class, new ArrayList<>(placesOf(e))),
					org.robolectric.util.ReflectionHelpers.ClassParameter.from(String.class, x)
				)
			);
	}

	private static List<Object> placesOf(WordEngine e) throws Exception {
		Class<?> place = Class.forName("ergopti.dictionary.WordEngine$Place");
		for (java.lang.reflect.Constructor<?> c : place.getDeclaredConstructors()) {
			Class<?>[] of = c.getParameterTypes();
			boolean inner = of[0] == WordEngine.class;
			if (
				of.length != (inner ? 4 : 3) || of[of.length - 2] != Context.class || of[of.length - 1] != Map.class
			) continue;
			c.setAccessible(true);
			Object[] with = inner
				? new Object[] { e, french, Tiny.place(""), Collections.emptyMap() }
				: new Object[] { french, Tiny.place(""), Collections.emptyMap() };
			return Collections.singletonList(c.newInstance(with));
		}
		throw new AssertionError(Arrays.toString(place.getDeclaredConstructors()));
	}
}
