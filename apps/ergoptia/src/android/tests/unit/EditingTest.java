package keyboard;

import android.content.*;
import android.graphics.*;
import android.os.*;
import android.text.*;
import android.view.*;
import android.view.inputmethod.*;
import android.widget.*;
import java.io.*;
import java.util.List;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.*;

/** Undo and the selection. */
public class EditingTest extends Bench {

	/** Undo goes back word by word, whatever changed the text, and redo goes forth again. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void undo() throws Exception {
		start(1170);
		Store.prefs(k)
			.edit()
			.putBoolean("words_fr", false)
			.putBoolean("words_en", false)
			.putBoolean("caps", false)
			.commit();
		after("un deux trois");
		k.word();
		k.word();
		eq("un ");
		k.tool(0);
		eq("un deux trois");
		k.tool(0);
		eq("un deux ");
		k.tool(0);
		eq("un ");
		k.act("redo");
		k.act("redo");
		eq("un deux trois");
		k.act("redo");
		eq("un ");
		k.act("redo");
		eq("un ");
		k.tool(0);
		eq("un deux trois");
		// A change after an undo leaves nothing to redo.
		k.value("x");
		k.act("redo");
		eq("un deux troisx");
		// Only what differs is written again, and the cursor is where it was.
		Selection.setSelection(k.f.e, 3);
		k.move(0);
		k.value("y");
		eq("un ydeux troisx");
		k.tool(0);
		eq("un deux troisx");
		Assert.assertEquals(3, Selection.getSelectionEnd(k.f.e));
		// Another field, or one that tells nothing.
		k.onStartInput(k.i, false);
		k.tool(0);
		eq("un deux troisx");
		k.f.mute = true;
		k.value("z");
		k.tool(0);
		eq("un zdeux troisx");
	}

	/** Around the cursor: the word, then its sentence, then everything. */
	@Test
	public void selection() {
		String t = "Un essai. Deux mots ici ! Fin\nAutre ligne";
		int[] r = { 12, 12 };
		for (String want : new String[] { "Deux", "Deux mots ici !", t }) {
			r = Words.grow(t, r[0], r[1]);
			Assert.assertEquals(want, t.substring(r[0], r[1]));
		}
		r = Words.grow(t, t.length(), t.length());
		Assert.assertEquals("ligne", t.substring(r[0], r[1]));
		r = Words.grow(t, r[0], r[1]);
		Assert.assertEquals("Autre ligne", t.substring(r[0], r[1]));
		Assert.assertArrayEquals(new int[] { 0, 0 }, Words.grow("", 0, 0));
	}

	@Test
	public void selectionChanges() {
		Assert.assertEquals("L’été À Saint-Malo", Words.recased("l’été à saint-malo"));
		Assert.assertEquals("L’ÉTÉ À SAINT-MALO", Words.recased("L’été À Saint-Malo"));
		Assert.assertEquals("l’été à saint-malo", Words.recased("L’ÉTÉ À SAINT-MALO"));
		Assert.assertEquals("bonjour le monde", Words.recased("bonJour le Monde"));
		Assert.assertEquals("A", Words.recased("a"));
		Assert.assertEquals("a", Words.recased("A"));
		Assert.assertEquals("123", Words.recased("123"));
	}

