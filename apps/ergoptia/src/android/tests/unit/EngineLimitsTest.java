package keyboard;

import ergopti.dictionary.*;
import java.nio.charset.StandardCharsets;
import java.util.*;
import org.junit.*;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.annotation.Config;

/**
 * The word engine at its limits, beside what every engine answers alike (the limits of context.cases.json): the
 * reasons of a refusal, two words of text alone, and what only the phones ask.
 */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 34)
public class EngineLimitsTest {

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

	private interface Reading {
		void run() throws Exception;
	}

	private static void refused(String reason, Reading what) throws Exception {
		try {
			what.run();
		} catch (IllegalArgumentException e) {
			Assert.assertTrue(e.getMessage() + " without " + reason, e.getMessage().contains(reason));
			return;
		}
		Assert.fail("not refused: " + reason);
	}

	private static WordEngine french() throws Exception {
		return Tiny.engine(french, null, new ArrayList<KeyNeighbours.Key>());
	}

	private static String corrected(WordEngine e, Context at, String next) {
		WordEngine.Correction made = e.correct(at, next, NORMAL, null);
		return made == null ? null : made.text;
	}

	// ----- The data -----

	@Test
	public void damagedTextsAreRefused() throws Exception {
		for (String line : new String[] { "é", "é É", "é É e x", "ab É e", "é AB e" })
			refused("charset.txt: malformed line « " + line + " »", () -> new Letters(line));
		Letters letters = new Letters("a A a\né É e");
		Assert.assertEquals("", letters.write("", Letters.Shape.TITLE));
		Assert.assertEquals("Éa", letters.write("éa", Letters.Shape.TITLE));
		Assert.assertEquals("ÉA", letters.write("éa", Letters.Shape.UPPER));
		refused("context.toml: « a »", () -> new Rules("[t]\na"));
		Rules rules = new Rules("[t]\na = many\nb = 3\n# c = 4");
		Assert.assertEquals(3, rules.number("t.b"));
		refused("context.toml: t.c is missing", () -> rules.number("t.c"));
		refused("many", () -> rules.number("t.a"));
	}

	private static String changed(String text, String old, String made) {
		Assert.assertTrue(old, text.contains(old));
		return text.replace(old, made);
	}

	@Test
	public void damagedWordsAreRefused() throws Exception {
		String words = Tiny.dictionary("50\tmot", "mo\tmot", ""),
			context = Tiny.context("60:mot", "^\t60:0", 0);
		Assert.assertTrue(Tiny.words(words, context).knows("mot"));
		Assert.assertFalse(Tiny.words(words, context).knows(""));
		refused("the context of en beside the words of fr", () ->
			Tiny.words(words, changed(context, "@language fr", "@language en"))
		);
		refused("word data of another format", () -> Tiny.words(changed(words, "@format 1", "@format 9"), context));
		refused("word data of another format", () -> Tiny.words(words, changed(context, "@format 2", "@format 9")));
		refused("word data without @language", () -> Tiny.words(changed(words, "@language fr", "@tongue fr"), context));
		refused("3 classes for 1 words of fr", () ->
			Tiny.words(words, changed(context, "@classes\n00", "@classes\n000000"))
		);
		refused("cut short: no @triples after @pairs", () -> Tiny.words(words, changed(context, "@triples", "@others")));
		refused("prepared words of another version", () ->
			new Vocabulary(java.nio.ByteBuffer.allocate(64), Tiny.letters())
		);
	}

	/** Every word once: the likely ones with their score, those of the list alone without, a very long one too. */
	@Test
	public void everyWordOnce() throws Exception {
		StringBuilder longest = new StringBuilder("mo");
		while (longest.length() < 300) longest.append('x');
		StringBuilder marks = new StringBuilder(Tiny.dictionary("70\tmotte", "mo\tmot motte moule " + longest, ""));
		for (int i = 0; i < 20; i++) marks.append("@more").append(i).append('\n');
		Vocabulary v = Tiny.words(marks.toString(), Tiny.context("60:mot", "^\t60:0", 1));
		Map<String, Integer> found = new HashMap<>();
		v.each((word, score) -> Assert.assertNull(word + " twice", found.put(word, score)));
		Assert.assertEquals(new HashSet<>(Arrays.asList("mot", "motte", "moule", longest.toString())), found.keySet());
		Assert.assertEquals(70, (int) found.get("motte"));
		Assert.assertEquals(0, (int) found.get("moule"));
		Assert.assertTrue(v.knows(longest.toString()));
		Assert.assertFalse(v.knows("moulx"));
	}

	// ----- What the user taught -----

	private static UserWords memory(int most, int longest, int times) throws Exception {
		return new UserWords(
			Tiny.letters(),
			new Rules("[learning]\nmin_times = " + times + "\nmax_entries = " + most + "\nmax_word_length = " + longest)
		);
	}

