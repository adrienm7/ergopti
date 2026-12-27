package keyboard;

import android.text.InputType;
import android.text.Selection;
import org.junit.Assert;
import org.junit.Test;
import org.robolectric.RuntimeEnvironment;

/** What users of phone keyboards complain of most: a text changed although nobody asked for it. */
public class LeftAloneTest extends Bench {

	private static final int SENTENCES =
		InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_CAP_SENTENCES | InputType.TYPE_TEXT_FLAG_MULTI_LINE;

	private void open() throws Exception {
		start(1170);
		ready();
	}

	private void typed(String keys, String expected) throws Exception {
		field(SENTENCES);
		Store.prefs(RuntimeEnvironment.getApplication()).edit().putBoolean("caps", false).commit();
		write(keys);
		Assert.assertEquals(keys, expected, k.f.e.toString());
	}

	/** Where the application says the cursor is now. */
	private void moved(int at) {
		Selection.setSelection(k.f.e, at);
		k.onUpdateSelection(0, 0, at, at, -1, -1);
	}

	// ----- Names of sites, files and users -----

	@Test
	public void aNameWithADotKeepsItsLetters() throws Exception {
		open();
		for (String s : new String[] {
			"monsite.fr ",
			"rapportfinal.pdf ",
			"prenom.nom@exemple.fr",
			"andre.martin@exemple.fr",
			"youtube.com ",
		})
			typed(s, s);
		// The end of a sentence is judged as before.
		typed("un rapportfinal. ", "un rapport final. ");
	}

	@Test
	public void theAddressIsLearnedAsTyped() throws Exception {
		open();
		typed("prenom.nom@exemple.fr ", "prenom.nom@exemple.fr ");
		Assert.assertEquals("[prenom.nom@exemple.fr]", Mails.known(Store.prefs(k)).toString());
	}

	@Test
	public void noHotstringInsideAName() throws Exception {
		open();
		for (String s : new String[] { "#youtube ", "@youtube ", "le_youtube " }) typed(s, s);
		typed("youtube ", "YouTube ");
	}

	// ----- Capitals -----

	private int shiftAfter(String text) {
		k.f.e.clear();
		k.f.e.append(text);
		moved(text.length());
		return v.shift;
	}

	@Test
	public void noCapitalAfterAnAbbreviation() throws Exception {
		open();
		for (String s : new String[] { "du pain, etc. ", "un fruit, p. ex. ", "je ne sais pas... " })
			Assert.assertEquals(s, 0, shiftAfter(s));
		for (String s : new String[] { "", "Fini. ", "Avec M. ", "« ", "Fini. «\u00a0" })
			Assert.assertEquals(s, 1, shiftAfter(s));
		Assert.assertEquals(0, shiftAfter("le «\u00a0"));
	}

	@Test
	public void aCapitalRefusedStaysRefused() throws Exception {
		open();
		Assert.assertEquals(1, shiftAfter("Fini. "));
		tap(Board.SHIFT, null);
		k.value("a");
		eq("Fini. a");
		k.back();
		moved(6);
		Assert.assertEquals(0, v.shift);
	}

	/** A field without capitals gets none from a quote either. */
	@Test
	public void theFieldDecides() throws Exception {
		open();
		field(InputType.TYPE_CLASS_TEXT);
		Assert.assertEquals(0, shiftAfter("« "));
	}

	// ----- Backspace -----

	@Test
	public void backspaceGivesTheTwoSpacesBack() throws Exception {
		open();
		typed("fini  ", "fini. ");
		k.back();
		eq("fini  ");
		// Asked once more, they stay.
		k.back();
		eq("fini ");
	}

	@Test
	public void noPeriodInAPhoneNumberNorInCode() throws Exception {
		open();
		typed("06 12 34 56 78  ", "06 12 34 56 78  ");
		typed("en 2022  ", "en 2022. ");
		field(SENTENCES | InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS);
		write("code  ");
		eq("code  ");
	}

	/** The correction was made at the end; Backspace elsewhere erases there. */
	@Test
	public void backspaceUndoesNothingWhereTheCursorWent() throws Exception {
		open();
		typed("la maison et la maisno ", "la maison et la maison ");
		moved(k.f.e.length());
		moved(10);
		k.back();
		eq("la maisonet la maison ");
	}

	// ----- Emojis and searches -----

	/** An emoji of the bar lends its space too: a sign takes it, Space does not double it. */
	@Test
	public void anEmojiForcesNoSpace() throws Exception {
		open();
		for (int i = 0; i < 200 && f(k, "emojis") == null; i++) Thread.sleep(50);
		for (String[] next : new String[][] {
			{ ".", "." },
			{ " ", " " },
			{ "a", " a" },
		}) {
			Tip emoji = null;
			String said = "";
			// Some are offered as hotstrings instead, and one emoji is enough.
			for (String word : new String[] { "chat", "banane", "robot", "girafe", "parapluie", "tortue", "maison" }) {
				if (emoji != null) break;
				said = "un " + word;
				field(SENTENCES);
				write(said);
				for (Tip t : v.tips) if (t.left == null && Character.isSurrogate(t.label.charAt(0))) emoji = t;
			}
			Assert.assertNotNull(bar(), emoji);
			emoji.run();
			write(next[0]);
			eq(said + " " + emoji.label + next[1]);
		}
	}

	/** Without French, the colon takes the space of a picked word, but a face gives it back. */
	@Test
	public void aFaceKeepsItsDistance() throws Exception {
		open();
		Store.prefs(k)
			.edit()
			.putBoolean(Predictor.LANGUAGE + "fr", false)
			.commit();
		for (String[] c : new String[][] {
			{ ":)", "hello :)" },
			{ ";-)", "hello ;-)" },
			{ ": )", "hello: )" },
			{ ":a", "hello:a" },
		}) {
			field(SENTENCES);
			java.lang.reflect.Method take = Clavier.class.getDeclaredMethod("take", int.class, String.class);
			take.setAccessible(true);
			take.invoke(k, 0, "hello");
			eq("hello ");
			write(c[0]);
			eq(c[1]);
		}
	}

	/** A letter erased twice and typed back twice is meant. */
	@Test
	public void aLetterTypedBackTwiceIsMeant() throws Exception {
		open();
		field(SENTENCES);
		Store.prefs(k).edit().putBoolean("caps", false).commit();
		write("il faut fiar");
		k.back();
		write("r");
		k.back();
		write("re ");
		eq("il faut fiare ");
		write("il faut fiar");
		k.back();
		write("re ");
		eq("il faut fiare il faut faire ");
	}

	/** What one looks for is no sentence. */
	@Test
	public void aSearchHasNoCapitalNorPeriod() throws Exception {
		open();
		k.i.imeOptions = android.view.inputmethod.EditorInfo.IME_ACTION_SEARCH;
		field(SENTENCES);
		Assert.assertEquals(0, shiftAfter(""));
		k.f.e.clear();
		write("chat  ");
		eq("chat  ");
	}
}
