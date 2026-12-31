package keyboard;

import static org.junit.Assert.*;

import ergopti.dictionary.*;
import java.util.*;
import org.junit.*;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.annotation.Config;

/**
 * The form a noun asks of the word before it, over a few German and Dutch words whose classes each case chooses:
 * the rules of the keyboard, or those rules changed where no shipped rule reaches.
 */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 34)
public class GendersTest {

	private static final Rules.Strength NORMAL = Rules.Strength.NORMAL;
	/** Each word at its place, from 0: the classes below name them by their place in base 36. */
	private static final String GERMAN =
		"ich sehe die ein schön schöne schönen schöner schönes ne frau frauen abend haus see kiefer";
	/** frau a, frauen b, abend c, haus d, see e (der and das See), kiefer f (die and das Kiefer). */
	private static final String GERMAN_NOUNS = "f\ta f\np\tb\nm\tc e\nn\td e f\n";
	private static final String DUTCH = "ik zie de het man ziekenhuis boek";
	/** man 4, ziekenhuis 5; boek is no noun. */
	private static final String DUTCH_NOUNS = "h\t5\nm\t4\n";

	/** The words of a language, each a frequent one, with the classes of its nouns. */
	private static Vocabulary words(String language, String all, String nouns) throws Exception {
		Map<String, List<String>> lexicon = new TreeMap<String, List<String>>();
		for (String word : all.split(" ")) {
			lexicon.computeIfAbsent(word.substring(0, 2), start -> new ArrayList<String>()).add(word);
		}
		StringBuilder listed = new StringBuilder();
		for (Map.Entry<String, List<String>> start : lexicon.entrySet()) {
			if (listed.length() > 0) listed.append('\n');
			listed.append(start.getKey()).append('\t').append(String.join(" ", start.getValue()));
		}
		String named = "@language " + language;
		String context = Tiny.context("60:" + all, "^\t60:0", 0)
			.replace("@grammar\n00000000\n", "@grammar\n" + String.join("", Collections.nCopies(64, "00")) + "\n")
			.replace("@nouns\n", "@nouns\n" + nouns);
		return Tiny.words(
			Tiny.dictionary("60\t" + all, listed.toString(), "").replace("@language fr", named),
			context.replace("@language fr", named)
		);
	}

	/** The rules of the keyboard, one line of a language changed. */
	private static WordEngine engine(Vocabulary words, String language, String was, String now) throws Exception {
		String all = Tiny.read("languages/context.toml");
		int at = all.indexOf(was, all.indexOf("[languages." + language + "]"));
		assertTrue(was, at >= 0);
		Rules rules = new Rules(all.substring(0, at) + now + all.substring(at + was.length()));
		List<Vocabulary> vocabularies = Collections.singletonList(words);
		return new WordEngine(
			Tiny.letters(),
			rules,
			vocabularies,
			vocabularies,
			new KeyNeighbours(new ArrayList<KeyNeighbours.Key>()),
			new UserWords(Tiny.letters(), rules)
		);
	}

	private static String corrected(WordEngine e, String first, String second, String typed, String next) {
		WordEngine.Correction made = e.correct(new Context(first, second, typed), next, NORMAL, null);
		return made == null ? null : made.text;
	}

	/** The adjective takes the ending its noun asks, and keeps its own when the noun asks it or asks nothing. */
	@Test
	public void theEndingOfAnAdjective() throws Exception {
		WordEngine e = engine(words("de", GERMAN, GERMAN_NOUNS), "de", "", "");
		assertEquals("schöne", corrected(e, "sehe", "die", "schönen", "frau"));
		assertEquals("schönen", corrected(e, "sehe", "die", "schöne", "frauen"));
		assertEquals("schöner", corrected(e, "sehe", "ein", "schönes", "abend"));
		assertEquals("schönes", corrected(e, "sehe", "ein", "schöner", "haus"));
		assertNull("it agrees", corrected(e, "sehe", "die", "schöne", "frau"));
		assertNull("die asks nothing of a masculine noun", corrected(e, "sehe", "die", "schöne", "abend"));
		assertNull("der See and das See ask two endings", corrected(e, "sehe", "ein", "schöner", "see"));
		assertNull("not after a noun", corrected(e, "frau", "die", "schönen", "frau"));
		assertNull("not after a comma", corrected(e, Context.BREAK, "die", "schönen", "frau"));
		assertNull("no ending", corrected(e, "sehe", "die", "schön", "frau"));
		assertNull("too short a stem", corrected(e, "sehe", "die", "ne", "frau"));
		assertNull("a noun is no adjective", corrected(e, "sehe", "die", "frauen", "frau"));
		assertNull("not before a word that is no noun", corrected(e, "sehe", "die", "schönen", "schöne"));
	}

	/** Two classes that ask the same ending ask it once; the longer ending typed is the one changed. */
	@Test
	public void twoClassesOfOneEnding() throws Exception {
		Vocabulary german = words("de", GERMAN, GERMAN_NOUNS);
		WordEngine e = engine(
			german,
			"de",
			"noun_endings = [\"die f e\", \"die p en\", \"ein m er\", \"ein n es\"]",
			"noun_endings = [\"die n e\", \"die f e\", \"die p en\", \"ein m er\", \"ein n es\", \"die m n\"]"
		);
		assertEquals("schöne", corrected(e, "sehe", "die", "schönen", "kiefer"));
		assertNull(corrected(e, "sehe", "die", "schöne", "kiefer"));
		assertNull("schönn is no word", corrected(e, "sehe", "die", "schönen", "abend"));
	}

	/** An article takes the one its noun asks, if that one is a word. */
	@Test
	public void theArticleOfANoun() throws Exception {
		Vocabulary dutch = words("nl", DUTCH, DUTCH_NOUNS);
		WordEngine e = engine(dutch, "nl", "", "");
		assertEquals("het", corrected(e, "zie", "ik", "de", "ziekenhuis"));
		assertNull("de man", corrected(e, "zie", "ik", "de", "man"));
		assertNull("not before a word that is no noun", corrected(e, "zie", "ik", "de", "boek"));
		WordEngine unknown = engine(dutch, "nl", "noun_articles = [\"de h het\"]", "noun_articles = [\"de h hett\"]");
		assertNull("hett is no word", corrected(unknown, "zie", "ik", "de", "ziekenhuis"));
	}

	/** Rules of another version than the words are refused when the engine is made. */
	@Test
	public void rulesOfAnotherVersion() throws Exception {
		Vocabulary german = words("de", GERMAN, GERMAN_NOUNS);
		IllegalArgumentException cut = assertThrows(IllegalArgumentException.class, () ->
			engine(german, "de", "noun_endings = [", "noun_endings = [\"die f\", ")
		);
		assertEquals("a noun rule is three words: die f", cut.getMessage());
		IllegalArgumentException two = assertThrows(IllegalArgumentException.class, () ->
			engine(german, "de", "noun_endings = [", "noun_endings = [\"die fp e\", ")
		);
		assertEquals("de: no noun of class « fp »", two.getMessage());
		IllegalArgumentException none = assertThrows(IllegalArgumentException.class, () ->
			engine(words("de", GERMAN, "f\ta\np\tb\nm\tc\n"), "de", "", "")
		);
		assertEquals("de: no noun of class « n »", none.getMessage());
	}
}
