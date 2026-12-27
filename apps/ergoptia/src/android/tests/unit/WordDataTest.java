package keyboard;

import ergopti.dictionary.Context;
import ergopti.dictionary.KeyNeighbours;
import ergopti.dictionary.Letters;
import ergopti.dictionary.Rules;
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
		return (
			"# context\n@format 2\n@language fr\n@count 3\n@words\n60:le un\n50:mur\n@pairs\nle\t70:2\n@triples\n" +
			classes +
			grammar +
			"@end\n"
		);
	}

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
			{ "", "" },
			{ "@classes\n04040404\n", "" },
			{ "@classes\n040404\n", GRAMMAR },
			{ "@classes\n04040404\n", "@grammar\n0000\n" },
		})
			Assert.assertThrows(g[0] + g[1], IllegalArgumentException.class, () -> words(context(g[0], g[1])));
		String former = context("@classes\n04040404\n", GRAMMAR).replace("@format 2", "@format 1");
		Assert.assertThrows("format 1", IllegalArgumentException.class, () -> words(former));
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
}