	private static void type(UserWords to, String before, String word) throws Exception {
		to.learn(Tiny.place(before), word);
	}

	@Test
	public void theMemoryComesBackAsItWas() throws Exception {
		UserWords l = memory(5000, 30, 2);
		type(l, "je ", "vois");
		l.keep("Zorblax");
		String saved = l.save();
		Assert.assertTrue(saved, saved.contains("\tzorblax\tkept\n"));
		UserWords again = memory(5000, 30, 2);
		again.load(saved);
		Assert.assertEquals(saved, again.save());
		Assert.assertTrue(again.isKept("zorblax") && again.knows("zorblax"));
		Assert.assertFalse(again.isKept("vois") || again.knows("vois"));
		again.setMinTimes(1);
		Assert.assertTrue(again.knows("vois"));
		refused("at least once", () -> again.setMinTimes(0));
		for (String bad : new String[] { "1\t2", "1\t2\tmot\tother", "1\t2\tmot\tkept\tx" })
			refused("malformed", () -> again.load("1\t1\tbon\n" + bad));
		for (String bad : new String[] { "x\t2\tmot", "1\tx\tmot" }) refused("x", () -> again.load(bad));
		again.clear();
		Assert.assertEquals("", again.save());
	}

	// ----- Offers -----

	@Test
	public void theLettersToComeAreTheSameTwice() throws Exception {
		WordEngine e = french();
		Map<Character, Float> first = e.nextLetters(Tiny.place("je b"));
		Assert.assertTrue(first.size() > 5);
		Assert.assertEquals("counted once", first, e.nextLetters(Tiny.place("je b")));
		Assert.assertNotEquals(first, e.nextLetters(Tiny.place("je c")));
	}

	@Test
	public void aWordThatLacksItsAccents() throws Exception {
		WordEngine e = french();
		Assert.assertTrue(e.lacksAccents("regle"));
		for (String w : new String[] { "règle", "maison", "la", "ou" }) Assert.assertFalse(w, e.lacksAccents(w));
		Assert.assertEquals("[fr]", e.languagesOf("maison").toString());
		Assert.assertEquals("[]", e.languagesOf("maisno").toString());
		Assert.assertEquals("[]", e.languagesOf(null).toString());
	}

	// ----- Corrections -----

	// ----- Keys -----

	/** A key that writes several signs at once, or none, is beside nothing; the habit of a finger moves where one is aimed at. */
	@Test
	public void keysOfOneLetterOnly() {
		KeyNeighbours.Key a = new KeyNeighbours.Key("a", 0, 0, 1, 1),
			b = new KeyNeighbours.Key("b", 1, 0, 1, 1),
			both = new KeyNeighbours.Key("ab", 0, 1, 1, 1);
		KeyNeighbours keys = new KeyNeighbours(Arrays.asList(both, a, b));
		Assert.assertTrue(keys.touching('a', 'b') && keys.touching('b', 'a'));
		Assert.assertFalse(keys.touching('a', 'c') || keys.touching('c', 'a') || keys.besideSpace('a'));
		Assert.assertEquals(0, keys.squareFrom('a', .5f, .5f), 0);
		Assert.assertEquals(-1, keys.squareFrom('z', .5f, .5f), 0);
		keys = new KeyNeighbours(Arrays.asList(a.aimed(.25f, -.25f)));
		Assert.assertEquals(0, keys.squareFrom('a', .75f, .25f), 0);
		Assert.assertEquals(.125f, keys.squareFrom('a', .5f, .5f), 0);
	}

	@Test
	public void whatIsListed() throws Exception {
		WordEngine e = Tiny.engine(Tiny.dictionary("60\tcoeur", "co\tcoeur", ""), Tiny.context("60:des", "^\t60:0", 1));
		Assert.assertTrue(e.isListed("cœur") && e.isListed("coeur"));
		Assert.assertFalse(e.isListed("cœurs"));
	}

	/** Two words are enough for a subject right before its verb; what stands further away is unknown, and opens nothing. */
	@Test
	public void twoWordsOfText() throws Exception {
		WordEngine e = french();
		Assert.assertEquals("as", corrected(e, new Context("", "tu", "a"), "fait"));
		Assert.assertEquals("parle", corrected(e, new Context("il", "me", "parles"), "fort"));
		Assert.assertNull(corrected(e, new Context("", "me", "parle"), "fort"));
		Assert.assertEquals("bonjour", e.join(new Context("", "bon", "jour"), "tout", NORMAL).text);
		// Only two pieces of letters, the last in lower case, are one word cut in two.
		for (String[] two : new String[][] {
			{ "bon", "" },
			{ "bon", "j0ur" },
			{ "bon", "Jour" },
			{ "bon", "j’our" },
			{ "3", "jour" },
			{ "b’on", "jour" },
		})
			Assert.assertNull(two[0] + " " + two[1], e.join(new Context("", two[0], two[1]), "tout", NORMAL));
	}
}
