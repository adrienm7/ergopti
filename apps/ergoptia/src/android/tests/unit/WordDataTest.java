package keyboard;

import ergopti.dictionary.Context;
import ergopti.dictionary.KeyNeighbours;
import ergopti.dictionary.Letters;
import ergopti.dictionary.Rules;
import ergopti.dictionary.Stray;
import ergopti.dictionary.UserWords;
import ergopti.dictionary.Vocabulary;
import ergopti.dictionary.WordEngine;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.util.Collections;
import java.util.List;
import java.util.Map;
import java.util.TreeMap;
import org.junit.Assert;
import org.junit.Test;

/** The word data of a language: what a damaged file does, and every word one after the other. */
public class WordDataTest {

	private static final Path CATALOG = Paths.get(System.getProperty("ergopti.dictionary"), "catalog");
	/** Three words that may be offered, one the dictionary scores and one it only lists. */
	private static final String WORDS =
		"# words\n@format 1\n@language fr\n@frequent\n40\tmurs\n@lexicon\nmu\tmur muret murs\n@accents\n@completions\n@end\n";
	private static final int CLASSES = 5;
	private static final int POSITIONS = 4;

	private static String repeated(String text, int times) {
		return String.join("", Collections.nCopies(times, text));
	}

	private static String context(String classes, String grammar) {
		return context(classes, grammar, NOUNS);
	}

	private static String context(String classes, String grammar, String nouns) {
		return (
			"# context\n@format 3\n@language fr\n@count 3\n@words\n60:le un\n50:mur\n@pairs\nle\t70:2\n@triples\n" +
			classes +
			grammar +
			nouns +
			"@end\n"
		);
	}

	/** « mur » is a noun of class m, and « murs » of class p. */
	private static final String NOUNS = "@nouns\nm\t2\np\t3\n";

	private static final String GRAMMAR = "@grammar\n" + repeated("00", POSITIONS * CLASSES * CLASSES) + "\n";

	private static Letters letters() throws IOException {
		return new Letters(text(CATALOG.resolve("common/charset.txt")));
	}

	private static String text(Path p) throws IOException {
		return new String(Files.readAllBytes(p), StandardCharsets.UTF_8);
	}

	private static Vocabulary words(String context) throws IOException {
		return new Vocabulary(WORDS.getBytes(StandardCharsets.UTF_8), context.getBytes(StandardCharsets.UTF_8), letters());
	}

	/** Every word comes once, with its score; one the dictionary only lists has none. */
	@Test
	public void eachWord() throws IOException {
		Vocabulary read = words(context("@classes\n04040404\n", GRAMMAR));
		ByteArrayOutputStream file = new ByteArrayOutputStream();
		read.write(file);
		for (Vocabulary v : new Vocabulary[] { read, new Vocabulary(ByteBuffer.wrap(file.toByteArray()), letters()) }) {
			Map<String, Integer> found = new TreeMap<String, Integer>();
			v.each((word, score) -> Assert.assertNull(word + " twice", found.put(word, score)));
			Assert.assertEquals("{le=60, mur=50, muret=0, murs=40, un=60}", found.toString());
		}
	}

	/** A file of before the kinds of words, or one cut short, is refused: it is then downloaded again. */
	@Test
	public void damaged() {
		for (String[] g : new String[][] {
			{ "", "", NOUNS },
			{ "@classes\n04040404\n", "", NOUNS },
			{ "@classes\n040404\n", GRAMMAR, NOUNS },
			{ "@classes\n04040404\n", "@grammar\n0000\n", NOUNS },
			{ "@classes\n04040404\n", GRAMMAR, "" },
			{ "@classes\n04040404\n", GRAMMAR, "@nouns\nmf\t2\n" },
			{ "@classes\n04040404\n", GRAMMAR, "@nouns\nm\t4\n" },
			{ "@classes\n04040404\n", GRAMMAR, "@nouns\nm\n" },
			{ "@classes\n04040404\n", GRAMMAR, "@nouns\n" + "abcdefghi".replaceAll(".", "$0\t1\n") },
		})
			Assert.assertThrows(g[0] + g[1] + g[2], IllegalArgumentException.class, () -> words(context(g[0], g[1], g[2])));
		String former = context("@classes\n04040404\n", GRAMMAR).replace("@format 3", "@format 2");
		Assert.assertThrows("format 2", IllegalArgumentException.class, () -> words(former));
	}

