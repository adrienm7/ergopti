package keyboard;

import android.app.*;
import android.content.*;
import android.net.Uri;
import android.view.*;
import android.widget.*;
import ergopti.hotstrings.Exchange;
import java.io.*;
import java.util.*;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.*;

/** The page of the user's own hotstrings: the editor, what comes from a computer, and what goes to it. */
@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
public class OwnPageTest extends Options {

	private static final Uri FILE = Uri.parse("content://org.test/personal_hotstrings.toml");

	/** Opens the page over these hotstrings. */
	private void over(Exchange.Entry... own) throws Exception {
		open(1170);
		p.edit()
			.putString("mine", Mine.write(Arrays.asList(own)))
			.commit();
		a.show(Reglages.HOTSTRINGS);
		settle(a);
	}

	private static Exchange.Entry own(String trigger, String output, int flags) {
		return new Exchange.Entry(trigger, output, flags);
	}

	private View root() {
		return a.getWindow().getDecorView();
	}

	private View asked() {
		return dialog().getWindow().getDecorView();
	}

	private void row(View all, String text) {
		View w = says(all, text);
		Assert.assertNotNull(text, w);
		while (!w.isClickable()) w = (View) w.getParent();
		w.performClick();
		settle();
	}

	private static List<EditText> fields(View w) {
		List<EditText> l = new ArrayList<>();
		if (w instanceof EditText) l.add((EditText) w);
		if (w instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) w).getChildCount(); i++) l.addAll(
			fields(((ViewGroup) w).getChildAt(i))
		);
		return l;
	}

	private void answer(int button) {
		dialog().getButton(button).performClick();
		settle();
	}

	private String kept() {
		StringBuilder b = new StringBuilder();
		for (Exchange.Entry e : Mine.read(Store.mine(k)))
			b.append(e.trigger).append('=').append(e.output).append('/').append(e.flags).append(' ');
		return b.toString().trim();
	}

	private void imported(String file) throws Exception {
		Shadows.shadowOf(k.getContentResolver()).registerInputStream(
			FILE,
			new ByteArrayInputStream(file.getBytes("UTF-8"))
		);
		a.onActivityResult(OwnPage.IMPORT, Activity.RESULT_OK, new Intent().setData(FILE));
		settle(a);
	}

	/** A choice in the list that is open. */
	private void choose(int at) {
		ListView l = dialog().getListView();
		l.performItemClick(null, at, at);
		settle();
	}

	@Test
	public void writtenThenChangedThenRemoved() throws Exception {
		over();
		row(root(), Shared.Texts.OWN_ADD);
		answer(AlertDialog.BUTTON_POSITIVE);
		Assert.assertEquals(Shared.Texts.OWN_NEEDS_BOTH, ShadowToast.getTextOfLatestToast());
		Assert.assertEquals("", kept());
		row(root(), Shared.Texts.OWN_ADD);
		List<EditText> f = fields(asked());
		f.get(0).setText(" a = b★ ");
		f.get(1).setText("un\ndeux ");
		inside(asked()).setChecked(true);
		answer(AlertDialog.BUTTON_POSITIVE);
		Assert.assertEquals("a = b★=un\ndeux/19", kept());
		row(root(), "a = b★");
		Assert.assertTrue(inside(asked()).isChecked());
		inside(asked()).setChecked(false);
		answer(AlertDialog.BUTTON_POSITIVE);
		Assert.assertEquals("a = b★=un\ndeux/3", kept());
		row(root(), "a = b★");
		answer(AlertDialog.BUTTON_NEUTRAL);
		Assert.assertEquals("", kept());
	}

	/** The spaces a computer gave stay when the rest is changed. */
	@Test
	public void theSpacesOfAComputerStay() throws Exception {
		over(own("x", " y ", 2));
		row(root(), "x");
		inside(asked()).setChecked(true);
		answer(AlertDialog.BUTTON_POSITIVE);
		Assert.assertEquals("x= y /18", kept());
	}

	@Test
	public void whatBothHaveIsAskedBeforeAnythingChanges() throws Exception {
		String file =
			"[[mine]]\n\"a\" = { output = \"1\" }\n\"b\" = { output = \"2\" }\n\"c\" = { output = \"3\" }\n" +
			"\"s\" = { output = \"S\", is_word = true }\n\"n\" = { output = \"N\", final_result = true }\n" +
			"\"m\" = { action = \"media_next\" }\n\"k\" = { output = \"(){Left}\" }\n\"t\" = { output = \"{date}\", template = true }\n" +
			"\"o\" = { output = \"O\", enabled = false }\n\"e\" = { output = \"\" }\nnothing here\n[[more]]\n\"a\" = { output = \"4\" }\n";
		over(own("a", "A", 1), own("b", "B", 1), own("c", "3", 1), own("s", "S", 1));
		String before = kept();
		imported(file);
		shot(asked(), "own_import");
		Assert.assertEquals(before, kept());
		for (String text : new String[] {
			Shared.Texts.OWN_ADDED_ONE,
			Shared.Texts.OWN_SAME_ONE,
			"Téléphone : A\nOrdinateur : 1",
			Shared.Texts.OWN_BOTH_ALIKE,
			"m : lance une action de l’ordinateur\nk : appuie sur une touche que le téléphone n’a pas\n" +
				"t : son texte se calcule pendant la frappe\no : désactivée sur l’ordinateur\ne : sans texte\n" +
				"a : une autre du fichier a la même abréviation\nLigne 12 : illisible",
		})
			Assert.assertNotNull(text, says(asked(), text));
		answer(AlertDialog.BUTTON_NEGATIVE);
		Assert.assertEquals(before, kept());
		imported(file);
		AlertDialog all = dialog();
		row(asked(), Shared.Texts.OWN_ALL);
		choose(1);
		row(all.getWindow().getDecorView(), "b");
		choose(2);
		row(all.getWindow().getDecorView(), "c");
		choose(0);
		all.getButton(AlertDialog.BUTTON_POSITIVE).performClick();
		settle();
		Assert.assertEquals("a=1/0 c=3/1 s=S/1 n=N/16", kept());
		Assert.assertEquals(Shared.Texts.OWN_DONE, ShadowToast.getTextOfLatestToast());
	}

	/** One question alone has no answer for all, and nothing new has nothing to take. */
	@Test
	public void oneQuestionAndNone() throws Exception {
		over(own("a", "A", 1));
		imported("[[mine]]\n\"a\" = { output = \"1\" }\n");
		Assert.assertNull(says(asked(), Shared.Texts.OWN_ALL));
		Assert.assertNotNull(says(asked(), Shared.Texts.OWN_ADDED_NONE));
		answer(AlertDialog.BUTTON_POSITIVE);
		Assert.assertEquals("a=A/1", kept());
		imported("[[mine]]\n\"a\" = { output = \"A\", is_word = true }\n");
		Assert.assertEquals("Fermer", "" + dialog().getButton(AlertDialog.BUTTON_POSITIVE).getText());
		answer(AlertDialog.BUTTON_POSITIVE);
		Assert.assertEquals("a=A/1", kept());
	}

	@Test
	public void aFileThatCannotBeUsedChangesNothing() throws Exception {
		over(own("a", "A", 1));
		imported("[[mine]]\n\"b\" = { output = \"B\" }\n\"c\" = { output = \"C\n");
		Assert.assertNull(dialog());
		Assert.assertEquals("Rien n’a changé : ce fichier est abîmé à la ligne 3", ShadowToast.getTextOfLatestToast());
		Shadows.shadowOf(k.getContentResolver()).registerInputStream(
			FILE,
			new InputStream() {
				public int read() throws IOException {
					throw new IOException("parti");
				}
			}
		);
		a.onActivityResult(OwnPage.IMPORT, Activity.RESULT_OK, new Intent().setData(FILE));
		Assert.assertEquals("Rien n’a changé : le fichier ne s’ouvre pas (parti)", ShadowToast.getTextOfLatestToast());
		Shadows.shadowOf(k.getContentResolver()).registerOutputStream(
			FILE,
			new OutputStream() {
				public void write(int b) throws IOException {
					throw new IOException("plein");
				}
			}
		);
		a.onActivityResult(OwnPage.EXPORT, Activity.RESULT_OK, new Intent().setData(FILE));
		Assert.assertEquals("Le fichier n’a pas pu être écrit (plein)", ShadowToast.getTextOfLatestToast());
		Assert.assertEquals("a=A/1", kept());
	}

	@Test
	public void whatLeavesComesBack() throws Exception {
		over();
		Assert.assertNull("nothing to give", says(root(), Shared.Texts.OWN_WRITE));
		row(root(), Shared.Texts.OWN_READ);
		Assert.assertEquals(
			Intent.ACTION_OPEN_DOCUMENT,
			Shadows.shadowOf(a).getNextStartedActivityForResult().intent.getAction()
		);
		over(own("a★", "{Left}\n\"", 19), own("b", " é ", 8));
		row(root(), Shared.Texts.OWN_WRITE);
		Intent asked = Shadows.shadowOf(a).getNextStartedActivityForResult().intent;
		Assert.assertEquals("hotstrings-telephone.toml", asked.getStringExtra(Intent.EXTRA_TITLE));
		ByteArrayOutputStream out = new ByteArrayOutputStream();
		Shadows.shadowOf(k.getContentResolver()).registerOutputStream(FILE, out);
		a.onActivityResult(OwnPage.EXPORT, Activity.RESULT_OK, new Intent().setData(FILE));
		Assert.assertEquals(Shared.Texts.OWN_WRITTEN, ShadowToast.getTextOfLatestToast());
		String was = kept();
		p.edit().putString("mine", "[]").commit();
		imported(out.toString("UTF-8"));
		answer(AlertDialog.BUTTON_POSITIVE);
		Assert.assertEquals(was, kept());
	}

	/** What a computer marked final writes, and no other hotstring takes it again. */
	@Test
	public void aFinalOneFromAComputerIsFinalHere() throws Exception {
		over();
		imported("[[mine]]\n\"zq\" = { output = \"zqx\", auto_expand = true, final_result = true }\n");
		answer(AlertDialog.BUTTON_POSITIVE);
		Hotstrings.Entry found = null;
		for (Hotstrings.Entry e : Store.hotstrings(k).all) if (e.trigger.equals("zq")) found = e;
		Assert.assertEquals(Hotstrings.AUTO | Hotstrings.FINAL, found.flags);
	}
}