	/** The cases both phones replay. */
	@Test
	public void everySelectionOfTheSharedCases() throws Exception {
		org.json.JSONArray cases = ExtrasTest.shared("selection_vectors.json", "cases");
		Assert.assertTrue(cases.length() > 12);
		for (int i = 0; i < cases.length(); i++) {
			org.json.JSONObject x = cases.getJSONObject(i);
			String text = x.getString("text");
			Assert.assertEquals(x.toString(), x.getString("quoted"), Selected.quoted(text));
			Assert.assertEquals(x.toString(), x.getString("bare"), Selected.bare(text));
			Assert.assertEquals(x.toString(), x.getString("tidy"), Selected.tidy(text));
		}
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void selectionChanged() throws Exception {
		start(1170);
		ready();
		k.f.commitText("un  été doux", 1);
		select(0, 12);
		Assert.assertEquals(":Hotstring;:Abc;:« »;:Espaces;:é → e;", bar());
		lay();
		shot(fr, "selection");
		// The five changes stand beside the button that hides the keyboard: the star leaves its word, no other is cut.
		Assert.assertEquals("Every change has room", 5, ((java.util.List<?>) g("tipBoxes")).size());
		tip("Espaces").run();
		eq("un été doux");
		select(0, 11);
		tip("é → e").run();
		eq("un ete doux");
		Assert.assertEquals(0, android.text.Selection.getSelectionStart(k.f.e));
		Assert.assertEquals(11, android.text.Selection.getSelectionEnd(k.f.e));
		select(3, 6);
		tip("Abc").run();
		eq("un Ete doux");
		select(3, 6);
		tip("« »").run();
		eq("un «\u00a0Ete\u00a0» doux");
		select(5, 5);
		Assert.assertFalse(bar(), bar().contains("Hotstring;"));
		Store.prefs(k).edit().putBoolean(Selected.ON, false).commit();
		select(3, 6);
		Assert.assertFalse(bar(), bar().contains(":Hotstring;"));
	}

	/** A text selected, ★, an abbreviation, ★: from then on the abbreviation writes the text. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void hotstringOfTheSelection() throws Exception {
		start(1170);
		ready();
		k.f.commitText("12 rue des Lilas\n44000 Nantes", 1);
		select(0, 29);
		k.value("★");
		Assert.assertEquals(":Annuler;:Abréviation à taper…;", bar());
		write("adr");
		Assert.assertEquals(":Annuler;:adr★ → 12 rue des Lilas…;", bar());
		eq("12 rue des Lilas\n44000 Nantes");
		lay();
		shot(fr, "selection_hotstring");
		Assert.assertEquals("The way out has room", 2, ((java.util.List<?>) g("tipBoxes")).size());
		k.value("★");
		org.robolectric.shadows.ShadowLooper.idleMainLooper();
		select(29, 29);
		k.f.e.clear();
		write("adr★");
		eq("12 rue des Lilas\n44000 Nantes ");
		// Given up: the keys write in the application again.
		select(0, 5);
		k.value("★");
		tip("Annuler").run();
		select(30, 30);
		write("ok");
		eq("12 rue des Lilas\n44000 Nantes ok");
	}

	/** The button that reads the text aloud says that a password never is. */
	@Test
	public void aPasswordIsNotReadAloud() throws Exception {
		start(1170);
		ready();
		k.i.inputType = android.text.InputType.TYPE_CLASS_TEXT | android.text.InputType.TYPE_TEXT_VARIATION_PASSWORD;
		k.onStartInput(k.i, false);
		k.onStartInputView(k.i, false);
		k.tool(5);
		Assert.assertTrue(bar(), bar().contains("La lecture est coupée dans les mots de passe"));
	}

	/** Nothing selected, no field, no abbreviation or a sign that would cut it: nothing is written, nor kept. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void nothingToMakeAHotstringOf() throws Exception {
		start(1170);
		ready();
		k.f.commitText("un texte", 1);
		Selected s = new Selected(k);
		Assert.assertFalse("nothing is selected", s.make());
		String mine = Store.mine(k);
		select(3, 8);
		k.value("★");
		k.value("★");
		Assert.assertEquals(":Annuler;:Abréviation à taper…;", bar());
		write("a = b");
		Assert.assertEquals(":Annuler;:Sans = entre deux espaces;", bar());
		k.value("★");
		Assert.assertEquals(mine, Store.mine(k));
		tip("Annuler").run();
		select(8, 8);
		select(3, 8);
		Tip change = tip("« »");
		Fake field = k.f;
		k.f = null;
		change.run();
		Assert.assertFalse("no field", s.make());
		k.f = field;
		eq("un texte");
		Store.prefs(k).edit().putBoolean(Selected.ON, false).commit();
		Assert.assertFalse("turned off", s.make());
		Store.prefs(k).edit().putBoolean(Selected.ON, true).commit();
		StringBuilder all = new StringBuilder();
		for (int i = 0; i < 6000; i++) all.append('a');
		k.f.e.clear();
		k.f.commitText(all, 1);
		select(0, 6000);
		Assert.assertFalse("too long to be read at each move", s.make());
	}

	private static String grown(String text, int start, int end) {
		int[] r = Words.grow(text, start, end);
		return text.substring(r[0], r[1]);
	}

	/** What holds a word together, and what ends a sentence only at its place. */
	@Test
	public void selectedWhole() {
		Assert.assertEquals("porte-clé_2", grown("un porte-clé_2 ici", 5, 5));
		Assert.assertEquals("a😀b", grown("a😀b c", 1, 1));
		Assert.assertEquals("Il vaut 3.14 fois.", grown("Il vaut 3.14 fois. Fin", 8, 12));
		Assert.assertEquals("Fin.", grown("Oui. Fin.", 5, 8));
		Assert.assertEquals("the end of the text is a stop", "Fin.", grown("Fin.", 0, 3));
		Assert.assertEquals("Un", grown("Un mot", 0, 0));
	}

	/** An accent goes with its letter; one that has none is no letter. */
	@Test
	public void letters() {
		Assert.assertEquals(0, Words.letterBefore("e\u0301\u0302", 3));
		Assert.assertEquals(2, Words.letterBefore("\u0301\u0302", 2));
		Assert.assertEquals(0, Words.letterBefore("", 0));
		Assert.assertEquals(3, Words.letterAfter("e\u0301\u0302", 0));
		Assert.assertEquals(0, Words.letterAfter("\u0301e", 0));
		Assert.assertEquals(0, Words.letterAfter("", 0));
		Assert.assertEquals("oeuf ete", Words.fold("ŒUF ÉTÉ"));
		Assert.assertEquals("abc", Words.fold("ABC"));
		Assert.assertEquals("", Words.fold(""));
	}
}
