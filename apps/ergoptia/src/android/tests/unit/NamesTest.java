package keyboard;

import android.content.ContentProvider;
import android.content.ContentValues;
import android.content.Intent;
import android.content.pm.ActivityInfo;
import android.content.pm.ResolveInfo;
import android.database.Cursor;
import android.database.MatrixCursor;
import android.net.Uri;
import android.provider.ContactsContract;
import android.text.Selection;
import java.util.Arrays;
import java.util.Collections;
import org.junit.Assert;
import org.junit.Before;
import org.junit.Test;
import org.robolectric.Robolectric;
import org.robolectric.RuntimeEnvironment;
import org.robolectric.Shadows;
import org.robolectric.shadows.ShadowApplication;

/** The names of the contacts and of the applications, as words the keyboard knows and never writes down. */
public class NamesTest extends Bench {

	public static class Book extends ContentProvider {

		static String[] names;
		static int asked;
		static boolean refuses;

		public boolean onCreate() {
			return true;
		}

		public Cursor query(Uri u, String[] cols, String s, String[] a, String o) {
			asked++;
			if (refuses) throw new SecurityException("no right");
			Assert.assertArrayEquals(new String[] { ContactsContract.Contacts.DISPLAY_NAME_PRIMARY }, cols);
			MatrixCursor c = new MatrixCursor(cols);
			for (String n : names) c.addRow(new Object[] { n });
			return c;
		}

		public String getType(Uri u) {
			return null;
		}

		public Uri insert(Uri u, ContentValues v) {
			return null;
		}

		public int delete(Uri u, String s, String[] a) {
			return 0;
		}

		public int update(Uri u, ContentValues v, String s, String[] a) {
			return 0;
		}
	}

	private static ShadowApplication phone() {
		return Shadows.shadowOf(RuntimeEnvironment.getApplication());
	}

	@Before
	public void book() {
		Book.names = new String[] {
			"Zoélie Kervadec",
			"Zoélie O’Brannigan",
			"Zoéliane Martin-Kervadec",
			"zoe@example.org",
			"Agent 007",
			null,
		};
		Book.asked = 0;
		Book.refuses = false;
		Robolectric.buildContentProvider(Book.class).create(ContactsContract.AUTHORITY);
	}

	private void open(boolean contacts, boolean apps) throws Exception {
		if (contacts) phone().grantPermissions(Names.PERMISSION);
		Store.prefs(RuntimeEnvironment.getApplication())
			.edit()
			.putBoolean(Names.CONTACTS, contacts)
			.putBoolean(Names.APPS, apps)
			.commit();
		start(1080);
		ready();
		if (contacts || apps) known(true);
	}

	/** Waits until the keyboard has names, or has none any more. */
	private void known(boolean some) throws Exception {
		Names.Reader r = (Names.Reader) f(k, "named");
		for (int i = 0; i < 400 && r.names().isEmpty() == some; i++) Thread.sleep(10);
		Assert.assertEquals(some, !r.names().isEmpty());
	}

	/** The bar once this text is written before the cursor. */
	private String offers(String text) {
		k.f.e.clear();
		k.f.e.append(text);
		Selection.setSelection(k.f.e, text.length());
		k.onUpdateSelection(0, 0, text.length(), text.length(), -1, -1);
		return bar();
	}

	@Test
	public void aNameIsOfferedAndWritten() throws Exception {
		open(true, false);
		String l = offers("Voici zoe");
		Assert.assertTrue(l, l.contains(":Zoélie;"));
		// Two contacts bear it: it comes before the one that a single one has.
		Assert.assertTrue(l, l.indexOf("Zoélie;") < l.indexOf("Zoéliane;"));
		Assert.assertFalse(l, l.contains("example"));
		tip("Zoélie").run();
		eq("Voici Zoélie ");
		// After a capital, a name is what is meant.
		Assert.assertTrue(offers("Voici Kerv").startsWith(":Kervadec;"));
	}

