package keyboard;

import android.app.*;
import android.content.*;
import android.net.Uri;
import android.view.*;
import android.widget.*;
import java.io.*;
import java.util.*;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.*;

/** The page of the learned words: each change is on the disk, reaches the keyboard, and can be taken back. */
@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
public class WordsPageTest extends Options {

	/** Opens the page over words typed this often. */
	private void taught(Object... words) throws Exception {
		open(1170);
		Learned l = new Learned(k);
		for (int i = 0; i < words.length; i += 2) for (int n = 0; n < (Integer) words[i + 1]; n++) l.typed(
			"le " + words[i]
		);
		l.save();
		written();
		a.show(Reglages.WORDS);
		settle(a);
	}

	private View root() {
		return a.getWindow().getDecorView();
	}

	private EditText hinted(View w, String hint) {
		if (w instanceof EditText && hint.contentEquals("" + ((EditText) w).getHint())) return (EditText) w;
		if (w instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) w).getChildCount(); i++) {
			EditText f = hinted(((ViewGroup) w).getChildAt(i), hint);
			if (f != null) return f;
		}
		return null;
	}

	private void described(String name) {
		View w = named(root(), name);
		Assert.assertNotNull(name, w);
		w.performClick();
		settle();
	}

	/** Presses the row that says this. */
	private void row(String text) {
		View w = says(root(), text);
		Assert.assertNotNull(text, w);
		while (!w.isClickable()) w = (View) w.getParent();
		w.performClick();
		settle();
	}

	private void answer(String text, int button) {
		AlertDialog d = dialog();
		if (text != null) hinted(d.getWindow().getDecorView(), "Mot, par exemple un nom ou un terme de métier").setText(
			text
		);
		d.getButton(button).performClick();
		settle();
	}

	private String known() {
		return new Learned(k).known().toString();
	}

	@Test
	public void forgottenThenBack() throws Exception {
		taught("Zorblax", 3, "bonjuor", 2);
		shot(root(), "words_page");
		described("Oublier « bonjuor »");
		Assert.assertEquals("[Zorblax]", known());
		Assert.assertNull(says(root(), "bonjuor"));
		shot(root(), "words_undo");
		described("Oublier « Zorblax »");
		Assert.assertEquals("[]", known());
		press(root(), "Annuler");
		Assert.assertEquals("[Zorblax]", known());
		press(root(), "Annuler");
		Assert.assertEquals("[Zorblax, bonjuor]", known());
		Assert.assertNull("nothing left to take back", says(root(), "Annuler"));
	}

	/** A damaged list is said to be, and can be forgotten though it gives no word. */
	@Test
	public void damaged() throws Exception {
		open(1170);
		Store.write(Learned.file(k), "{");
		new Learned(k);
		a.show(Reglages.WORDS);
		settle(a);
		Assert.assertNotNull(says(root(), Shared.Texts.WORDS_DAMAGED));
		press(root(), "Ajouter un mot");
		answer("Quuxville", DialogInterface.BUTTON_POSITIVE);
		press(root(), "Annuler");
		Assert.assertEquals("[]", known());
		Assert.assertTrue("only the user forgets it", Damaged.any(Learned.file(k)));
		press(root(), "Tout oublier");
		settle();
		Assert.assertFalse(Damaged.any(Learned.file(k)));
		Assert.assertNull(says(root(), Shared.Texts.WORDS_DAMAGED));
		Assert.assertNull("nothing more to forget", says(root(), "Tout oublier"));
		press(root(), "Annuler");
		Assert.assertEquals("[]", known());
		Assert.assertFalse("an empty list is no damage", Damaged.any(Learned.file(k)));
	}

	/** The keyboard follows at once: it offers a word added here, and no longer the one that was wrong. */
	@Test
	public void addedAndCorrected() throws Exception {
		taught("bonjuor", 2);
		press(root(), "Ajouter un mot");
		answer("Quuxville", DialogInterface.BUTTON_POSITIVE);
		Assert.assertTrue(known(), new Learned(k).owns("Quuxville"));
		p.edit().putInt(Learned.TIMES, 5).commit();
		Assert.assertTrue("offered whatever the user chose", new Learned(k).owns("Quuxville"));
		p.edit().remove(Learned.TIMES).commit();
		row("bonjuor");
		answer("bonjour", DialogInterface.BUTTON_POSITIVE);
		Assert.assertEquals("[Quuxville, bonjour]", known());
		Learned l = new Learned(k);
		Assert.assertEquals("the word before it knows it too", "[bonjour]", l.next("le ", 3).toString());
		idle();
		k.f.e.clear();
		write("quuxv");
		Assert.assertTrue(bar(), bar().contains(":Quuxville;"));
	}

	/** What cannot be a word is refused, with the reason, and changes nothing. */
	@Test
	public void refused() throws Exception {
		taught("Zorblax", 3);
		String was = Learned.text(k);
		String[] wrong = { "", "ab", "deux mots", "a1b2c3", "mot.", String.join("", Collections.nCopies(41, "a")) };
		for (String w : wrong) {
			press(root(), "Ajouter un mot");
			answer(w, DialogInterface.BUTTON_POSITIVE);
			Assert.assertEquals(Learned.refusal(w), ShadowToast.getTextOfLatestToast());
			Assert.assertEquals(w, was, Learned.text(k));
		}
		Assert.assertNull(says(root(), "Annuler"));
	}

	@Test
	public void sentAwayAndBack() throws Exception {
		taught("Zorblax", 3);
		row("Zorblax");
		answer(null, DialogInterface.BUTTON_NEUTRAL);
		Assert.assertEquals("[zorblax]", new Learned(k).banned().toString());
		row("zorblax");
		Assert.assertEquals("[]", new Learned(k).banned().toString());
		press(root(), "Annuler");
		press(root(), "Annuler");
		Assert.assertEquals("[Zorblax]", known());
	}

	/** A few letters, accents aside, in any order; a long list comes piece by piece. */
	@Test
	public void searchedAndSorted() throws Exception {
		List<Object> l = new ArrayList<>();
		for (int i = 0; i < WordsPage.SHOWN + 5; i++) l.addAll(
			Arrays.asList("mot" + (char) ('a' + i / 26) + (char) ('a' + (i % 26)), 2)
		);
		l.addAll(Arrays.asList("Énée", 4, "abaca", 1));
		taught(l.toArray());
		Assert.assertNotNull(says(root(), WordsPage.SHOWN + 7 + " mots"));
		Assert.assertNull(says(root(), "motcm"));
		press(root(), "Montrer la suite");
		Assert.assertNotNull(says(root(), "motcm"));
		hinted(root(), "Chercher un mot appris").setText("ene");
		settle();
		Assert.assertNotNull(says(root(), "Énée"));
		Assert.assertNotNull(says(root(), "1 mot"));
		hinted(root(), "Chercher un mot appris").setText("zzz");
		settle();
		Assert.assertNotNull(says(root(), "Aucun mot appris ne contient « zzz »."));
		hinted(root(), "Chercher un mot appris").setText("");
		press(root(), "De A à Z");
		Assert.assertTrue(high("abaca") < high("Énée") && high("Énée") < high("motaa"));
		Assert.assertNotNull(says(root(), "Écrit 1 fois, aujourd’hui. Pas encore proposé"));
		press(root(), "Fréquents");
		Assert.assertTrue(high("Énée") < high("motaa"));
	}

	/** The place of a word's row in the list. */
	private int high(String word) {
		View row = says(root(), word);
		while (!row.isClickable()) row = (View) row.getParent();
		return ((ViewGroup) row.getParent()).indexOfChild(row);
	}

	@Test
	public void exportedThenImported() throws Exception {
		taught("Zorblax", 3, "vert", 2);
		row("Exporter les mots");
		Assert.assertEquals(
			Intent.ACTION_CREATE_DOCUMENT,
			Shadows.shadowOf(a).getNextStartedActivityForResult().intent.getAction()
		);
		Uri u = Uri.parse("content://org.test/mots.txt");
		ByteArrayOutputStream out = new ByteArrayOutputStream();
		Shadows.shadowOf(k.getContentResolver()).registerOutputStream(u, out);
		a.onActivityResult(WordsPage.EXPORT, Activity.RESULT_OK, new Intent().setData(u));
		Assert.assertEquals("Zorblax\t3\nvert\t2\n", out.toString("UTF-8"));
		press(root(), "Tout oublier");
		Assert.assertEquals("[]", known());
		Shadows.shadowOf(k.getContentResolver()).registerInputStream(
			u,
			new ByteArrayInputStream((out.toString("UTF-8") + "\r\ncode42\t7\nlibellule\n").getBytes("UTF-8"))
		);
		a.onActivityResult(WordsPage.IMPORT, Activity.RESULT_OK, new Intent().setData(u));
		settle();
		Assert.assertNotNull(says(root(), "3 mots ajoutés, 1 ligne laissée"));
		Assert.assertEquals("[libellule, Zorblax, vert]", known());
		press(root(), "Annuler");
		press(root(), "Annuler");
		Assert.assertEquals("[Zorblax, vert]", known());
	}

	/** The field to try stays with its text from page to page, over each of them, until its line turns it off. */
	@Test
	public void tried() throws Exception {
		open(1170);
		EditText t = hinted(root(), "Essayer le clavier ici");
		Assert.assertFalse("the keyboard stays closed until the field is pressed", t.isFocused());
		t.setText("bjr");
		for (int i = Reglages.MENU; i < Reglages.PAGES.length; i++) {
			a.show(i);
			settle(a);
			Assert.assertSame(t, hinted(root(), "Essayer le clavier ici"));
			Assert.assertTrue(t.isShown());
		}
		Assert.assertEquals("bjr", "" + t.getText());
		described("Vider le champ d’essai");
		Assert.assertEquals("", "" + t.getText());
		a.show(Reglages.MENU);
		settle(a);
		row("Champ d’essai en bas des pages");
		Assert.assertFalse(t.isShown());
	}

	/** A corrected word keeps what came before and after it, and adds its count to the good spelling known already. */
	@Test
	public void correctedInItsPairs() throws Exception {
		open(1170);
		Learned l = new Learned(k);
		for (int i = 0; i < 2; i++) for (String s : new String[] {
			"le bonjuor",
			"le bonjuor matin",
			"un bonjour",
			"un soir",
		})
			l.typed(s);
		l.rename("inconnu", "autre");
		l.rename("bonjuor", "bonjuor");
		Assert.assertTrue("neither changed anything", l.known().contains("bonjuor") && !l.known().contains("autre"));
		l.rename("bonjuor", "bonjour");
		l.save();
		l = new Learned(k);
		Assert.assertFalse(l.known().contains("bonjuor"));
		Assert.assertTrue(Learned.text(k), Learned.text(k).contains("\"bonjour\":[4,"));
		Assert.assertEquals("[bonjour]", l.next("le ", 3).toString());
		Assert.assertEquals("[matin]", l.next("bonjour ", 3).toString());
		Assert.assertTrue(l.next("un ", 3).contains("soir"));
		l.add("bonjour", 2);
		l.save();
		Assert.assertTrue("a word added again keeps its count", Learned.text(k).contains("\"bonjour\":[4,"));
	}

	/** When a word was typed is said as people say it. */
	@Test
	public void saidWhen() {
		String[] said = { "aujourd’hui", "hier", "il y a 5 jours" };
		int[] days = { 100, 99, 95 };
		for (int i = 0; i < days.length; i++) Assert.assertEquals(
			"Écrit 3 fois, " + said[i],
			WordsPage.used(new ergopti.dictionary.LearnedCore.Entry("mot", "mot", "", 3, days[i]), 2, 100)
		);
	}

	/** A file without a word changes nothing, several bad lines are counted, and learning turned off is said. */
	@Test
	public void otherFiles() throws Exception {
		taught("Zorblax", 3);
		Assert.assertEquals(null, imported("12\n\n--\n"));
		Assert.assertEquals("Aucun mot à ajouter dans ce fichier", ShadowToast.getTextOfLatestToast());
		Assert.assertEquals("[Zorblax]", known());
		Assert.assertEquals("1 mot ajouté, 2 lignes laissées", imported("libellule\tbeaucoup\n12\nun deux\n"));
		Assert.assertEquals("1 mot ajouté", imported("papillon\n"));
		press(root(), "Récents");
		Assert.assertTrue(high("libellule") < high("papillon"));
		p.edit().putBoolean(Learned.ON, false).commit();
		a.show(Reglages.WORDS);
		settle(a);
		Assert.assertNotNull(
			says(root(), "L’apprentissage est désactivé dans la page Suggestions : ces mots ne servent plus.")
		);
	}

	private String imported(String text) throws Exception {
		Uri u = Uri.parse("content://org.test/" + text.length());
		Shadows.shadowOf(k.getContentResolver()).registerInputStream(u, new ByteArrayInputStream(text.getBytes("UTF-8")));
		a.onActivityResult(WordsPage.IMPORT, Activity.RESULT_OK, new Intent().setData(u));
		settle(a);
		return FilesTest.undone(root());
	}

	/** The message about a change leaves when it is closed, and the change stays. */
	@Test
	public void closedMessage() throws Exception {
		taught("Zorblax", 3);
		described("Oublier « Zorblax »");
		described("Fermer ce message");
		Assert.assertNull(FilesTest.undone(root()));
		Assert.assertEquals("[]", known());
	}
}
