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

	/** Two words after it tell what one alone did not; the word between stays, and Backspace gives everything back. */
	@Test
	public void theSecondWordAfterTellsMore() throws Exception {
		open();
		typed("Quelle et la ", "Quelle et la ");
		typed("Quelle et la plus ", "Quelle est la plus ");
		k.back();
		eq("Quelle et la plus ");
		typed("Je paye par carte ", "Je paye par carte ");
	}

	/** What changes before a word tells of it in turn: a sentence is put right whole, and Backspace gives it back. */
	@Test
	public void aWholeGroupAgreesInOneGo() throws Exception {
		open();
		typed("les voiture son rouge et ", "les voitures sont rouges et ");
		typed("il faut que tu fais la vaisselle ", "il faut que tu fasses la vaisselle ");
		typed("les photos que j’ai prises hier ", "les photos que j’ai prises hier ");
		typed("les voiture son rouge.", "les voitures sont rouges.");
		k.back();
		eq("les voitures son rouge.");
	}

	/** « ; » is on the key of « , », beside « j »: the letter missed is known once the next word is. */
	@Test
	public void aSignInThePlaceOfALetterIsThatLetter() throws Exception {
		open();
		typed(";e ", ";e ");
		typed(";e suis ", "Je suis ");
		typed(",e suis ", "Je suis ");
		// Typed with fingers, the place where they fell is known for the word before too.
		k.f.e.clear();
		field();
		letters(",e");
		k.value(" ");
		letters("suis");
		k.value(" ");
		eq("Je suis ");
		k.back();
		eq(",e suis ");
		write(",e suis ");
		eq(",e suis ,e suis ");
		// Shift writes the sign after its French space, which goes with it.
		k.f.e.clear();
		field();
		k.value("\u202f;");
		write("e suis ");
		eq("Je suis ");
		k.back();
		eq("\u202f;e suis ");
		Assert.assertFalse("a sign is never learned as a word", k.learned().owns(";e"));
	}

	/** The sign ended a word that was corrected at once; signs meant, codes and addresses stay. */
	@Test
	public void aSignThatWasMeantStays() throws Exception {
		open();
		typed("oui,merci beaucoup ", "oui,merci beaucoup ");
		typed("la version 3.5 est là ", "la version 3.5 est là ");
		typed("un fichier mp3 et du covid19 ", "un fichier mp3 et du covid19 ");
		k.i.inputType = android.text.InputType.TYPE_CLASS_TEXT | android.text.InputType.TYPE_TEXT_VARIATION_URI;
		typed(";e suis ", ";e suis ");
	}

	/** The comma missed for the letter beside it. */
	@Test
	public void aLetterInThePlaceOfTheCommaIsTheComma() throws Exception {
		open();
		typed("demainj je viens ", "demain, je viens ");
		typed("demainj ", "demain, ");
		k.back();
		eq("demainj ");
	}

	/** Shift is beside « é » here: a finger that fell on its edge inside a word wanted the letter. */
	@Test
	public void aTouchOnShiftIsTheLetterBesideIt() throws Exception {
		open();
		k.f.e.clear();
		field();
		write("une ");
		letters("pr");
		slip(Board.SHIFT, "KeyZ");
		letters("sentation");
		k.value(" ");
		letters("est");
		k.value(" ");
		eq("une présentation est ");
		// Twice at once it was meant, or taken back; and what is erased takes its touch along.
		for (boolean erased : new boolean[] { false, true }) {
			k.f.e.clear();
			field();
			write("une ");
			letters("pr");
			slip(Board.SHIFT, "KeyZ");
			if (erased) for (int i = 0; i < 2; i++) tap(Board.BACK, null);
			else slip(Board.SHIFT, "KeyZ");
			v.shift = 0;
			letters(erased ? "prsentation" : "sentation");
			k.value(" ");
			Assert.assertTrue(k.f.e.toString(), k.f.e.toString().endsWith("entation "));
		}
		// In the middle of the key it was meant.
		k.f.e.clear();
		field();
		write("une ");
		letters("pr");
		tap(Board.SHIFT, null);
		letters("sentation");
		k.value(" ");
		letters("est");
		k.value(" ");
		eq("une prSentation est ");
	}

	/** Backspace, under « x » on the columns of a Kinesis, took the letter before away where that one was meant. */
	@Test
	public void aTouchOnBackspaceIsTheLetterBesideIt() throws Exception {
		open();
		Store.prefs(k).edit().putString("shapeFold", "kinesis_advantage").commit();
		Store.choose(k, "qwerty");
		org.robolectric.shadows.ShadowLooper.idleMainLooper();
		lay();
		k.f.e.clear();
		field();
		write("une ");
		letters("conne");
		slip(Board.BACK, codeOf("x"));
		eq("une conn");
		letters("ion");
		k.value(" ");
		letters("est");
		k.value(" ");
		eq("une connexion est ");
		// Twice, the letters had to go.
		k.f.e.clear();
		field();
		write("une ");
		letters("conner");
		slip(Board.BACK, codeOf("x"));
		slip(Board.BACK, codeOf("x"));
		letters("ion");
		k.value(" ");
		letters("est");
		k.value(" ");
		Assert.assertFalse(k.f.e.toString(), k.f.e.toString().contains("connexion"));
	}

	/** Under « é » and « à » here, ★ writes the letter before it once more: a finger on its edge wanted the letter above. */
	@Test
	public void aTouchOnTheStarIsTheLetterBesideIt() throws Exception {
		open();
		k.f.e.clear();
		field();
		write("un ");
		letters("gén");
		slip(Board.STAR, codeOf("é"));
		eq("un génn");
		letters("ral");
		k.value(" ");
		eq("un général ");
		k.back();
		eq("un génnral ");
		// The first letter of a word: nothing stands before to be doubled.
		k.f.e.clear();
		field();
		write("un ");
		slip(Board.STAR, codeOf("é"));
		letters("tudiant");
		k.value(" ");
		eq("un étudiant ");
		// Asked for in the middle of its key, or where a word has two of the letter, the star stays what it is.
		k.f.e.clear();
		field();
		write("une ");
		letters("bon");
		slip(Board.STAR, codeOf("é"));
		letters("e");
		k.value(" ");
		eq("une bonne ");
	}

	/** Enter on its edge after no word, after a number, before a space, before a number, or in a field of code: a line all the same. */
	@Test
	public void aLineThatCutNoWordStays() throws Exception {
		open();
		for (String[] lines : new String[][] {
			{ "un ", "ing " },
			{ "par3", "ing " },
			{ "par", " " },
			{ "par", "i3g " },
		}) {
			k.f.e.clear();
			field();
			write(lines[0]);
			slip(Board.ENTER, codeOf("k"));
			String first = k.f.e.toString();
			Assert.assertTrue(first, first.endsWith("\n"));
			write(lines[1]);
			Assert.assertTrue(k.f.e.toString(), k.f.e.toString().startsWith(first));
		}
		k.f.e.clear();
		k.i.inputType |= android.text.InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS;
		field();
		write("par");
		slip(Board.ENTER, codeOf("k"));
		write("ing ");
		eq("par\ning ");
	}

	/** What the keys touched is told from what stands in the text, and only while the two agree. */
	@Test
	public void theStarIsReadBackOnlyWhereItWas() throws Exception {
		open();
		Predictor p = k.words();
		p.lift();
		Assert.assertEquals("bonnour", p.starred("bonnour"));
		for (String x : new String[] { "b", "o", "n", "★", "o", "u", "r" }) p.touch(x, 1, 1);
		Assert.assertEquals("bon★our", p.starred("bonnour"));
		Assert.assertEquals("another word stands there", "bonjour", p.starred("bonjour"));
		Assert.assertEquals("the star came before it", "our", p.starred("our"));
		Assert.assertEquals("★our", p.starred("★our"));
	}

	/** The keys of a word that ended, its last sign or letter touched near the edge of the key beside. */
	private void ended(Predictor p, String word, int at, String beside) throws Exception {
		p.lift();
		for (int i = 0; i < word.length(); i++) {
			float[] on = middle(word.substring(i, i + 1)),
				to = i == at ? middle(beside) : on;
			// Just before the border of the two keys.
			p.touch(word.substring(i, i + 1), on[0] + (to[0] - on[0]) * .48f, on[1] + (to[1] - on[1]) * .48f);
		}
		p.lift();
	}

	private float[] middle(String letter) throws Exception {
		Layout l = (Layout) g("layout");
		for (Board.Key q : ((Board) g("board")).keys)
			if (q.kind == Board.CHAR && letter.equals(l.at(q.code, 0))) return new float[] { q.x + q.w / 2, q.y + q.h / 2 };
		throw new AssertionError(letter);
	}

	/** The word after it comes when the fingers are gone: where they fell for the word before still tells what was meant. */
	@Test
	public void theTouchesOfTheWordBeforeAreKept() throws Exception {
		open();
		Predictor p = k.words();
		p.lift();
		Assert.assertEquals("robe", p.correctBefore("la rbe", "rbe", "est", null));
		Assert.assertEquals("car", p.unsigned("la ", "ca'", "est"));
		ended(p, "rbe", 1, "u");
		Assert.assertEquals("rue", p.correctBefore("la rbe", "rbe", "est", null));
		ended(p, "ca'", 2, "p");
		Assert.assertEquals("cap", p.unsigned("la ", "ca'", "est"));
	}

	/** Two halves the engine cannot read, or written on purpose, stay on their lines. */
	@Test
	public void aLineIsJoinedOnlyInAWord() throws Exception {
		open();
		Predictor p = k.words();
		float[] at = { 14, 4 };
		Assert.assertNull(p.unbroken("un ", "par", at, "i-ng", Predictor.OPEN));
		Assert.assertNull(p.unbroken("un ", "cœ", at, "ur", Predictor.OPEN));
		Assert.assertEquals("PARKING", p.unbroken("UN ", "PAR", at, "ING", Predictor.OPEN));
		Assert.assertEquals("parking", p.unbroken("un ", "par", at, "Ing", Predictor.OPEN));
	}

	/** Under « k » here, Enter cut the word in two lines: a finger on its edge wanted the letter above. */
	@Test
	public void aTouchOnEnterIsTheLetterBesideIt() throws Exception {
		open();
		k.f.e.clear();
		field();
		write("un ");
		letters("par");
		slip(Board.ENTER, codeOf("k"));
		eq("un part\n");
		letters("ing");
		k.value(" ");
		eq("un parking ");
		k.back();
		eq("un part\ning ");
		// Given back once, it stays as it was written while the field is there.
		k.f.e.clear();
		write("un ");
		letters("par");
		slip(Board.ENTER, codeOf("k"));
		letters("ing");
		k.value(" ");
		Assert.assertTrue(k.f.e.toString(), k.f.e.toString().contains("\n"));
		// In the middle of its key it was meant, and two words are two lines.
		for (String[] lines : new String[][] {
			{ "par", "ing", "", "un part\n" },
			{ "bon", "jour", "edge", "un bon\n" },
		}) {
			k.f.e.clear();
			field();
			write("un ");
			letters(lines[0]);
			if (lines[2].isEmpty()) tap(Board.ENTER, null);
			else slip(Board.ENTER, codeOf("k"));
			letters(lines[1]);
			k.value(" ");
			Assert.assertTrue(k.f.e.toString(), k.f.e.toString().startsWith(lines[3]));
		}
	}

	private String codeOf(String letter) throws Exception {
		for (Board.Key q : ((Board) g("board")).keys)
			if (q.kind == Board.CHAR && letter.equals(((Layout) g("layout")).at(q.code, 0))) return q.code;
		throw new IllegalArgumentException("no key for " + letter);
	}

	private void letters(String all) throws Exception {
		for (char c : all.toCharArray()) {
			v.shift = Character.isUpperCase(c) ? 1 : v.shift;
			tap(Board.CHAR, codeOf(String.valueOf(c)));
		}
	}

	/** Presses a key at its point the nearest to another one. */
	private void slip(int kind, String beside) throws Exception {
		float unit = (float) g("unit"),
			row = (float) g("rowH");
		float[] to = at(Board.CHAR, beside);
		for (Board.Key q : ((Board) g("board")).keys) {
			if (q.kind != kind) continue;
			float left = (float) g("side") + q.x * unit,
				top = (float) g("keysTop") + q.y * row,
				x = Math.max(left + unit * .05f, Math.min(to[0], left + (q.w - .05f) * unit)),
				y = Math.max(top + row * .05f, Math.min(to[1], top + (q.h - .05f) * row));
			ev(0, x, y);
			ev(1, x, y);
			lay();
			return;
		}
		throw new IllegalArgumentException("no key " + kind);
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

	/** Enter ends the sentence as a period does, before it sends or goes to the next line; Backspace gives the word back. */
	@Test
	public void enterCorrectsTheLastWord() throws Exception {
		open();
		int[][] fields = {
			{
				android.text.InputType.TYPE_TEXT_FLAG_MULTI_LINE,
				android.view.inputmethod.EditorInfo.IME_FLAG_NO_ENTER_ACTION,
			},
			{ 0, android.view.inputmethod.EditorInfo.IME_ACTION_SEND },
		};
		java.util.Iterator<String> verbs = java.util.Arrays.asList("manger", "regarder", "terminer", "demander").iterator();
		for (int[] f : fields) {
			String line = f[0] == 0 ? "" : "\n";
			k.i.inputType = android.text.InputType.TYPE_CLASS_TEXT | f[0];
			k.i.imeOptions = f[1];
			for (String gap : new String[] { "", " " }) {
				// A word given back stays from then on: each time another one.
				String verb = verbs.next(),
					stem = verb.substring(0, verb.length() - 2);
				k.f.e.clear();
				field();
				write("j’ai " + verb + gap);
				k.enter();
				eq("j’ai " + stem + "é" + gap + line);
				k.back();
				eq("j’ai " + verb + gap + line);
			}
			k.f.e.clear();
			field();
			write("je vais trouver");
			k.enter();
			eq("je vais trouver" + line);
			Store.prefs(k).edit().putBoolean(Clavier.CORRECT_SENT, false).commit();
			k.f.e.clear();
			field();
			write("j’ai trouver");
			k.enter();
			eq("j’ai trouver" + line);
			Store.prefs(k).edit().putBoolean(Clavier.CORRECT_SENT, true).commit();
		}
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
