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
}
