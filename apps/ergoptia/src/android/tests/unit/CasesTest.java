package keyboard;

import android.text.InputType;
import android.text.Selection;
import org.junit.Assert;
import org.junit.Test;

/** Shift on a word around the cursor, or on what is selected, changes its case. */
public class CasesTest extends Bench {

	private void text(String t, int from, int to) {
		k.f.e.clear();
		k.f.e.append(t);
		Selection.setSelection(k.f.e, from, to);
		k.onUpdateSelection(0, 0, from, to, -1, -1);
		v.shift = 0;
		v.byHand = false;
	}

	private void shift() throws Exception {
		tap(Board.SHIFT, null);
		k.onUpdateSelection(0, 0, Selection.getSelectionStart(k.f.e), Selection.getSelectionEnd(k.f.e), -1, -1);
	}

	@Test
	public void theWordAroundTheCursorGoesThroughTheCases() throws Exception {
		start(1080);
		text("un été chaud", 4, 4);
		for (String word : new String[] { "Été", "ÉTÉ", "été" }) {
			shift();
			eq("un " + word + " chaud");
			Assert.assertEquals("the cursor stays in its word", 4, Selection.getSelectionEnd(k.f.e));
			Assert.assertEquals("Shift does not wait for a letter too", 0, v.shift);
		}
		k.tool(0);
		eq("un ÉTÉ chaud");
	}

	@Test
	public void aSelectionStaysSelected() throws Exception {
		start(1080);
		text("dire à jean-pierre d’abord, puis", 7, 26);
		shift();
		eq("dire à Jean-Pierre D’abord, puis");
		Assert.assertEquals(7, Selection.getSelectionStart(k.f.e));
		Assert.assertEquals(26, Selection.getSelectionEnd(k.f.e));
		shift();
		eq("dire à JEAN-PIERRE D’ABORD, puis");
	}

	/** At the end of a word, « ? » comes with Shift; before a word, a capital may be about to be written. */
	@Test
	public void atTheEdgeOfAWordShiftIsShift() throws Exception {
		start(1080);
		for (int at : new int[] { 0, 2, 3, 6 }) {
			text("un mot", at, at);
			shift();
			eq("un mot");
			Assert.assertEquals("at " + at, 1, v.shift);
			v.shift = 0;
		}
	}

	@Test
	public void itIsLeftAloneWhereItMayNot() throws Exception {
		start(1080);
		Store.prefs(k).edit().putBoolean(Clavier.CASES, false).commit();
		text("un mot", 4, 4);
		shift();
		eq("un mot");
		Store.prefs(k).edit().putBoolean(Clavier.CASES, true).commit();
		// A field that tells nothing of its text.
		k.f.mute = true;
		text("un mot", 4, 4);
		shift();
		eq("un mot");
		k.f.mute = false;
		field(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD);
		text("secret", 3, 3);
		shift();
		eq("secret");
		field(InputType.TYPE_CLASS_TEXT);
		text("12 34", 0, 5);
		Assert.assertFalse("nothing there has a case", k.cased());
	}

	@Test
	public void aWordWithBothCasesBecomesSmall() {
		Assert.assertEquals("iphone", Words.recased("iPhone"));
		Assert.assertEquals("A", Words.recased("a"));
		Assert.assertEquals("a", Words.recased("A"));
	}
}
