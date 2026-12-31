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

/** The settings when a file, a word or a key refuses: what is said, and that nothing was lost. */
@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
public class PagesEdgesTest extends Options {

	private View root() {
		return a.getWindow().getDecorView();
	}

	private List<EditText> fields(View w) {
		List<EditText> l = new ArrayList<>();
		if (w instanceof EditText) l.add((EditText) w);
		else if (w instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) w).getChildCount(); i++) l.addAll(
			fields(((ViewGroup) w).getChildAt(i))
		);
		return l;
	}

	private Object of(Object o, String field) throws Exception {
		java.lang.reflect.Field f = o.getClass().getDeclaredField(field);
		f.setAccessible(true);
		return f.get(o);
	}

	/** An application that gives no file, as one whose card was taken out. */
	public static final class Closed extends ContentProvider {

		@Override
		public android.content.res.AssetFileDescriptor openAssetFile(Uri u, String mode) {
			return null;
		}

		@Override
		public boolean onCreate() {
			return true;
		}

		@Override
		public android.database.Cursor query(Uri u, String[] p, String s, String[] a, String o) {
			return null;
		}

		@Override
		public String getType(Uri u) {
			return null;
		}

		@Override
		public Uri insert(Uri u, ContentValues v) {
			return null;
		}

		@Override
		public int delete(Uri u, String s, String[] a) {
			return 0;
		}

		@Override
		public int update(Uri u, ContentValues v, String s, String[] a) {
			return 0;
		}
	}

	/** A file nobody can write says so, on both pages that export; the words and the settings stay. */
	@Test
	public void aFileThatIsClosed() throws Exception {
		open(1170);
		Learned l = new Learned(k);
		l.add("Zorglub", 3);
		l.save();
		written();
		Uri u = Uri.parse("content://org.test/closed");
		Robolectric.buildContentProvider(Closed.class).create("org.test");
		int[][] all = {
			{ Reglages.WORDS, WordsPage.EXPORT },
			{ Reglages.BACKUP, BackupPage.SAVE },
		};
		for (int[] one : all) {
			a.show(one[0]);
			settle(a);
			a.onActivityResult(one[1], Activity.RESULT_OK, new Intent().setData(u));
			settle();
			String said = "" + ShadowToast.getTextOfLatestToast();
			Assert.assertTrue(
				one[0] + " " + said,
				said.contains("fichier inaccessible") || says(root(), "fichier inaccessible") != null
			);
		}
		Assert.assertEquals("[Zorglub]", new Learned(k).known().toString());
	}

	/** Words spelled alike but for an accent keep one order, and a word written as it was changes nothing. */
	@Test
	public void wordsSpelledAlike() throws Exception {
		open(1170);
		Learned l = new Learned(k);
		for (String s : new String[] { "zété", "zete", "Zète", "abc" }) l.add(s, 3);
		l.save();
		written();
		a.show(Reglages.WORDS);
		settle(a);
		for (String order : new String[] { "Récents", "De A à Z" }) {
			press(root(), order);
			settle();
			List<String> seen = new ArrayList<>();
			seen(root(), Arrays.asList("abc", "Zète", "zete", "zété"), seen);
			Assert.assertEquals(order, "[abc, Zète, zete, zété]", seen.toString());
		}
		String was = Learned.text(k);
		View w = says(root(), "zete");
		while (!w.isClickable()) w = (View) w.getParent();
		w.performClick();
		settle();
		dialog().getButton(AlertDialog.BUTTON_POSITIVE).performClick();
		settle();
		Assert.assertEquals(was, Learned.text(k));
		Assert.assertNull("nothing to take back", says(root(), "Annuler"));
	}

	private static void seen(View w, List<String> of, List<String> to) {
		if (w instanceof TextView && of.contains("" + ((TextView) w).getText())) to.add("" + ((TextView) w).getText());
		if (w instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) w).getChildCount(); i++) seen(
			((ViewGroup) w).getChildAt(i),
			of,
			to
		);
	}

	/** A change that cannot be taken back says why, and stays. */
	@Test
	public void theWayBackIsClosed() throws Exception {
		open(1170);
		Learned l = new Learned(k);
		l.add("Zorglub", 3);
		l.save();
		written();
		a.show(Reglages.WORDS);
		settle(a);
		press(root(), "Tout oublier");
		settle();
		Assert.assertEquals("[]", new Learned(k).known().toString());
		File part = new File(k.getFilesDir(), "mots-appris.part");
		Assert.assertTrue(part.mkdir());
		press(root(), "Annuler");
		settle();
		Assert.assertTrue(
			"" + ShadowToast.getTextOfLatestToast(),
			("" + ShadowToast.getTextOfLatestToast()).startsWith("Rien n’a changé : ")
		);
		Assert.assertEquals("[]", new Learned(k).known().toString());
		Assert.assertTrue(part.delete());
	}

	/** A file of far too many words gives those there is room for, and says how many had none. */
	@Test
	public void aFileOfTooManyWords() throws Exception {
		open(1170);
		a.show(Reglages.WORDS);
		settle(a);
		StringBuilder b = new StringBuilder();
		int n = Learned.MOST_WORDS + 3;
		for (int i = 0; i < n; i++) {
			b.append("mot");
			for (int x = i, j = 0; j < 4; j++, x /= 26) b.append((char) ('a' + (x % 26)));
			b.append('\n');
		}
		Uri u = Uri.parse("content://org.test/many");
		Shadows.shadowOf(k.getContentResolver()).registerInputStream(
			u,
			new ByteArrayInputStream(b.toString().getBytes("UTF-8"))
		);
		a.onActivityResult(WordsPage.IMPORT, Activity.RESULT_OK, new Intent().setData(u));
		settle();
		Assert.assertNotNull(
			says(
				root(),
				Shared.Texts.LEARNED_IMPORTED_ADDED.replace("{count}", "" + Learned.MOST_WORDS) +
					"\n" +
					Shared.Texts.LEARNED_IMPORTED_FULL.replace("{count}", "3")
			)
		);
	}

	/** A key a layout does not have can be given one, a dead key stays when nothing is written over it, and both go back. */
	@Test
	public void aKeyOfOnesOwn() throws Exception {
		open(1170);
		Dialogues ask = (Dialogues) of(a, "ask");
		Layout l = Store.layout(k);
		String dead = null;
		for (Map.Entry<String, String[]> e : l.rows.entrySet())
			if (Layout.isDead(e.getValue()[0]) || Layout.isDead(e.getValue()[1])) dead = e.getKey();
		Assert.assertNotNull("a layout with a dead key", dead);
		for (String code : new String[] { "KeyInconnue", dead }) {
			String[] was = l.rows.get(code);
			ask.key(code);
			settle();
			List<EditText> t = fields(dialog().getWindow().getDecorView());
			Assert.assertEquals(4, t.size());
			for (EditText one : t) one.setText("");
			t.get(2).setText("ß");
			dialog().getButton(AlertDialog.BUTTON_POSITIVE).performClick();
			settle();
			String[] is = Store.layout(k).rows.get(code);
			Assert.assertEquals(code, "ß", is[2]);
			for (int i : new int[] { 0, 1, 3 })
				Assert.assertEquals(code + " " + i, was != null && Layout.isDead(was[i]) ? was[i] : null, is[i]);
			ask.key(code);
			settle();
			dialog().getButton(AlertDialog.BUTTON_NEUTRAL).performClick();
			settle();
			Assert.assertArrayEquals(code, was, Store.layout(k).rows.get(code));
		}
	}
}