	private static WordEngine engine(String language, String folder, UserWords user, Rules rules) throws IOException {
		Letters letters = letters();
		List<Vocabulary> all = Collections.singletonList(
			new Vocabulary(
				Files.readAllBytes(CATALOG.resolve("common/dictionaries/" + language + ".txt")),
				Files.readAllBytes(CATALOG.resolve("languages/" + folder + "/context.txt")),
				letters
			)
		);
		KeyNeighbours none = new KeyNeighbours(Collections.<KeyNeighbours.Key>emptyList());
		return new WordEngine(letters, rules, all, all, none, user);
	}

	private static Rules rules() throws IOException {
		return new Rules(text(CATALOG.resolve("languages/context.toml")));
	}

	private static String corrected(WordEngine engine, String language, String before, String next) throws IOException {
		Context at = Context.of(before, rules().elisions(language), letters());
		WordEngine.Correction made = engine.correct(at, next, Rules.Strength.NORMAL, null);
		return made == null ? null : made.text;
	}

	private static String joined(WordEngine engine, String before) throws IOException {
		Context at = Context.of(before, rules().elisions("fr"), letters());
		WordEngine.Correction made = engine.join(at, Context.START, Rules.Strength.NORMAL);
		return made == null ? null : made.text;
	}

	/** What the words around tell, on the real data: before the next word is known, once it is, and at the end. */
	@Test
	public void around() throws IOException {
		WordEngine french = engine("fr", "french", new UserWords(letters(), rules()), rules());
		for (String[] g : new String[][] {
			{ "j’ai manger", null, null },
			{ "j’ai manger", Context.START, "mangé" },
			{ "vous aver", "raison", "avez" },
			{ "elle ma", "dit", "m’a" },
			{ "le 3 ma", "dit", "m’a" },
			{ "vous parlez", "allemand", null },
			{ "je ne dais", "pas", "sais" },
			{ "lecole", "est", "l’école" },
			{ "le restorant", "est", "restaurant" },
			{ "Restorant", "est", "Restaurant" },
			{ "Farris", "est", null },
			{ "je pense que", "il", null },
			{ "desue", "que", "déçue" },
			{ "aujourd’hui", "il", null },
			{ "AUJOURD’HIU", "il", null },
			{ "", "il", null },
			{ "brrr", "il", null },
			{ "vous avez manger", "une", "mangé" },
			{ "as-tu manger", "du", "mangé" },
			{ "tu ne mange", "pas", "manges" },
			{ "tu mange", "quoi", "manges" },
			{ "suis-je venues", "au", null },
			{ "les voiture", "son", "voitures" },
			{ "on les torture", "avec", null },
			{ "elle est parti", "hier", "partie" },
			{ "la voitures", "rouge", "voiture" },
			{ "la mer", "rouge", null },
			{ "la mortes", "saison", "mort" },
			{ "un gouts", "amer", "gout" },
			{ "ne les aide", "pas", null },
			{ "elles sont parti", "hier", "parties" },
			{ "tu es à", Context.START, null },
			{ "il a mange", "une", "mangé" },
		})
			Assert.assertEquals(g[0] + " " + g[1], g[2], corrected(french, "fr", g[0], g[1]));
		WordEngine english = engine("en", "english", new UserWords(letters(), rules()), rules());
		for (String[] g : new String[][] {
			{ "he realised", "it", null },
			{ "he realised", null, null },
			{ "the colour", "of", null },
			{ "theres", "a", "there’s" },
			{ "a bellle", null, "belle" },
		})
			Assert.assertEquals(g[0] + " " + g[1], g[2], corrected(english, "en", g[0], g[1]));
	}

	/** A word left alone is judged once more behind two words. */
	@Test
	public void twoWordsAfter() throws IOException {
		WordEngine french = engine("fr", "french", new UserWords(letters(), rules()), rules());
		for (String[] g : new String[][] {
			{ "Quelle et", "la", "plus", "est" },
			{ "Il est occupe", "à", "préparer", "occupé" },
			{ "Je paye", "par", "carte", null },
			{ "des voitures", "rouges", "et", null },
			{ "Quelle et", "la", "zzz", null },
			{ "Quelle et", "zzz", "plus", null },
			{ "Quelle et", "la", Context.START, null },
		}) {
			Context at = Context.of(g[0], rules().elisions("fr"), letters());
			WordEngine.Correction made = french.correct(at, g[1], g[2], Rules.Strength.NORMAL, null);
			Assert.assertEquals(g[0] + " " + g[1] + " " + g[2], g[3], made == null ? null : made.text);
		}
		Context at = Context.of("Quelle et", rules().elisions("fr"), letters());
		Assert.assertThrows(IllegalArgumentException.class, () ->
			french.correct(at, null, "plus", Rules.Strength.NORMAL, null)
		);
	}

