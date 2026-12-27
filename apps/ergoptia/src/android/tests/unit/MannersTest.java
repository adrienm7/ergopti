package keyboard;

import org.junit.Assert;
import org.junit.Test;

/** What the keyboard must not write, raise or correct although it could: the small rules, one by one. */
public class MannersTest {

	@Test
	public void namesOfSitesFilesAndUsersAreTold() {
		for (String s : new String[] {
			"monsite.fr",
			"rapport.p",
			"www.ergopti",
			"#lundi",
			"@jean",
			"/start",
			"https://x",
			"C:\\temp",
			"mon_fichier",
			"v1.2",
		})
			Assert.assertTrue(s, Token.named(s));
		for (String s : new String[] {
			"",
			"#",
			"/",
			"bonjour",
			"fin.",
			"...a",
			"et/ou",
			"peut-être",
			"l’eau",
			"12:30",
			"(a",
		})
			Assert.assertFalse(s, Token.named(s));
	}

	@Test
	public void aLetterRightAfterTheDotGoesOnWithAName() {
		Assert.assertTrue(Token.goesOn(".", "f"));
		Assert.assertTrue(Token.goesOn(".", "é"));
		Assert.assertTrue(Token.goesOn(".", "2"));
		Assert.assertTrue(Token.goesOn(":", "/"));
		Assert.assertTrue(Token.goesOn("?", "i"));
		for (String s : new String[] { " ", ".", ")", "\n", "" }) Assert.assertFalse(s, Token.goesOn(".", s));
		Assert.assertFalse(Token.goesOn(":", "f"));
		Assert.assertFalse(Token.goesOn(",", "f"));
	}

	/** What the engine lists for French, English and German: the titles are among them. */
	private static final String[] DOTS = { "etc", "cf", "p. ex", "e.g", "z.b", "m", "dr", "sig.ra" };

	@Test
	public void aDotThatEndsNothingRaisesNothing() {
		for (String s : new String[] {
			"du pain, etc. ",
			"Etc. ",
			"un fruit, p. ex. ",
			"(e.g. ",
			"cf. ",
			"je ne sais pas... ",
			"bon… ",
			"z.B. ",
		}) {
			Assert.assertTrue(s, Capitals.midway(s, DOTS));
			Assert.assertFalse(s, new Capitals().opens(s, true, true, DOTS));
		}
		for (String s : new String[] {
			"",
			"Fini. ",
			"Fini ! ",
			"un secrétaire. ",
			"le chef. ",
			"M. ",
			"avec le Dr. ",
			"la sig.ra. ",
			"12. ",
			"fetc. ",
		}) {
			Assert.assertFalse(s, Capitals.midway(s, DOTS));
			Assert.assertTrue(s, new Capitals().opens(s, true, true, DOTS));
		}
	}

	@Test
	public void aFrenchQuoteOpensItsSentence() {
		for (String s : new String[] { "« ", "«\u00a0", "Il dit : «\u202f", "Fini. « " })
			Assert.assertTrue(s, new Capitals().opens(s, false, true, DOTS));
		for (String s : new String[] { "le « ", "etc. « ", "un mot ", "a.« ", "" })
			Assert.assertFalse(s, new Capitals().opens(s, false, true, DOTS));
	}

	@Test
	public void aSmallLetterChosenOnceStaysSmallThere() {
		Capitals c = new Capitals();
		Assert.assertTrue(c.opens("Fini. ", true, true, DOTS));
		c.typed("a", "Fini. ");
		Assert.assertFalse(c.opens("Fini. ", true, true, DOTS));
		Assert.assertTrue("elsewhere", c.opens("Encore. ", true, true, DOTS));
		c.typed("B", "Encore. ");
		Assert.assertTrue("a capital is no refusal", c.opens("Encore. ", true, true, DOTS));
		c.opens("Fini. ", true, true, DOTS);
		c.typed("3", "Fini. ");
		Assert.assertTrue("nor is a digit", c.opens("Fini. ", true, true, DOTS));
		c.typed("a", "Fini. ");
		c.forget();
		Assert.assertTrue("another field", c.opens("Fini. ", true, true, DOTS));
	}
}
