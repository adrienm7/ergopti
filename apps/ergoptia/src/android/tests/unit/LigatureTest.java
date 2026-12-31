package keyboard;

import org.junit.Assert;
import org.junit.Test;

/** « œ » as the word lists write it: a word with it is a word like another. */
public class LigatureTest extends Bench {

	/** The words that follow « sœur » in French, not those that follow anything. */
	@Test
	public void theBarKnowsWhatFollowsIt() throws Exception {
		start(1080);
		ready();
		after("ma sœur ");
		Assert.assertEquals("est", v.tips.get(0).label);
		Assert.assertTrue(bar(), bar().contains(":aînée;"));
		after("un œil ");
		Assert.assertEquals("sur", v.tips.get(0).label);
	}

	/** It tells the word before what it was. */
	@Test
	public void itSettlesTheWordBefore() throws Exception {
		start(1080);
		ready();
		Predictor words = (Predictor) f(k, "words");
		Assert.assertEquals("règle", words.correctBefore("Ma regle", "regle", "cœur", null));
		Assert.assertNull(words.correctBefore("Ma regle", "regle", "xqzt", null));
		Assert.assertTrue(words.lists("Sœur"));
		Assert.assertEquals("cœur", words.word("mon cœur"));
	}

	/** A word its fingers wrote keeps them once the next one begins: they still tell what was meant. */
	@Test
	public void theFingersOfTheWordBeforeAreKept() throws Exception {
		start(1080);
		ready();
		Predictor words = (Predictor) f(k, "words");
		k.f.e.append("Ma ");
		chars("regle");
		words.lift();
		Assert.assertEquals("règle", words.correctBefore("Ma regle", "regle", "cœur", null));
	}
}