	/** The keys of a keyboard that shows « , » beside « j », « . » beside « u » and « ' » beside « p »: « ; » is « , » with Shift. */
	private static KeyNeighbours signs() {
		java.util.ArrayList<KeyNeighbours.Key> keys = new java.util.ArrayList<>();
		String[] rows = { "aieu.vsntrq", "êéàj,kmdlp'?" };
		for (int row = 0; row < rows.length; row++) for (int i = 0; i < rows[row].length(); i++) {
			String letter = rows[row].substring(i, i + 1);
			KeyNeighbours.Key key = new KeyNeighbours.Key(letter, i + row / 2f, row, 1, 1);
			keys.add(letter.equals(",") ? key.typing(";").aimed(0, 0) : key);
		}
		keys.add(new KeyNeighbours.Key(" ", 0, 3, 8, 1));
		return new KeyNeighbours(keys);
	}

	private static String mended(WordEngine engine, String before, String next, float[] touches) {
		WordEngine.Correction made = engine.mend(before, next, Rules.Strength.NORMAL, touches);
		return made == null ? null : made.text;
	}

	/** A sign beside a letter was typed for it; one that was meant stays. */
	@Test
	public void signForLetter() throws IOException {
		WordEngine french = engine("fr", "french", new UserWords(letters(), rules()), rules());
		french.setNeighbours(signs());
		for (String[] g : new String[][] {
			{ ";e", "suis", "Je" },
			{ "alors ,e", "suis", "je" },
			{ ";e", null, null },
			{ ";e", Context.START, null },
			{ "to.jours", null, "toujours" },
			{ "To.jours", null, "Toujours" },
			{ "'our", null, "Pour" },
			{ "un cou'", null, "coup" },
			{ "l'ami", null, null },
			{ "’our", null, "Pour" },
			{ "un cou’", null, "coup" },
			{ "d?accord", null, "d'accord" },
			{ "aujourd?hui", null, "aujourd’hui" },
			{ "10 m?s", "est", null },
			{ "me?s", "est", null },
			{ "l?", "je", null },
			{ "d.", "pain", null },
			{ "J.", "pain", null },
			{ "?the", "pain", null },
			{ "zz.", "je", null },
			{ "l'.", "je", null },
			{ "mang.", "je", null },
			{ "mê.e", "si", null },
			{ "mé.e", "si", null },
			{ "ж,ж", "si", null },
			{ "s;", Context.BREAK, null },
			{ "zz'zz", "il", null },
			{ "ж'ж", "il", null },
			{ "жж.", "si", null },
			{ "ж,ab", "si", null },
			{ "ab,ж", "si", null },
			{ "TO.JOURS", "si", "TOUJOURS" },
			{ "to.jôurs", "si", null },
			{ "en,eu", "de", null },
			{ "dé,à", "vu", "déjà" },
			{ "un p'n", "de", null },
			{ "aujourd'hui", "il", null },
			{ "'", "il", null },
			{ "bonjour,", "je", null },
			{ ",", "je", null },
			{ "l'ami, l'e'e", "je", null },
			{ "fin,il", "est", null },
			{ "la v2.0", "est", null },
			{ "MP3", "est", null },
			{ "m,s", "est", null },
			{ "tOu.Rs", "est", null },
			{ "zzz,zzz", "est", null },
			{ "", null, null },
		})
			Assert.assertEquals(g[0] + " " + g[1], g[2], mended(french, g[0], g[1], null));
		// The finger fell on the edge of « j », then in the middle of « , ».
		Assert.assertEquals("Je", mended(french, "« ;e".substring(2), "suis", new float[] { 4.55f, 1.5f, 2.5f, 0.5f }));
		Assert.assertThrows(IllegalArgumentException.class, () -> mended(french, ";e", "suis", new float[2]));
		// « k » is beside « , »: it was typed for one, but at the end of the sentence or beside the last letter.
		Assert.assertEquals("demain,", corrected(french, "fr", "demaink", "je"));
		Assert.assertEquals("demain", corrected(french, "fr", "demaink", Context.START));
		Assert.assertEquals("demain", corrected(french, "fr", "demaink", Context.BREAK));
		Assert.assertEquals("demain", corrected(french, "fr", "demainr", "je"));
		Assert.assertEquals("alors", corrected(french, "fr", "alorsk", "je"));
	}