	@Test
	public void aNameIsNoMistakeAndIsNotLearned() throws Exception {
		open(false, false);
		String typed = "Le Kervadec part ";
		String without = after(typed);
		Assert.assertEquals(typed, without);
		Learned l = ((java.util.concurrent.Future<Learned>) learned()).get();
		Assert.assertTrue(l.memory() + pairs(l), pairs(l).contains("Kervadec"));
		l.forget("Kervadec");
		open(true, false);
		l = ((java.util.concurrent.Future<Learned>) learned()).get();
		int before = count(pairs(l), "Kervadec");
		Assert.assertEquals(typed, after(typed));
		Assert.assertEquals(typed, after(typed));
		tipped("Voici Kerv");
		Assert.assertEquals("a name is written with the learned words", before, count(pairs(l), "Kervadec"));
	}

	private void tipped(String text) {
		offers(text);
		tip("Kervadec").run();
	}

	@SuppressWarnings("unchecked")
	private java.util.concurrent.Future<Learned> learned() throws Exception {
		return (java.util.concurrent.Future<Learned>) f(k, "learnedWords");
	}

	/** All that the file of the learned words would hold. */
	private static String pairs(Learned l) throws Exception {
		java.lang.reflect.Field f = Learned.class.getDeclaredField("core");
		f.setAccessible(true);
		ergopti.dictionary.LearnedCore.Memory m = (ergopti.dictionary.LearnedCore.Memory) f.get(l);
		StringBuilder b = new StringBuilder();
		for (ergopti.dictionary.LearnedCore.Entry e : m.words.values()) b.append(e.word).append(e.times).append('\n');
		for (ergopti.dictionary.LearnedCore.Entry e : ergopti.dictionary.LearnedCore.bestPairs(m))
			b.append(e.before).append(' ').append(e.word).append(e.times).append('\n');
		return b.toString();
	}

	private static int count(String all, String what) {
		return all.split(what, -1).length - 1;
	}

	@Test
	public void nothingIsReadBeforeItIsAsked() throws Exception {
		phone().grantPermissions(Names.PERMISSION);
		open(false, false);
		Assert.assertEquals(0, Book.asked);
		Assert.assertFalse(offers("Voici zoe").contains("Zoélie"));
		Store.prefs(k).edit().putBoolean(Names.CONTACTS, true).commit();
		known(true);
		Assert.assertTrue(offers("Et zoe").contains("Zoélie"));
		// Turned off, they are gone at once.
		Store.prefs(k).edit().putBoolean(Names.CONTACTS, false).commit();
		known(false);
		Assert.assertFalse(offers("Voici zoe").contains("Zoélie"));
	}

	@Test
	public void aReadingThatEndsTooLateBringsNothingBack() throws Exception {
		open(true, false);
		Names.Reader r = (Names.Reader) f(k, "named");
		java.lang.reflect.Field f = Names.Reader.class.getDeclaredField("last");
		f.setAccessible(true);
		Object slow = f.get(r);
		Names found = r.names();
		Store.prefs(k).edit().putBoolean(Names.CONTACTS, false).commit();
		r.ended(slow, found);
		Assert.assertTrue(r.names().isEmpty());
	}

	@Test
	public void withoutTheRightNoContactIsAskedFor() throws Exception {
		phone().denyPermissions(Names.PERMISSION);
		Store.prefs(RuntimeEnvironment.getApplication())
			.edit()
			.putBoolean(Names.CONTACTS, true)
			.putBoolean(Names.APPS, false)
			.commit();
		Assert.assertTrue(Names.read(RuntimeEnvironment.getApplication()).isEmpty());
		Assert.assertEquals(0, Book.asked);
		// Taken back between the question and the answer.
		phone().grantPermissions(Names.PERMISSION);
		Book.refuses = true;
		Assert.assertTrue(Names.read(RuntimeEnvironment.getApplication()).isEmpty());
		Assert.assertEquals(1, Book.asked);
	}

