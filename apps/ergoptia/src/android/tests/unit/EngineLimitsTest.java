package keyboard;

import ergopti.dictionary.*;
import java.nio.charset.StandardCharsets;
import java.util.*;
import org.junit.*;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.annotation.Config;

/**
 * The word engine at its limits, as EngineLimitsTests, EngineDataTests and UserWordsTests hold the one of iOS to them:
 * damaged data, a text that holds no word, a word nobody may offer, and a full memory.
 */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 34)
public class EngineLimitsTest {

	private static final Rules.Strength NORMAL = Rules.Strength.NORMAL,
		EAGER = Rules.Strength.EAGER,
		QUIET = Rules.Strength.QUIET;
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

	private static WordEngine french(UserWords user, List<KeyNeighbours.Key> keys) throws Exception {
		return Tiny.engine(french, user, keys);
	}

	private static WordEngine french() throws Exception {
		return french(null, new ArrayList<KeyNeighbours.Key>());
	}

	/** The three rows of an English keyboard, « ; » beside « l », and the space bar below. */
	private static List<KeyNeighbours.Key> qwerty() {
		List<KeyNeighbours.Key> l = new ArrayList<>();
		String[] rows = { "qwertyuiop", "asdfghjkl;", "zxcvbnm,./" };
		float[] from = { 0, .25f, .75f };
		for (int row = 0; row < rows.length; row++) for (int i = 0; i < rows[row].length(); i++) l.add(
			new KeyNeighbours.Key(rows[row].substring(i, i + 1), i + from[row], row, 1, 1)
		);
		l.add(new KeyNeighbours.Key(" ", 2.5f, 3, 5, 1));
		return l;
	}

	private static String text(WordEngine.Correction c) {
		return c == null ? null : c.text;
	}