	/** The words that several letters by key may write, by how likely they are here: « je suis » calls a participle. */
	@Test
	public void ranked() throws IOException {
		WordEngine french = engine("fr", "french", new UserWords(letters(), rules()), rules());
		for (String[] g : new String[][] {
			{ "", "un", "allé" },
			{ "c’est ", "un", "allé" },
			{ "je suis ", "allé", "un" },
		}) {
			Context at = Context.of(g[0], rules().elisions("fr"), letters());
			java.util.ArrayList<String> found = new java.util.ArrayList<>();
			for (WordEngine.Suggestion s : french.rank(at, java.util.Arrays.asList("zzz", "banane", "allé", "un"), 2))
				found.add(s.text);
			Assert.assertEquals(g[0], java.util.Arrays.asList(g[1], g[2]), found);
		}
	}

	/** A dot that shortens a word ends no sentence. */
	@Test
	public void shortened() throws IOException {
		String[] heads = rules().elisions("fr");
		String[] cut = rules().shortened("fr");
		for (String before : new String[] { "des pommes, etc. ", "Etc. ", "voir p. ex. ", "(cf. " })
			Assert.assertFalse(before, Context.of(before, heads, cut, letters()).startsSentence());
		for (String before : new String[] { "le film. ", "un tapecf. ", "etc! ", "f. ", "2etc. " })
			Assert.assertTrue(before, Context.of(before, heads, cut, letters()).startsSentence());
		Assert.assertTrue(Context.of("etc. ", heads, letters()).startsSentence());
	}

	/** A finger that hit Shift or Backspace for the letter beside it tells which one is missing. */
	@Test
	public void strayTouch() throws IOException {
		WordEngine french = engine("fr", "french", new UserWords(letters(), rules()), rules());
		french.setNeighbours(signs());
		for (Object[] g : new Object[][] {
			{ "les samdis", new Stray(3, 2.4f, 0.4f, ""), "samedis" },
			{ "les saedis", new Stray(2, 7.1f, 1.6f, ""), "samedis" },
			{ "boour", new Stray(2, 4.2f, 1.6f, "n"), "bonjour" },
			// « é » has a key of its own; « â » is held on « a ».
			{ "la socté", new Stray(3, 1.4f, 1.4f, "i"), "société" },
			{ "la pte", new Stray(1, 0.4f, 0.5f, ""), "pâte" },
			{ "avecelle", new Stray(4, -0.2f, 3.5f, ""), "avec elle" },
			{ "avecelle", new Stray(4, 8.2f, 3.5f, ""), "avec elle" },
			{ "avecxxxx", new Stray(4, 4, 4.9f, ""), null },
			{ "avecxxxx", new Stray(4, 9, 3.5f, ""), null },
			{ "avecxxxx", new Stray(4, -2, 3.5f, ""), null },
			{ "avecxxxx", new Stray(4, -0.2f, 3.5f, ""), null },
			{ "xxxxelle", new Stray(4, -0.2f, 3.5f, ""), null },
			{ "boour", new Stray(9, 4.2f, 1.6f, "n"), null },
			{ "boour", new Stray(2, 40, 1.6f, "n"), null },
		}) {
			Context at = Context.of((String) g[0], rules().elisions("fr"), letters());
			List<Stray> strays = Collections.singletonList((Stray) g[1]);
			WordEngine.Correction made = french.correct(at, "sont", null, Rules.Strength.NORMAL, null, strays);
			Assert.assertEquals(g[0] + " " + g[2], g[2], made == null ? null : made.text);
		}
		Assert.assertThrows(IllegalArgumentException.class, () -> new Stray(-1, 0, 0, ""));
	}

	/** No word may be asked for, a sound is no mistake, and what is no word has no other. */
	@Test
	public void nothingToSay() throws IOException {
		WordEngine french = engine("fr", "french", new UserWords(letters(), rules()), rules());
		Context at = Context.of("bon", rules().elisions("fr"), letters());
		Assert.assertThrows(IllegalArgumentException.class, () -> french.suggest(at, Rules.Strength.NORMAL, 0));
		Assert.assertThrows(IllegalArgumentException.class, () -> french.alternatives(at, 0));
		for (String none : new String[] { "", "ж", "bOn" })
			Assert.assertTrue(none, french.alternatives(Context.of(none, rules().elisions("fr"), letters()), 3).isEmpty());
		Assert.assertNull(corrected(french, "fr", "alors mmmmh", "il"));
	}

