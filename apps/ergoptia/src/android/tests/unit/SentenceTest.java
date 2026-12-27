package keyboard;

import org.junit.Assert;
import org.junit.Test;

/** What the end of a sentence tells of its last word, and the space that cut a word in two. */
public class SentenceTest extends Bench {

	private void open() throws Exception {
		Store.prefs(org.robolectric.RuntimeEnvironment.getApplication()).edit().putBoolean("caps", false).commit();
		start(1170);
		ready();
	}

	private void typed(String all, String expected) {
		k.f.e.clear();
		field();
		write(all);
		Assert.assertEquals(all, expected, k.f.e.toString());
	}

	private void field() {
		k.onStartInput(k.i, false);
		k.onStartInputView(k.i, false);
	}

	@Test
	public void theEndOfTheSentenceTellsWhatTheWordWas() throws Exception {
		open();
		typed("j’ai manger.", "j’ai mangé.");
		typed("j’ai manger?", "j’ai mangé?");
		typed("j’ai manger ", "j’ai manger ");
		// The space of French comes first, and Backspace gives back what was typed.
		typed("j’ai manger !", "j’ai mangé !");
		k.back();
		eq("j’ai manger !");
		typed("je vais manger.", "je vais manger.");
	}

	@Test
	public void aSignWithItsOwnSpaceEndsTheWordToo() throws Exception {
		open();
		k.f.e.clear();
		field();
		write("j’ai manger");
		k.value("\u202f!");
		eq("j’ai mangé\u202f!");
	}

	@Test
	public void aWordCutInTwoIsOne() throws Exception {
		open();
		typed("bon jour ", "bonjour ");
		typed("Bon jour ", "Bonjour ");
		typed("c'est impor tant.", "c’est important.");
		typed("un bon livre ", "un bon livre ");
		// The first half was corrected on the way: « import » expects no « tant », but « peu » expects « de ».
		typed("un pru de pain ", "un peu de pain ");
		// A dash or two spaces are there on purpose.
		typed("bon-jour ", "bon-jour ");
	}

	/** A sign that only cuts the sentence tells of the word before it too, and a word with « œ » is never joined. */
	@Test
	public void whatCutsTheSentenceTellsAsWell() throws Exception {
		open();
		typed("(j'ai manger )", "(j’ai mangé )");
		typed("j'ai manger, puis dormi ", "j’ai mangé, puis dormi ");
		typed("bon cœur ", "bon cœur ");
	}

	/** A word sent away does not come back by joining its halves. */
	@Test
	public void aWordSentAwayIsNotJoined() throws Exception {
		open();
		k.learned().ban("bonjour");
		typed("bon jour ", "bon jour ");
	}

	/** Backspace parts the two words again: they stay two from then on, without being learned as one. */
	@Test
	public void twoWordsGivenBackStayTwo() throws Exception {
		open();
		typed("bon jour ", "bonjour ");
		k.back();
		eq("bon jour ");
		Assert.assertFalse(k.learned().owns("bon jour"));
		// Here and in every other field.
		typed("bon jour ", "bon jour ");
		typed("impor tant ", "important ");
	}

	/** Words everybody types often are judged as on the first day. */
	@Test
	public void useDoesNotBlindTheCorrection() throws Exception {
		open();
		for (int i = 0; i < 5; i++) {
			typed("je vais manger ce soir ", "je vais manger ce soir ");
			typed("un bon livre pour ce jour ", "un bon livre pour ce jour ");
		}
		Assert.assertTrue(k.learned().owns("manger") && k.learned().owns("jour"));
		typed("j'ai manger ce soir.", "j’ai mangé ce soir.");
		typed("j’ai manger.", "j’ai mangé.");
		typed("bon jour ", "bonjour ");
	}

	/** A word given back stays, whatever the sentence. */
	@Test
	public void aWordGivenBackStays() throws Exception {
		open();
		typed("j'ai manger.", "j’ai mangé.");
		k.back();
		eq("j’ai manger.");
		typed("j'ai manger.", "j’ai manger.");
	}

	/** Only where the user lets Space correct. */
	@Test
	public void turnedOffNothingIsChanged() throws Exception {
		open();
		set(Clavier.CORRECT, Clavier.CORRECTS[1]);
		typed("j’ai manger !", "j’ai manger !");
		typed("bon jour ", "bon jour ");
	}
}