	@Test
	public void theApplicationsHaveNamesToo() throws Exception {
		ResolveInfo i = new ResolveInfo();
		i.activityInfo = new ActivityInfo();
		i.activityInfo.packageName = "org.example.app";
		i.activityInfo.name = "Main";
		i.nonLocalizedLabel = "Plokizap 2";
		Shadows.shadowOf(RuntimeEnvironment.getApplication().getPackageManager()).setResolveInfosForIntent(
			new Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER),
			Collections.singletonList(i)
		);
		open(false, true);
		Assert.assertTrue(offers("Avec plok").contains("Plokizap"));
		Assert.assertEquals(0, Book.asked);
	}

	/** A word of a language, or one sent away, is not offered as a name; two names at most take the bar. */
	@Test
	public void aNameThatIsAWordIsNotOfferedTwice() throws Exception {
		Book.names = new String[] { "Maison Zoulou", "Zouave Zouglou", "Zoubida Zoulaga", "Zoulema Zoumba" };
		open(true, false);
		String l = offers("Voici Zou");
		int names = 0;
		for (String n : new String[] { "Zouglou", "Zoubida", "Zoulaga", "Zoulema", "Zoumba" }) if (l.contains(n)) names++;
		Assert.assertEquals(l, 2, names);
		Assert.assertEquals(-1, offers("Voici Maiso").indexOf("Maison;", bar().indexOf("Maison;") + 1));
		Assert.assertFalse(offers("Voici (").contains("Zou"));
		k.learned().ban("Zoubida");
		Assert.assertFalse(offers("Voici Zoubi").contains("Zoubida"));
	}

	/** The names are read again after an hour, and not at each field. */
	@Test
	public void theyAreReadAgainWhenTheyAreOld() throws Exception {
		open(true, false);
		int first = Book.asked;
		k.onStartInputView(k.i, false);
		Thread.sleep(100);
		Assert.assertEquals(first, Book.asked);
		org.robolectric.shadows.ShadowSystemClock.advanceBy(java.time.Duration.ofHours(2));
		k.onStartInputView(k.i, false);
		for (int i = 0; i < 200 && Book.asked == first; i++) Thread.sleep(10);
		Assert.assertEquals(first + 1, Book.asked);
	}

	/** The menu asks for the contacts once: one touch turns them on, or passes, and it asks no more. */
	@Test
	public void theMenuAsksForTheContactsOnce() throws Exception {
		Reglages a = Robolectric.buildActivity(Reglages.class).create().get();
		android.provider.Settings.Secure.putString(
			a.getContentResolver(),
			android.provider.Settings.Secure.DEFAULT_INPUT_METHOD,
			a.getPackageName() + "/.Clavier"
		);
		android.view.inputmethod.InputMethodInfo mine = new android.view.inputmethod.InputMethodInfo(
			a.getPackageName(),
			a.getPackageName() + ".Clavier",
			"Ergopti",
			null
		);
		Shadows.shadowOf(
			(android.view.inputmethod.InputMethodManager) a.getSystemService(android.content.Context.INPUT_METHOD_SERVICE)
		).setEnabledInputMethodInfoList(Collections.singletonList(mine));
		for (String answer : new String[] { Shared.Texts.SETUP_CONTACTS_SKIP, Shared.Texts.SETUP_CONTACTS }) {
			Store.prefs(a).edit().remove(Names.ASKED).commit();
			Reglages menu = Robolectric.buildActivity(Reglages.class).setup().get();
			android.view.View root = menu.getWindow().getDecorView();
			java.util.ArrayList<android.view.View> found = new java.util.ArrayList<android.view.View>();
			root.findViewsWithText(found, answer, android.view.View.FIND_VIEWS_WITH_TEXT);
			android.view.View b = found.get(found.size() - 1);
			while (!b.hasOnClickListeners()) b = (android.view.View) b.getParent();
			b.performClick();
			Assert.assertEquals(
				answer.equals(Shared.Texts.SETUP_CONTACTS),
				Shadows.shadowOf(menu).getLastRequestedPermission() != null
			);
			Assert.assertNull(
				says(Robolectric.buildActivity(Reglages.class).setup().get().getWindow().getDecorView(), answer)
			);
		}
		// A choice made in the settings answers it too.
		Store.prefs(a).edit().remove(Names.ASKED).putBoolean(Names.CONTACTS, false).commit();
		Assert.assertNull(
			says(
				Robolectric.buildActivity(Reglages.class).setup().get().getWindow().getDecorView(),
				Shared.Texts.SETUP_CONTACTS_SKIP
			)
		);
	}

	/** The applications are known at first: Android asks nothing for them, and their names go nowhere. */
	@Test
	public void theApplicationsAreKnownAtFirst() {
		Assert.assertTrue(Shared.Defaults.NAME_APPS);
		Assert.assertFalse(Shared.Defaults.NAME_CONTACTS);
	}

	/** The question of Android comes with the switch, and a refusal turns it off again. */
	@Test
	public void theSwitchAsksAndARefusalTurnsItOff() throws Exception {
		phone().denyPermissions(Names.PERMISSION);
		Intent at = new Intent().putExtra(Reglages.PAGE, Reglages.OFFERS);
		Reglages a = Robolectric.buildActivity(Reglages.class, at).setup().get();
		android.view.View row = says(a.getWindow().getDecorView(), "Noms des contacts");
		while (!row.hasOnClickListeners()) row = (android.view.View) row.getParent();
		row.performClick();
		String[] asked = Shadows.shadowOf(a).getLastRequestedPermission().requestedPermissions;
		Assert.assertEquals("[" + Names.PERMISSION + "]", Arrays.toString(asked));
		int code = Shadows.shadowOf(a).getLastRequestedPermission().requestCode;
		a.onRequestPermissionsResult(code, asked, new int[] { -1 });
		Assert.assertFalse(Store.prefs(a).getBoolean(Names.CONTACTS, true));
		phone().grantPermissions(Names.PERMISSION);
		a.onRequestPermissionsResult(code, asked, new int[] { 0 });
		Assert.assertTrue(Store.prefs(a).getBoolean(Names.CONTACTS, false));
		// Off, then on again: Android agreed already, and is not asked twice.
		for (int i = 0; i < 2; i++) {
			row = says(a.getWindow().getDecorView(), "Noms des contacts");
			while (!row.hasOnClickListeners()) row = (android.view.View) row.getParent();
			row.performClick();
		}
		Assert.assertTrue(Store.prefs(a).getBoolean(Names.CONTACTS, false));
		Assert.assertEquals(code, Shadows.shadowOf(a).getLastRequestedPermission().requestCode);
	}

	@Test
	public void aNameIsCutIntoItsWords() {
		Names n = new Names();
		n.add("Jean-Loup d’Aubervilliers (dentiste) J. 06");
		Assert.assertEquals(Collections.singletonList("Jean-Loup"), n.suggest("jea"));
		Assert.assertEquals(Collections.singletonList("d’Aubervilliers"), n.suggest("d’au"));
		Assert.assertTrue(n.has("DENTISTE"));
		Assert.assertFalse(n.has("J"));
		Assert.assertFalse(n.has("06"));
		Assert.assertTrue(n.suggest("j").isEmpty());
		n.add("Zed- Zou Zoa Zoubir");
		Assert.assertEquals("the shortest, then by the alphabet", Arrays.asList("Zoa", "Zou", "Zoubir"), n.suggest("zo"));
		Assert.assertEquals(Collections.singletonList("Zed"), n.suggest("ze"));
	}

	private boolean learnable(String word) {
		return org.robolectric.util.ReflectionHelpers.callInstanceMethod(
			Clavier.class,
			k,
			"learnable",
			org.robolectric.util.ReflectionHelpers.ClassParameter.from(String.class, word)
		);
	}

	/** A long press learns a word nobody has: no name, no group of words, and nothing before the learned ones are read. */
	@Test
	public void whatALongPressMayLearn() throws Exception {
		open(true, false);
		Assert.assertTrue(learnable("Zorblax"));
		Assert.assertFalse("a contact bears it", learnable("Kervadec"));
		Assert.assertFalse("two words", learnable("Zorblax Truc"));
		Object read = learned();
		org.robolectric.util.ReflectionHelpers.setField(
			k,
			"learnedWords",
			new java.util.concurrent.FutureTask<Learned>(() -> null)
		);
		org.robolectric.util.ReflectionHelpers.setField(k, "showing", true);
		Assert.assertFalse("still being read", learnable("Zorblax"));
		org.robolectric.util.ReflectionHelpers.setField(k, "showing", false);
		org.robolectric.util.ReflectionHelpers.setField(k, "learnedWords", read);
	}
}