	/** Two halves are joined although nobody knows what stands before the first one. */
	@Test
	public void joinedAfterTheUnknown() throws IOException {
		WordEngine french = engine("fr", "french", new UserWords(letters(), rules()), rules());
		for (String older : new String[] { "", "de" }) {
			WordEngine.Correction made = french.join(new Context(older, "impor", "tant"), "de", Rules.Strength.NORMAL);
			Assert.assertEquals(older, "important", made == null ? null : made.text);
		}
	}

	/** Each list of endings has its words: one without them is a mistake in the rules. */
	@Test
	public void endingsWithoutWords() throws IOException {
		String text = text(CATALOG.resolve("languages/context.toml"));
		Rules cut = new Rules(text.replaceFirst("bound_endings = \\[\"", "bound_endings = [\"x\", \""));
		Assert.assertThrows(IllegalArgumentException.class, () ->
			engine("fr", "french", new UserWords(letters(), rules()), cut)
		);
	}

	/** A coarse word is neither offered nor written by a correction, unless the user wants it; typed, it stays. */
	@Test
	public void coarse() throws IOException {
		WordEngine french = engine("fr", "french", new UserWords(letters(), rules()), rules());
		Assert.assertEquals("putain", corrected(french, "fr", "oh putian", "il"));
		french.setCoarse(Collections.singletonMap("fr", java.util.Arrays.asList("putain", "bonjour")));
		Assert.assertNull(corrected(french, "fr", "oh putian", "il"));
		Assert.assertNull(corrected(french, "fr", "oh putain", "il"));
		// A letter held too long: the user wrote the word.
		Assert.assertEquals("putain", corrected(french, "fr", "oh puttain", "il"));
		// Any other letter too many is a mistake, and its correction would be a coarse word nobody wrote.
		for (String typed : new String[] { "xputain", "putaxin", "putainx", "ppputai", "putainnx", "puutainx" })
			Assert.assertNull(typed, corrected(french, "fr", "oh " + typed, "il"));
		Assert.assertNull(joined(french, "bon jour"));
		french.setNeighbours(signs());
		Assert.assertEquals("toujours", mended(french, "to.jours", null, null));
		french.setCoarse(Collections.singletonMap("fr", java.util.Arrays.asList("putain", "bonjour", "toujours")));
		Assert.assertNull(mended(french, "to.jours", null, null));
		Context at = Context.of("oh pu", rules().elisions("fr"), letters());
		for (WordEngine.Suggestion s : french.suggest(at, Rules.Strength.NORMAL, 20))
			Assert.assertNotEquals("putain", s.text);
		Assert.assertFalse(
			french.alternatives(Context.of("oh putian", rules().elisions("fr"), letters()), 20).contains("putain")
		);
		french.setCoarse(Collections.<String, List<String>>emptyMap());
		Assert.assertEquals("putain", corrected(french, "fr", "oh putian", "il"));
	}

	private static boolean offers(WordEngine engine, Context at, String word) {
		for (WordEngine.Suggestion s : engine.suggest(at, Rules.Strength.NORMAL, 20)) if (s.text.equals(word)) return true;
		return false;
	}

	/** French then English in one engine, as a user of both has it. */
	private static WordEngine bilingual() throws IOException {
		Letters letters = letters();
		Rules rules = rules();
		List<Vocabulary> both = new java.util.ArrayList<>();
		for (String[] g : new String[][] {
			{ "fr", "french" },
			{ "en", "english" },
		})
			both.add(
				new Vocabulary(
					Files.readAllBytes(CATALOG.resolve("common/dictionaries/" + g[0] + ".txt")),
					Files.readAllBytes(CATALOG.resolve("languages/" + g[1] + "/context.txt")),
					letters
				)
			);
		return new WordEngine(
			letters,
			rules,
			both,
			both,
			new KeyNeighbours(Collections.<KeyNeighbours.Key>emptyList()),
			new UserWords(letters, rules)
		);
	}

