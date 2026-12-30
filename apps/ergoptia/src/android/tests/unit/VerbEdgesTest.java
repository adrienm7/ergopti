package keyboard;

import static org.junit.Assert.*;

import ergopti.dictionary.*;
import java.util.*;
import org.junit.*;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.annotation.Config;

/** The verbs and their subjects where little is known: two words of text alone, or a language that tells nothing of its verbs. */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 34)
public class VerbEdgesTest {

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

	/** The rules of the keyboard, French ones changed. */
	private static WordEngine engine(String was, String now) throws Exception {
		String all = Tiny.read("languages/context.toml");
		int at = all.indexOf(was, all.indexOf("[languages.fr]"));
		assertTrue(was, at >= 0);
		Rules rules = new Rules(all.substring(0, at) + now + all.substring(at + was.length()));
		List<Vocabulary> words = Collections.singletonList(french);
		return new WordEngine(
			Tiny.letters(),
			rules,
			words,
			words,
			new KeyNeighbours(new ArrayList<KeyNeighbours.Key>()),
			new UserWords(Tiny.letters(), rules)
		);
	}

	private static String corrected(WordEngine e, Context at, String next) {
		WordEngine.Correction made = e.correct(at, next, NORMAL, null);
		return made == null ? null : made.text;
	}

	/** Two words are enough for a subject right before its verb; what stands further away is unknown, and opens nothing. */
	@Test
	public void twoWordsOfText() throws Exception {
		WordEngine e = engine("", "");
		assertEquals("as", corrected(e, new Context("", "tu", "a"), "fait"));
		assertEquals("parle", corrected(e, new Context("il", "me", "parles"), "fort"));
		assertNull(corrected(e, new Context("", "me", "parle"), "fort"));
		assertEquals("bonjour", e.join(new Context("", "bon", "jour"), "tout", NORMAL).text);
	}

	/** Without its persons, a language leaves the verbs alone; the rest of its rules goes on. */
	@Test
	public void aLanguageThatTellsNothingOfItsVerbs() throws Exception {
		Context at = Tiny.place("tu vont");
		assertEquals("vas", corrected(engine("", ""), at, "la"));
		assertEquals("vas", engine("", "").alternatives(at, 4).get(0));
		WordEngine e = engine("conjugation_persons = [", "conjugation_persons = []\nunused = [");
		assertNull(corrected(e, at, "la"));
		assertFalse(e.alternatives(at, 4).contains("vas"));
		assertEquals("maison", corrected(e, Tiny.place("la maisonn"), "est"));
	}

	/** A noun stands for its pronoun only when the verbs know that pronoun. */
	@Test
	public void aNounOfAPersonNobodyConjugates() throws Exception {
		Context at = Tiny.place("le garçon prends");
		assertEquals("prend", corrected(engine("", ""), at, "la"));
		assertNull(corrected(engine("\"il le un", "\"iel le un"), at, "la"));
	}
}
