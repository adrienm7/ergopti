package keyboard;

import android.text.InputType;
import android.text.Selection;
import org.junit.Assert;
import org.junit.Test;

/** Shift held in a word, or tapped on what is selected, changes its case. */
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

	/** Held until the long press. */
	private void hold() throws Exception {
		float[] p = at(Board.SHIFT, null);
		ev(0, p[0], p[1]);
		org.robolectric.shadows.ShadowLooper.idleMainLooper(
			KeyboardView.HOLD_MS + 10,
			java.util.concurrent.TimeUnit.MILLISECONDS
		);
		ev(1, p[0], p[1]);
		lay();
	}

	@Test
	public void theWordAtTheCursorGoesThroughTheCases() throws Exception {
		start(1080);
		text("un été chaud", 4, 4);
		for (String word : new String[] { "Été", "ÉTÉ", "été" }) {
			hold();
			eq("un " + word + " chaud");
			Assert.assertEquals("the cursor stays in its word", 4, Selection.getSelectionEnd(k.f.e));
			Assert.assertEquals("Shift does not wait for a letter too", 0, v.shift);
		}
		k.tool(0);
		eq("un ÉTÉ chaud");
		text("bonjour", 7, 7);
		hold();
		eq("Bonjour");
		text("un mot", 3, 3);
		hold();
		eq("un Mot");
		// Without a word there, a long press is an ordinary one.
		text("un  mot", 3, 3);
		hold();
		eq("un  mot");
		Assert.assertEquals(1, v.shift);
	}

	/** « ß » has two capitals: the cursor stays between the same letters. */
	@Test
	public void theCursorFollowsAWordThatGetsLonger() throws Exception {
		start(1080);
		text("eine Straße hier", 10, 10);
		for (String word : new String[] { "STRASSE", "strasse" }) {
			hold();
			eq("eine " + word + " hier");
			Assert.assertEquals("before the last letter", 11, Selection.getSelectionEnd(k.f.e));
		}
		text("ΟΔΟΣ", 2, 2);
		hold();
		eq("οδος");
		Assert.assertEquals(2, Selection.getSelectionEnd(k.f.e));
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

	/** In a word, a tap is for the next key: « ? » at its end, or Backspace, which then removes what follows. */
	@Test
	public void aTapWaitsForTheNextKey() throws Exception {
		start(1080);
		for (int at : new int[] { 0, 2, 3, 4, 6 }) {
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
		hold();
		eq("un mot");
		Store.prefs(k).edit().putBoolean(Clavier.CASES, true).commit();
		// A field that tells nothing of its text.
		k.f.mute = true;
		text("un mot", 4, 4);
		hold();
		eq("un mot");
		k.f.mute = false;
		field(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD);
		text("secret", 3, 3);
		hold();
		eq("secret");
		field(InputType.TYPE_CLASS_NUMBER);
		text("abc", 0, 3);
		Assert.assertFalse("a field of digits", k.cased(false));
		field(InputType.TYPE_CLASS_TEXT);
		String page = new String(new char[3000]).replace('\0', 'a');
		text(page, 0, page.length());
		Assert.assertFalse("a whole page", k.cased(false));
		text("12 34", 0, 5);
		Assert.assertFalse("nothing there has a case", k.cased(false));
	}

	@Test
	public void aWordWithBothCasesBecomesSmall() {
		Assert.assertEquals("iphone", Words.recased("iPhone"));
		Assert.assertEquals("A", Words.recased("a"));
		Assert.assertEquals("a", Words.recased("A"));
	}
}