	/** The language of a sentence, as its last words tell it. */
	@Test
	public void languageOf() throws IOException {
		Letters letters = letters();
		Rules rules = rules();
		WordEngine two = bilingual();
		Assert.assertEquals("fr", two.languageOf(Context.of("je pense que nous allons ", rules.elisions("fr"), letters)));
		Assert.assertEquals("en", two.languageOf(Context.of("I think that we will ", rules.elisions("en"), letters)));
		Assert.assertNull(two.languageOf(Context.of("", rules.elisions("fr"), letters)));
		Assert.assertNull(two.languageOf(Context.of("zzz ", rules.elisions("fr"), letters)));
		// A word of both languages is hidden only when it is coarse in the one where it is usual.
		Context table = Context.of("the tabl", rules.elisions("en"), letters);
		two.setCoarse(Collections.singletonMap("fr", java.util.Arrays.asList("table")));
		boolean usual = offers(two, table, "table");
		java.util.Map<String, List<String>> all = new java.util.HashMap<>();
		all.put("fr", java.util.Arrays.asList("table"));
		all.put("en", java.util.Arrays.asList("table"));
		two.setCoarse(all);
		Assert.assertFalse(offers(two, table, "table"));
		Assert.assertTrue(usual);
	}

	/** What the user types often may still be a mistake, unless its correction was taken back. */
	@Test
	public void typedOften() throws IOException {
		UserWords user = new UserWords(letters(), rules());
		WordEngine french = engine("fr", "french", user, rules());
		for (int i = 0; i < 40; i++) {
			user.learn(new Context("", "j’ai", ""), "manger");
			user.learn(new Context("", Context.START, ""), "bon");
			user.learn(new Context("", "bon", ""), "jour");
		}
		Assert.assertEquals("mangé", corrected(french, "fr", "j’ai manger", Context.START));
		Assert.assertEquals("bonjour", joined(french, "bon jour"));
		Assert.assertTrue(french.isListed("manger"));
		user.keep("manger");
		Assert.assertNull("a word kept", corrected(french, "fr", "j’ai manger", Context.START));
		for (int i = 0; i < 9; i++) user.learn(new Context("", Context.START, ""), "mangère");
		Assert.assertNull("a word of the user", corrected(french, "fr", "une mangère", "est"));
		Assert.assertFalse(french.isListed("mangère"));
	}

	/** One space too many: what is whole, short, marked or the user's own stays in two. */
	@Test
	public void cutInTwo() throws IOException {
		UserWords user = new UserWords(letters(), rules());
		WordEngine french = engine("fr", "french", user, rules());
		java.util.ArrayList<KeyNeighbours.Key> keys = new java.util.ArrayList<>();
		keys.add(new KeyNeighbours.Key(" ", 0, 1, 4, 1));
		for (int i = 0; i < 4; i++) keys.add(new KeyNeighbours.Key("cvbn".substring(i, i + 1), i, 0, 1, 1));
		french.setNeighbours(new KeyNeighbours(keys));
		for (String[] g : new String[][] {
			{ "bon jour", "bonjour" },
			{ "j’ai fini impor tant", "important" },
			{ "restau rant", "restaurant" },
			{ "bon jourr", null },
			{ "la fin", null },
			{ "le s", null },
			{ "l’ami", null },
			{ "3 fois", null },
			{ "bon Jour", null },
			{ "bon jour’", null },
			{ "bon ", null },
			{ "le 3 jour", null },
			{ "tom ber", null },
			{ "les voitu res", "voitures" },
			{ "bo jour", "bonjour" },
			{ "la ille", null },
			{ "à mar seille", null },
		})
			Assert.assertEquals(g[0], g[1], joined(french, g[0]));
		user.keep("tant");
		Assert.assertNull("a word kept", joined(french, "impor tant"));
		user.keep("impor");
		Assert.assertNull("a start kept", joined(french, "impor tance"));
		for (int i = 0; i < 9; i++) for (String own : new String[] { "voitu", "rante" })
			user.learn(new Context("", Context.START, ""), own);
		Assert.assertNull("a start of the user", joined(french, "les voitu res"));
		Assert.assertNull("an end of the user", joined(french, "cou rante"));
	}

