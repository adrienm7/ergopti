package keyboard;

import ergopti.dictionary.*;
import java.util.*;
import org.junit.*;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.annotation.Config;

/** What the word engine does where two rules meet: a verb and its subject, a letter held, an accent left out. */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 34)
public class WordLimitsTest {

	private static final Rules.Strength NORMAL = Rules.Strength.NORMAL,
		EAGER = Rules.Strength.EAGER;
	private static Vocabulary french, english;

	@BeforeClass
	public static void once() throws Exception {
		french = Tiny.french();
		english = Tiny.words(Tiny.read("common/dictionaries/en.txt"), Tiny.read("languages/english/context.txt"));
	}

	@AfterClass
	public static void enough() {
		french = english = null;
	}

	private static WordEngine engine(Rules rules, Vocabulary... all) throws Exception {
		return new WordEngine(
			Tiny.letters(),
			rules,
			Arrays.asList(all),
			Arrays.asList(all),
			new KeyNeighbours(new ArrayList<KeyNeighbours.Key>()),
			new UserWords(Tiny.letters(), rules)
		);
	}

	private static String correct(WordEngine e, String before, String next, Rules.Strength how) throws Exception {
		WordEngine.Correction c = e.correct(Tiny.place(before), next, how, null);
		return c == null ? null : c.text;
	}

	/** What each text becomes before the word after it; nothing when it stays. */
	private static void all(WordEngine e, String... lines) throws Exception {
		e.grammar(true);
		List<String> made = new ArrayList<>();
		for (String line : lines) {
			String[] p = line.split("\\|", -1);
			String text = correct(e, p[0], p[1].isEmpty() ? null : p[1], EAGER);
			made.add(p[0] + "|" + p[1] + "|" + (text == null ? "" : text));
		}
		Assert.assertEquals(Arrays.asList(lines), made);
	}

	@Test
	public void theVerbOfASubject() throws Exception {
		all(
			engine(Tiny.rules(), french),
			"alors il manges|bien|mange",
			"alors il manges|tu|",
			"je crois qu’ils ont|fait|",
			"je me le lui donnes|bien|donne",
			"il me le lui donnes|bien|donne",
			"il jamais|vu|",
			"alors je aimes|bien|aime",
			"alors j’aimes|bien|aime",
			"alors j’manges|bien|mange",
			"alors ils finis|bien|finissent",
			"alors il le|bien|"
		);
		all(engine(Tiny.rules(), english), "he know|that|knows", "we goes|to|go", "he as|home|was");
	}

	@Test
	public void whatIsListed() throws Exception {
		WordEngine e = Tiny.engine(Tiny.dictionary("60\tcoeur", "co\tcoeur", ""), Tiny.context("60:des", "^\t60:0", 1));
		Assert.assertTrue(e.isListed("cœur") && e.isListed("coeur"));
		Assert.assertFalse(e.isListed("cœurs"));
	}

	@Test
	public void anApostropheInAWord() throws Exception {
		all(engine(Tiny.rules(), french), "pour aujourd’hiu||aujourd’hui", "pour aujourd’hui||", "POUR AUJOURD’HIU||");
	}

	@Test
	public void anAccentLeftOut() throws Exception {
		all(
			engine(Tiny.rules(), french),
			"il va a|paris|à",
			"LA REGLE||RÈGLE",
			"la regle||règle",
			"la Regle||",
			"ca|va|ça",
			"et voila||voilà",
			"il est tres|grand|très"
		);
	}

	/** « derriere » is an English word too: beside a usual one, it is no reason to leave the accent out. */
	@Test
	public void aWordOfTwoLanguages() throws Exception {
		all(
			engine(Tiny.rules(), french, english),
			"et derriere|la|derrière",
			"il a derriere||derrière",
			"the derriere|of|derrière",
			"il est a|la|à",
			"il va voila||voilà"
		);
	}
}