	private static String correct(WordEngine e, String before, String next, Rules.Strength how) throws Exception {
		return text(e.correct(Tiny.place(before), next, how, null));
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

	/** The endings of a verb have a form for each person. */
	@Test
	public void aConjugationIsWhole() throws Exception {
		String toml = Tiny.read("languages/context.toml"),
			cut = toml.replace("\"suis es est sommes êtes sont /", "\"suis es est sommes êtes /");
		Assert.assertNotEquals(toml, cut);
		Vocabulary v = Tiny.words(Tiny.dictionary("50\tmot", "mo\tmot", ""), Tiny.context("60:mot", "^\t60:0", 0));
		refused("one form for each of 6 persons", () ->
			new WordEngine(
				Tiny.letters(),
				new Rules(cut),
				Collections.singletonList(v),
				Collections.singletonList(v),
				new KeyNeighbours(new ArrayList<KeyNeighbours.Key>()),
				new UserWords(Tiny.letters(), Tiny.rules())
			)
		);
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
	public void whatIsNoWordIsNotLearned() throws Exception {
		UserWords l = memory(5000, 5, 1);
		for (String t : new String[] { "", "a1", "日本", "abcdef" }) {
			type(l, "je ", t);
			l.keep(t);
		}
		Assert.assertEquals("[]", l.words().toString());
		type(l, "je ", "abcde");
		Assert.assertEquals("1\t1\tabcde\n1\t2\tje abcde\n", l.save());
		type(l, "longueur ", "ab");
		Assert.assertFalse("the word before is too long as well", l.save().contains("longueur"));
	}

	/** The least typed goes first, then the oldest: a pair as well as a word. */
	@Test
	public void theLeastUsedGoesFirst() throws Exception {
		UserWords l = memory(3, 30, 1);
		for (String w : new String[] { "un", "un", "deux", "trois" }) type(l, "", w);
		Assert.assertEquals("[deux, trois, un]", l.words().toString());
		type(l, "", "quatre");
		Assert.assertEquals("« deux » is the oldest of those typed once", "[quatre, trois, un]", l.words().toString());
		type(l, "un ", "un");
		Assert.assertEquals("the pair took the place of « trois »", "[quatre, un]", l.words().toString());
		type(l, "un ", "quatre");
		Assert.assertEquals("2\t8\tquatre\n3\t6\tun\n1\t9\tun quatre\n", l.save());
	}

	@Test
	public void aForgottenWordLeavesNoPair() throws Exception {
		UserWords l = memory(4, 30, 1);
		for (String[] p : new String[][] {
			{ "un ", "deux" },
			{ "deux ", "trois" },
			{ "un ", "trois" },
		})
			type(l, p[0], p[1]);
		l = memory(5000, 30, 1);
		for (String[] p : new String[][] {
			{ "un ", "deux" },
			{ "deux ", "trois" },
			{ "un ", "trois" },
		})
			type(l, p[0], p[1]);
		l.forget("a1");
		l.forget("quatre");
		Assert.assertEquals("[deux, trois]", l.words().toString());
		l.forget("Deux");
		Assert.assertEquals("[trois]", l.words().toString());
		Assert.assertFalse(l.save().contains("deux"));
		Assert.assertTrue(l.save().contains("un trois"));
		l.forget("trois");
		Assert.assertEquals("", l.save());
		type(l, "un ", "deux");
		l.clear();
		Assert.assertEquals("", l.save());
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
	}

	/** Each doubling of the times brings a word forward, up to a limit. */
	@Test
	public void aWordTypedOftenComesFirst() throws Exception {
		UserWords l = memory(5000, 30, 2);
		for (int i = 0; i < 4; i++) type(l, "", "zorbla");
		for (int i = 0; i < 200; i++) type(l, "", "zorblo");
		for (int i = 0; i < 90; i++) type(l, "", "zorblu");
		type(l, "", "zorbly");
		StringBuilder b = new StringBuilder();
		for (WordEngine.Suggestion s : french(l, new ArrayList<KeyNeighbours.Key>()).suggest(Tiny.place("zorb"), NORMAL))
			b.append(s.text).append(' ');
		Assert.assertTrue(b.toString(), b.toString().indexOf("zorblo") < b.toString().indexOf("zorbla"));
		Assert.assertTrue(b.toString(), b.toString().indexOf("zorblu") < b.toString().indexOf("zorbla"));
		Assert.assertFalse(b.toString(), b.toString().contains("zorbly"));
	}

	// ----- Offers -----

	@Test
	public void nothingIsOfferedForWhatIsNoWord() throws Exception {
		WordEngine e = french();
		for (String t : new String[] { "l’’", "je 日", "je bOn" })
			Assert.assertTrue(t, e.suggest(Tiny.place(t), NORMAL).isEmpty());
		Assert.assertTrue(e.nextLetters(Tiny.place("je 日")).isEmpty());
		Assert.assertTrue(e.alternatives(Tiny.place("je "), 3).isEmpty());
		Map<Character, Float> first = e.nextLetters(Tiny.place("je b"));
		Assert.assertTrue(first.size() > 5);
		Assert.assertEquals("counted once", first, e.nextLetters(Tiny.place("je b")));
		Assert.assertNotEquals(first, e.nextLetters(Tiny.place("je c")));
	}

	/** A word that is never offered is written by no correction either; held too long, it is the user's own. */
	@Test
	public void aWordNeverOffered() throws Exception {
		WordEngine e = french();
		Assert.assertEquals("règle", correct(e, "Ma regle", null, NORMAL));
		e.setCoarse(Collections.singletonMap("fr", Arrays.asList("règle", "maison", "zut")));
		Assert.assertNull(correct(e, "Ma regle", null, NORMAL));
		Assert.assertEquals("des bananes", correct(e, "Je mange desbananes", null, NORMAL));
		Assert.assertNotEquals("maison", correct(e, "La maisno", null, NORMAL));
		Assert.assertEquals("maison", correct(e, "La maisoonn", null, NORMAL));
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

	@Test
	public void whatIsLeftAsItIs() throws Exception {
		WordEngine e = french();
		for (String t : new String[] { "il fait brrr", "je dis pfff", "il fait vrrrrr", "il fait hmmmmm" })
			Assert.assertNull(t, correct(e, t, Context.START, EAGER));
		UserWords l = new UserWords(Tiny.letters(), Tiny.rules());
		Assert.assertNotNull(correct(french(l, new ArrayList<KeyNeighbours.Key>()), "la maisno", "est", EAGER));
		for (int i = 0; i < 5; i++) type(l, "", "maisno");
		Assert.assertNull(correct(french(l, new ArrayList<KeyNeighbours.Key>()), "la maisno", "est", EAGER));
	}

	/** « manges-tu » asks: « tu » is not the subject of what follows. */
	@Test
	public void aQuestionHasItsSubjectAfterItsVerb() throws Exception {
		WordEngine e = french();
		Assert.assertEquals("as", correct(e, "alors tu a", "fait", NORMAL));
		Assert.assertNull(correct(e, "alors manges tu a", "fait", NORMAL));
	}

	/** Of two letters that may be doubled by mistake, none says which: the word is left as it is. */
	@Test
	public void twoDoubledLettersAreNotGuessed() throws Exception {
		WordEngine two = Tiny.engine(
				Tiny.dictionary("60\tballote balotte", "ba\tballote balotte", ""),
				Tiny.context("60:mot", "^\t60:0", 2)
			),
			one = Tiny.engine(Tiny.dictionary("60\tballote", "ba\tballote", ""), Tiny.context("60:mot", "^\t60:0", 1));
		Assert.assertNull(correct(two, "mot ballotte", null, QUIET));
		Assert.assertEquals("ballote", correct(one, "mot ballotte", null, QUIET));
	}

	/** « cote » is « coté » or « cotes »: what a list alone says of the first weighs less than the word seen there. */
	@Test
	public void aFormSeenThereIsLikelierThanAnAccentOnlyListed() throws Exception {
		WordEngine e = Tiny.engine(
			Tiny.dictionary("60\tcotes", "co\tcote cotes", "cote\tcoté"),
			Tiny.context("70:les est\n60:cotes\n0:cote", "^\t60:0\n0\t80:2\n2\t80:1", 0)
		);
		Assert.assertEquals("cotes", correct(e, "les cote", "est", EAGER));
	}

	@Test
	public void twoWordsAreOneAfterAMark() throws Exception {
		WordEngine e = french();
		Assert.assertEquals("maintenant", text(e.join(Tiny.place("oui, maint enant"), null, NORMAL)));
		Assert.assertNull(e.join(Tiny.place("un bon jour"), "de", QUIET));
		Assert.assertNull("no word stands before", e.join(Tiny.place("jour"), null, NORMAL));
	}

	/** « ;e suis »: the finger missed a letter for the sign beside it. */
	@Test
	public void aSignInThePlaceOfALetter() throws Exception {
		WordEngine e = french(null, qwerty());
		Assert.assertEquals("là", text(e.mend("il est ;à", "bas", EAGER, null)));
		for (String t : new String[] { "q.", "ï.", "日'", "😀;a", "日;a" })
			Assert.assertNull(t, e.mend(t, "bas", EAGER, null));
	}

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
}