	/** A verb takes the person of its subject, and nothing else is touched where the subject is not sure. */
	@Test
	public void agreement() throws IOException {
		UserWords user = new UserWords(letters(), rules());
		WordEngine french = engine("fr", "french", user, rules());
		for (String[] g : new String[][] {
			{ "tu a", "fait", "as" },
			{ "ils est", "partis", "sont" },
			{ "tu ne l’a", "pas", "as" },
			{ "tu a", null, null },
			{ "tu A", "fait", null },
			{ "il nous a", "dit", null },
			{ "S’il vois", "plaît", "vous" },
			{ "qu’elle ai", "fait", "ait" },
			{ "vous avez manger", Context.START, "mangé" },
		})
			Assert.assertEquals(g[0] + " " + g[1], g[2], corrected(french, "fr", g[0], g[1]));
		Context at = Context.of("ils est", rules().elisions("fr"), letters());
		Assert.assertEquals("sont", french.correct(at, "partis", "hier", Rules.Strength.NORMAL, null).text);
		french.grammar(false);
		for (String[] g : new String[][] {
			{ "je est", "content", null },
			{ "ils est", "partis", null },
			{ "vous avez manger", Context.START, null },
			{ "elle ma", "dit", "m’a" },
		})
			Assert.assertEquals("off: " + g[0], g[2], corrected(french, "fr", g[0], g[1]));
		french.grammar(true);
		user.keep("est");
		Assert.assertNull("a word kept", corrected(french, "fr", "ils est", "partis"));
		WordEngine english = engine("en", "english", new UserWords(letters(), rules()), rules());
		for (String[] g : new String[][] {
			{ "he want", "to", "wants" },
			{ "they is", "happy", "are" },
			{ "you guys", "are", null },
			{ "we humans", "are", null },
			{ "make it work", "well", null },
			{ "He beat", "her", null },
		})
			Assert.assertEquals(g[0] + " " + g[1], g[2], corrected(english, "en", g[0], g[1]));
		WordEngine two = bilingual();
		Assert.assertEquals("as", corrected(two, "fr", "tu a", "fait"));
		Assert.assertEquals("are", corrected(two, "en", "they is", "happy"));
	}

	/** The words of a language of its own folder, under these rules. */
	private static WordEngine ownWords(String folder, Rules rules) throws IOException {
		Letters letters = letters();
		Path language = CATALOG.resolve("languages/" + folder);
		List<Vocabulary> all = Collections.singletonList(
			new Vocabulary(
				Files.readAllBytes(language.resolve("words.txt")),
				Files.readAllBytes(language.resolve("context.txt")),
				letters
			)
		);
		KeyNeighbours none = new KeyNeighbours(Collections.<KeyNeighbours.Key>emptyList());
		return new WordEngine(letters, rules, all, all, none, new UserWords(letters, rules));
	}

	/** German « die » and « ein » and Dutch « de » ask the noun after them, and a noun of two genders asks nothing. */
	@Test
	public void genders() throws IOException {
		WordEngine german = ownWords("german", rules());
		for (String[] g : new String[][] {
			{ "ich sehe die schönen", "frau", "schöne" },
			{ "ich sehe die schöne", "frauen", "schönen" },
			{ "das ist ein schönes", "abend", "schöner" },
			{ "das ist ein schöner", "haus", "schönes" },
			{ "ich sehe die schöne", "frau", null },
			{ "studenten, die schriftliche", "aufgaben", null },
			{ "sind die deine", "freunde", null },
			{ "ich glaube die haben", "zeit", null },
			{ "ich sehe die schönen", "teil", null },
			{ "ich sehe die schönen", null, null },
		})
			Assert.assertEquals(g[0] + " " + g[1], g[2], corrected(german, "de", g[0], g[1]));
		german.grammar(false);
		Assert.assertNull("off", corrected(german, "de", "ich sehe die schönen", "frau"));
		WordEngine dutch = ownWords("dutch", rules());
		for (String[] g : new String[][] {
			{ "zij was in de", "ziekenhuis", "het" },
			{ "ik zie de", "man", null },
			{ "ik zie de", "huizen", null },
			{ "ik zie het", "boek", null },
		})
			Assert.assertEquals(g[0] + " " + g[1], g[2], corrected(dutch, "nl", g[0], g[1]));
		String toml = text(CATALOG.resolve("languages/context.toml"));
		Assert.assertTrue("the rule of Dutch", toml.contains("noun_articles = [\"de h het\"]"));
		Rules other = new Rules(toml.replace("noun_articles = [\"de h het\"]", "noun_articles = [\"de x het\"]"));
		Assert.assertThrows("a class the nouns lack", IllegalArgumentException.class, () -> ownWords("dutch", other));
	}

