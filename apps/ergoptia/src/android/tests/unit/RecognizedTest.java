package keyboard;

import ergopti.dictionary.Context;
import ergopti.dictionary.KeyNeighbours;
import ergopti.dictionary.Letters;
import ergopti.dictionary.Rules;
import ergopti.dictionary.UserWords;
import ergopti.dictionary.Vocabulary;
import ergopti.dictionary.WordEngine;
import java.util.Arrays;
import java.util.Collections;
import java.util.List;
import org.junit.Assert;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.annotation.Config;

/** A language the engine recognizes without offering its words. */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 34)
public class RecognizedTest {

	/** Its words are right as they are, but where a usual word of an offered language only lacks its accents. */
	@Test
	public void recognized() throws Exception {
		android.content.Context c = org.robolectric.RuntimeEnvironment.getApplication();
		Letters letters = new Letters(Store.asset(c, "words/charset.txt"));
		Rules rules = new Rules(Store.asset(c, "words/context.toml"));
		byte[][] fr = Languages.read(Bench.published("fr")),
			en = Languages.read(Bench.published("en"));
		Vocabulary french = new Vocabulary(fr[0], fr[1], letters),
			english = new Vocabulary(en[0], en[1], letters);
		List<Vocabulary> offered = Collections.singletonList(french);
		KeyNeighbours keys = new KeyNeighbours(Collections.<KeyNeighbours.Key>emptyList());
		UserWords user = new UserWords(letters, rules);
		WordEngine guarded = new WordEngine(letters, rules, offered, Arrays.asList(french, english), keys, user);
		WordEngine alone = new WordEngine(letters, rules, offered, offered, keys, user);
		for (String[] g : new String[][] {
			{ "the", null, "thé" },
			{ "un cafe", "café", "café" },
			{ "il est derriere", "derrière", "derrière" },
		}) {
			Context typed = Context.of(g[0], rules.elisions("fr"), letters);
			Assert.assertEquals(g[0], g[1], text(guarded.correct(typed, Rules.Strength.NORMAL, null)));
			Assert.assertEquals(g[0] + ", French alone", g[2], text(alone.correct(typed, Rules.Strength.NORMAL, null)));
		}
	}

	private static String text(WordEngine.Correction made) {
		return made == null ? null : made.text;
	}
}