	/** What the rules of French alone tell, and what they leave alone: the right words are as many as the wrong ones. */
	@Test
	public void grammarOfFrench() throws IOException {
		WordEngine french = engine("fr", "french", new UserWords(letters(), rules()), rules());
		for (String[] g : new String[][] {
			{ "elle est fort", "jolie", null },
			{ "elle est née", "ici", null },
			{ "un chats", "noir", "chat" },
			{ "des chat", "noirs", "chats" },
			{ "des voitures rouge", "sont", "rouges" },
			{ "parce qu’on a faites", "les", "fait" },
			{ "les photos que j’ai prises", "hier", null },
			{ "elle a continue", "à", null },
			{ "s’il vois", "plaît", "vous" },
			{ "il faut que je voie", "la", null },
			{ "que je voie", "la", null },
			{ "vous manger", "une", "mangez" },
			{ "vous mangé", "une", "mangez" },
			{ "ce que nous dit", "la", null },
			{ "ce que nous xyz", "la", null },
			{ "je es", "bons", "les" },
			{ "je ont", "vu", null },
			{ "on nous ont", "dit", null },
			{ "la voiture vont", "vite", "va" },
			{ "une amie est venu", "hier", "venue" },
			{ "mon amie est venu", "hier", "venue" },
			{ "mon élève est venu", "hier", null },
			{ "les filles sont parti", "hier", "parties" },
			{ "les petites voitures est", "là", "sont" },
			{ "je crois que la voiture vont", "vite", "va" },
			{ "ce que les gens dise", "là", "disent" },
			{ "tu ne me le lui", "dis", null },
			{ "vas-tu mange", "là", null },
			{ "les enfants a", "la", "à" },
			{ "avec elle est", "venu", null },
			{ "il parles", "bien", "parle" },
			{ "nous a dit", "que", null },
			{ "mange", "bien", null },
			{ "elle n’est pas parti", "hier", "partie" },
			{ "il faut que tu fais", "la", "fasses" },
			{ "la plupart sont", "là", null },
			{ "que les enfants fasse", "la", "fassent" },
			{ "qu’il ai", "raison", "ait" },
			{ "tu mangeait", "bien", "mangeais" },
			{ "nous étions", "là", null },
			{ "que nous mangeons", "bien", null },
			{ "que nous ont", "dit", null },
			{ "à la gare est", "là", null },
			{ "la, voiture vont", "vite", null },
			{ "le chat des voisins est", "là", null },
			{ "les gars en joue", "bien", null },
			{ "les gars se joue", "bien", null },
		})
			Assert.assertEquals(g[0] + " " + g[1], g[2], corrected(french, "fr", g[0], g[1]));
	}

	/** The word at the cursor offers its other forms: what a verb, a noun and an adjective can be. */
	@Test
	public void otherForms() throws IOException {
		WordEngine french = engine("fr", "french", new UserWords(letters(), rules()), rules());
		for (String[] g : new String[][] {
			{ "la voiture", "voitures" },
			{ "elle mange", "mangent" },
			{ "tu vas", "va" },
			{ "il est petit", "petite" },
			{ "les chevaux", "cheval" },
		}) {
			Context at = Context.of(g[0], rules().elisions("fr"), letters());
			Assert.assertTrue(g[0], french.alternatives(at, 6).contains(g[1]));
		}
	}

	/** A word of one letter has other accents and other persons to choose from, and no mistake to look for. */
	@Test
	public void otherAccents() throws IOException {
		WordEngine french = engine("fr", "french", new UserWords(letters(), rules()), rules());
		Context at = Context.of("il va a", rules().elisions("fr"), letters());
		Assert.assertEquals(java.util.Arrays.asList("à", "ai", "as"), french.alternatives(at, 3));
	}

	/** A word written short is written whole, in the language where it is one, unless the user keeps it. */
	@Test
	public void writtenShort() throws IOException {
		UserWords user = new UserWords(letters(), rules());
		WordEngine english = engine("en", "english", user, rules());
		for (String[] g : new String[][] {
			{ "see u", "later", "you" },
			{ "Thanks. u", "are", "You" },
			{ "see U", "later", "You" },
			{ "so i", "think", "I" },
			{ "I", "am", null },
		})
			Assert.assertEquals(g[0], g[2], corrected(english, "en", g[0], g[1]));
		user.keep("u");
		Assert.assertNull("a word kept", corrected(english, "en", "see u", "later"));
		WordEngine two = bilingual();
		Assert.assertNull("in French", corrected(two, "fr", "Je pense que u", null));
		Assert.assertEquals("in English", "you", corrected(two, "en", "I will see u", null));
	}
}
