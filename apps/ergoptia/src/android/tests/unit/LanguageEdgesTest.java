package keyboard;

import android.content.Context;
import android.content.ContextWrapper;
import android.net.ConnectivityManager;
import android.provider.Settings;
import android.view.View;
import android.view.ViewGroup;
import android.widget.TextView;
import java.io.File;
import java.io.FileNotFoundException;
import java.io.IOException;
import java.io.InputStream;
import java.nio.file.Files;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.List;
import java.util.TreeMap;
import java.util.concurrent.CountDownLatch;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;
import org.junit.After;
import org.junit.Assert;
import org.junit.Before;
import org.junit.Test;
import org.robolectric.RuntimeEnvironment;
import org.robolectric.Shadows;
import org.robolectric.annotation.Config;
import org.robolectric.shadows.ShadowLog;
import org.robolectric.shadows.ShadowLooper;
import org.robolectric.shadows.ShadowNetworkInfo;
import org.robolectric.util.ReflectionHelpers;
import org.robolectric.util.ReflectionHelpers.ClassParameter;

/** The files of the languages where they seldom are: cut short, in the way of one another, or on a phone that refuses. */
@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
public class LanguageEdgesTest extends Bench {

	private static final String DIGITS = "0123456789abcdef",
		KEPT = "language-files";
	private final Context c = RuntimeEnvironment.getApplication();
	private LanguageSite site;

	@Before
	public void online() {
		Web.net = site = new LanguageSite();
		network(ConnectivityManager.TYPE_WIFI);
	}

	@After
	public void putBack() {
		site.go.countDown();
		LanguageFiles.changed = null;
		LanguageFiles.arrived = null;
		LanguageFiles.inside = null;
		LanguageFiles.forget();
		Emoji.forget();
	}

	@SuppressWarnings("deprecation")
	private void network(int type) {
		Shadows.shadowOf((ConnectivityManager) c.getSystemService(Context.CONNECTIVITY_SERVICE)).setActiveNetworkInfo(
			ShadowNetworkInfo.newInstance(
				android.net.NetworkInfo.DetailedState.CONNECTED,
				type,
				0,
				true,
				android.net.NetworkInfo.State.CONNECTED
			)
		);
	}

	private void bare() {
		for (File f : LanguageFiles.folder(c).listFiles()) Assert.assertTrue(f.delete());
		c.getSharedPreferences(KEPT, 0).edit().clear().commit();
		LanguageFiles.forget();
	}

	private static File put(File folder, String name, byte[] all) throws IOException {
		File f = new File(folder, name);
		Files.write(f.toPath(), all);
		return f;
	}

	private void use(String code, boolean on) {
		Store.prefs(c)
			.edit()
			.putBoolean(Predictor.LANGUAGE + code, on)
			.commit();
	}

	private static boolean logged(String text) {
		for (ShadowLog.LogItem l : ShadowLog.getLogsForTag("Clavier")) if (l.msg.contains(text)) return true;
		return false;
	}

	// ----- One file -----

	private interface Asked {
		void run() throws Exception;
	}

	private static void refused(String why, Class<? extends Exception> kind, Asked a) {
		Assert.assertEquals(why, Assert.assertThrows(kind, a::run).getMessage());
	}

	/** A file that ends before what its first line says, wherever it does, is told as such. */
	@Test
	public void aFileCutShort() throws Exception {
		File f = put(c.getFilesDir(), "cut.gz", LanguageSite.packed("5 3\nab".getBytes("UTF-8")));
		refused("cut short", IOException.class, () -> LanguageFile.from(f, 1));
		InputStream first = LanguageFile.from(f, 0);
		byte[] b = new byte[8];
		Assert.assertEquals(2, first.read(b, 0, 8));
		refused("cut short", IOException.class, () -> first.read(b, 0, 8));
		first.close();
		byte[] digits = new byte[Shared.LanguageFiles.FIRST_LINE_MOST + 1];
		Arrays.fill(digits, (byte) '1');
		File endless = put(c.getFilesDir(), "endless.gz", LanguageSite.packed(digits));
		refused("no length", IOException.class, () -> LanguageFile.from(endless, 0));
	}

	// ----- The list -----

	private static JSONObject entry(String kind, String language) throws JSONException {
		String digest = DIGITS + DIGITS + DIGITS + DIGITS;
		return new JSONObject()
			.put("kind", kind)
			.put("language", language)
			.put("format", 1)
			.put("sha256", digest)
			.put("file", kind + "." + language + ".1." + DIGITS + ".gz")
			.put("release", Shared.LanguageFiles.RELEASE + 1)
			.put("date", "2026-12-29")
			.put("bytes", 10)
			.put("unpacked", 10);
	}

	private static List<FileCatalog.Entry> read(JSONObject... entries) throws JSONException {
		JSONObject all = new JSONObject().put("sequence", 1).put("published", "2026-12-29T20:00:00Z");
		return FileCatalog.read(all.put("files", new JSONArray(Arrays.asList(entries)))).files;
	}

	@Test
	public void anEntryIsWholeOrRefused() throws Exception {
		Assert.assertEquals(2, read(entry("words", "fr"), entry("layouts", "all")).size());
		refused("language", JSONException.class, () -> read(entry("words", "all")));
		refused("language", JSONException.class, () -> read(entry("layouts", "fr")));
		refused("language", JSONException.class, () -> read(entry("words", "F!")));
		for (Object no : new Object[] { 5, "", "yesterday", JSONObject.NULL })
			refused("date", JSONException.class, () -> read(entry("words", "fr").put("date", no)));
		refused("release", JSONException.class, () -> read(entry("words", "fr").put("release", "")));
	}

	private static List<String> files(List<FileCatalog.Entry> all) {
		List<String> r = new ArrayList<String>();
		for (FileCatalog.Entry e : all) r.add(e.file);
		return r;
	}

	/** Two entries for one need: the first this version reads serves, in the list as in the application. */
	@Test
	public void theFirstThatIsRead() throws Exception {
		List<String> french = Collections.singletonList("words.fr");
		JSONObject later = entry("words", "fr").put("format", 2),
			other = entry("words", "fr").put("sha256", "f" + DIGITS.substring(1) + DIGITS + DIGITS + DIGITS);
		other.put("file", "words.fr.1.f" + DIGITS.substring(1) + ".gz");
		String own = entry("words", "fr").getString("file");
		List<FileCatalog.Entry> both = read(entry("words", "fr"), later),
			inside = new ArrayList<FileCatalog.Entry>(read(entry("words", "fr")));
		inside.addAll(read(other));
		inside.addAll(0, read(later, entry("layouts", "all")));
		FileKeeper.Plan p = FileKeeper.plan(new FileCatalog(1, both), new ArrayList<String>(), french, inside);
		Assert.assertEquals("[" + own + "]", files(p.take).toString());
		Assert.assertEquals("[]", files(p.fetch).toString());
		p = FileKeeper.plan(new FileCatalog(1, read(other)), new ArrayList<String>(), french, read(entry("words", "fr")));
		Assert.assertEquals("the older serves until the newer comes", "[" + own + "]", files(p.take).toString());
		Assert.assertEquals("[" + other.getString("file") + "]", files(p.fetch).toString());
		p = FileKeeper.plan(null, new ArrayList<String>(), french, read(entry("words", "fr")));
		Assert.assertEquals("[" + own + "]", files(p.take).toString());
	}

	@Test
	public void nothingIsAskedTwiceAtOnce() {
		List<String> none = FileKeeper.wanted(new TreeMap<String, List<String>>());
		Assert.assertEquals("[emoji-names.all, layouts.all]", none.toString());
		FileKeeper k = new FileKeeper(Shared.LanguageFiles.KEY, none);
		k.look();
		k.looked(site.signed);
		FileKeeper.Network free = new FileKeeper.Network(false, false, false);
		Assert.assertNotNull(k.fetch(free));
		Assert.assertNull(k.fetch(free));
	}

	// ----- The folder -----

	/** Of two versions of a file the same one always serves, and what this version does not read never does. */
	@Test
	public void theOneThatServes() throws Exception {
		bare();
		File folder = LanguageFiles.folder(c);
		put(folder, "words.fr.9." + DIGITS + ".gz", new byte[1]);
		put(folder, "words.fr.part", new byte[1]);
		Assert.assertNull(LanguageFiles.stored(c, "words", "fr"));
		// The phone lists them in an order of its own: among so many, some come after the one that serves.
		for (String begin : "c a b d e f 9 8 7".split(" "))
			put(folder, "words.fr.1." + begin + DIGITS.substring(1) + ".gz", new byte[1]);
		Assert.assertTrue(LanguageFiles.stored(c, "words", "fr").getName().startsWith("words.fr.1.7"));
	}

	/** A phone that lets no folder be made holds no language: the keys write all the same. */
	@Test
	public void noFolder() throws Exception {
		bare();
		File folder = LanguageFiles.folder(c);
		Assert.assertTrue(folder.delete() && folder.createNewFile());
		Assert.assertNull(LanguageFiles.stored(c, "words", "fr"));
		Assert.assertTrue(logged("not made"));
		LanguageFiles.sync(c);
		came();
		Assert.assertEquals(0, LanguageFiles.in(folder).length);
		Assert.assertTrue(folder.isFile() && folder.delete());
	}

	/** Something in the place of the list, which cannot be read nor written: the files come all the same. */
	@Test
	public void theListCannotBeKept() throws Exception {
		bare();
		VaultTest.stuck(new File(LanguageFiles.folder(c), Shared.LanguageFiles.CATALOG_FILE));
		LanguageFiles.sync(c);
		came();
		Assert.assertTrue(logged("not read") && logged("catalog not kept"));
		Assert.assertNotNull(Languages.stored(c, "fr"));
	}

	/** The name of a file is taken while it comes: nothing half written is left, and it is said. */
	@Test
	public void aFileCannotTakeItsName() throws Exception {
		bare();
		site.go = new CountDownLatch(1);
		LanguageFiles.sync(c);
		site.half.await();
		File taken = new File(LanguageFiles.folder(c), site.name("words", "fr"));
		VaultTest.stuck(taken);
		site.go.countDown();
		came();
		Assert.assertTrue(taken.isDirectory() && logged("did not come"));
		for (String name : LanguageFiles.folder(c).list()) Assert.assertFalse(name, name.endsWith(".part"));
	}

	/** An application whose own files cannot be read was built wrong: it stops, and the log says where. */
	@Test
	public void theApplicationCannotReadItsOwn() throws Exception {
		bare();
		LanguageFiles.inside = new LanguageFiles.Inside() {
			public String[] names() throws IOException {
				throw new FileNotFoundException("language-files");
			}

			public InputStream open(String name) {
				throw new AssertionError(name);
			}
		};
		LanguageFiles.sync(c);
		came();
		Assert.assertTrue(logged("files of the languages"));
		Assert.assertTrue(site.asked.isEmpty());
	}

	/** Each application reads its own folder. */
	@Test
	public void anotherFolder() throws Exception {
		LanguageFiles.sync(c);
		came();
		File elsewhere = new File(c.getFilesDir(), "elsewhere");
		Context other = new ContextWrapper(c) {
			@Override
			public File getFilesDir() {
				return elsewhere;
			}

			@Override
			public Context getApplicationContext() {
				return this;
			}
		};
		LanguageFiles.sync(other);
		came();
		Assert.assertNotNull(LanguageFiles.stored(other, "words", "fr"));
	}

	/** What was made from words that left goes, what the others need stays. */
	@Test
	public void whatWasMadeFromWords() throws Exception {
		File made = c.getCodeCacheDir();
		String own = Languages.stored(c, "fr").getName().replace(".gz", "");
		File kept = put(made, own + ".bin", new byte[1]),
			former = put(made, "words.fr.1.old.bin", new byte[1]),
			left = put(made, "words.it.1.old.refused", new byte[1]),
			other = put(made, "words.it.1.old.txt", new byte[1]);
		Languages.clean(c);
		Assert.assertTrue(kept.exists() && other.exists());
		Assert.assertFalse(former.exists() || left.exists());
	}

	// ----- What is said -----

	@Test
	public void thoseWhoFollow() {
		int[] told = new int[2];
		LanguageFiles.changed = null;
		LanguageFiles.follow(() -> told[0]++);
		LanguageFiles.changed.run();
		LanguageFiles.follow(() -> told[1]++);
		LanguageFiles.changed.run();
		Assert.assertEquals("[2, 1]", Arrays.toString(told));
	}

	private void dated(String code, String day) {
		c.getSharedPreferences(KEPT, 0)
			.edit()
			.putString("date.words." + code, day)
			.commit();
	}

	/** The day told is the oldest of the languages chosen. */
	@Test
	public void theDayOfTheWords() {
		use("de", true);
		use("es", true);
		dated("fr", "2027-01-03");
		dated("en", "2027-01-02");
		dated("de", "2027-01-04");
		dated("es", "");
		String said = LanguageFiles.dated(c);
		Assert.assertTrue(said, said.contains("2 janvier 2027"));
		for (String code : new String[] { "fr", "en", "de" }) dated(code, "");
		Assert.assertEquals("", LanguageFiles.dated(c));
		dated("fr", "soon");
		refused("soon", IllegalStateException.class, () -> LanguageFiles.dated(c));
	}

	private JSONArray listed(String without, String unknown) throws Exception {
		String text = new String(site.signed, "UTF-8");
		JSONArray all = new JSONObject(text.substring(text.indexOf('\n') + 1)).getJSONArray("files"),
			r = new JSONArray();
		for (int i = 0; i < all.length(); i++) {
			JSONObject e = all.getJSONObject(i);
			String slot = e.getString("kind") + "." + e.getString("language");
			if (slot.equals(without)) continue;
			r.put(slot.equals(unknown) ? e.put("format", 9) : e);
		}
		return r;
	}

	/** Words the list lacks, and words for a later version, are told apart; those already here serve on. */
	@Test
	public void wordsThatAreNotOffered() throws Exception {
		bare();
		site.say("files", listed("words.fr", "words.en"));
		LanguageFiles.sync(c);
		came();
		Assert.assertEquals(Shared.FreshWords.WAITS_UNPUBLISHED, Languages.status(c, "fr"));
		Assert.assertEquals(Shared.FreshWords.WAITS_NEEDS_APP, Languages.status(c, "en"));
		words(c, "fr");
		site.number(1000);
		LanguageFiles.look(c);
		came();
		Assert.assertEquals("", Languages.status(c, "fr"));
	}

	/** The part that came is told once for each percent, and no more once nothing comes. */
	@Test
	public void howFarItIs() throws Exception {
		FileCatalog.Entry e = null;
		for (FileCatalog.Entry x : FileCatalog.open(site.signed, Shared.LanguageFiles.KEY, 0).catalog.files)
			if (x.slot().equals("words.fr")) e = x;
		bare();
		site.go = new CountDownLatch(1);
		LanguageFiles.sync(c);
		site.half.await();
		ShadowLooper.idleMainLooper();
		int[] told = new int[1];
		LanguageFiles.changed = () -> told[0]++;
		Web.Progress p = ReflectionHelpers.callStaticMethod(
			LanguageFiles.class,
			"follow",
			ClassParameter.from(FileCatalog.Entry.class, e)
		);
		p.read(e.bytes / 4);
		p.read(e.bytes / 4);
		ShadowLooper.idleMainLooper();
		Assert.assertEquals(1, told[0]);
		site.go.countDown();
		came();
		told[0] = 0;
		p.read(e.bytes);
		ShadowLooper.idleMainLooper();
		Assert.assertEquals(0, told[0]);
	}

	/** A newer file is known on a paid network: it waits, until the keyboard leaves on a free one. */
	@Test
	public void newerWordsOnceTheNetworkIsFree() throws Exception {
		LanguageFiles.sync(c);
		came();
		byte[][] now = LanguageFile.read(published("fr"));
		String name = site.publish("words", "fr", "2027-02-03", LanguageSite.file(now[0], now[1], new byte[] { 'x' }));
		network(ConnectivityManager.TYPE_MOBILE);
		LanguageFiles.sync(c);
		LanguageFiles.rests(c);
		LanguageFiles.look(c);
		came();
		c.getSharedPreferences(KEPT, 0)
			.edit()
			.putLong("looked", System.currentTimeMillis() / 1000)
			.commit();
		for (int type : new int[] { ConnectivityManager.TYPE_MOBILE, ConnectivityManager.TYPE_WIFI }) {
			network(type);
			LanguageFiles.rests(c);
			ShadowLooper.idleMainLooper(1, java.util.concurrent.TimeUnit.MINUTES);
			came();
		}
		Assert.assertEquals(name, Languages.stored(c, "fr").getName());
	}

	/** The keyboard leaves: it looks when a look is due, or when a newer file waits and the network costs nothing. */
	@Test
	public void whenTheKeyboardThatLeavesLooks() throws Exception {
		LanguageFiles.sync(c);
		came();
		Object said = ReflectionHelpers.getStaticField(LanguageFiles.class, "said");
		ReflectionHelpers.setField(said, "catalog", true);
		for (int i = 0; i < 8; i++) {
			boolean due = (i & 4) != 0,
				newer = (i & 2) != 0,
				free = (i & 1) != 0;
			ReflectionHelpers.setField(said, "newer", newer);
			network(free ? ConnectivityManager.TYPE_WIFI : ConnectivityManager.TYPE_MOBILE);
			c.getSharedPreferences(KEPT, 0)
				.edit()
				.putLong("looked", due ? 0 : System.currentTimeMillis() / 1000)
				.commit();
			LanguageFiles.rests(c);
			Assert.assertEquals(
				"case " + i,
				due || (newer && free),
				ReflectionHelpers.getStaticField(LanguageFiles.class, "quiet") != null
			);
			LanguageFiles.stirs();
		}
	}

	/** Files came while the keyboard was hidden, or never drawn yet: the keys are drawn again when it opens. */
	@Test
	public void filesThatComeWhileNobodyLooks() throws Exception {
		start(1170);
		java.util.Set<String> come = ReflectionHelpers.getField(k, "come");
		Object drawn = ReflectionHelpers.getField(k, "view");
		for (Object view : new Object[] { drawn, null }) {
			k.shown = false;
			ReflectionHelpers.setField(k, "dirty", false);
			ReflectionHelpers.setField(k, "view", view);
			come.add("hotstrings");
			ReflectionHelpers.callInstanceMethod(Clavier.class, k, "arrived");
			boolean dirty = ReflectionHelpers.getField(k, "dirty");
			Assert.assertTrue(dirty && come.isEmpty());
		}
		ReflectionHelpers.setField(k, "view", drawn);
		k.shown = true;
	}

	/** The words that are drawn are read once, and again only when the languages changed. */
	@Test
	public void theWordsDrawnAreReadOnce() {
		Store.prefs(c).edit().putBoolean(Drawn.ON, true).commit();
		Drawn d = new Drawn(c);
		d.refresh(false);
		Object first = ReflectionHelpers.getField(d, "trees");
		d.refresh(false);
		Assert.assertSame(first, ReflectionHelpers.getField(d, "trees"));
		d.refresh(true);
		Assert.assertNotSame(first, ReflectionHelpers.getField(d, "trees"));
	}

	// ----- The pages -----

	private void mine() {
		android.view.inputmethod.InputMethodManager m = (android.view.inputmethod.InputMethodManager) c.getSystemService(
			Context.INPUT_METHOD_SERVICE
		);
		Shadows.shadowOf(m).setEnabledInputMethodInfoList(
			Collections.singletonList(
				new android.view.inputmethod.InputMethodInfo(c.getPackageName(), Clavier.class.getName(), "x", null)
			)
		);
		Settings.Secure.putString(
			c.getContentResolver(),
			Settings.Secure.DEFAULT_INPUT_METHOD,
			c.getPackageName() + "/" + Clavier.class.getName()
		);
	}

	/** How many times a text is in sight. */
	private int times(View w, String text) {
		if (w.getVisibility() != View.VISIBLE) return 0;
		int n = w instanceof TextView && text.contentEquals(((TextView) w).getText()) ? 1 : 0;
		if (w instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) w).getChildCount(); i++) n += times(
			((ViewGroup) w).getChildAt(i),
			text
		);
		return n;
	}

	/** Once the keyboard is chosen, the first page keeps its setup only while words are still to come. */
	@Test
	public void theSetupOnceTheKeyboardIsChosen() throws Exception {
		mine();
		Reglages a = page();
		View all = a.findViewById(android.R.id.content);
		Assert.assertNull(says(all, "Mise en route"));
		int menu = times(all, Shared.FreshWords.SETUP_LAYOUT);
		bare();
		a.show(Reglages.MENU);
		Assert.assertNotNull(says(all, "Mise en route"));
		Assert.assertNotNull(says(all, Shared.FreshWords.SETUP_LANGUAGES));
		Assert.assertEquals("the layout is chosen", menu, times(all, Shared.FreshWords.SETUP_LAYOUT));
	}

	/** Languages that wait for different things have a line each. */
	@Test
	public void aLineForEachReason() throws Exception {
		bare();
		site.say("files", listed("words.fr", "words.en"));
		LanguageFiles.sync(c);
		came();
		Assert.assertEquals(
			"Français : " + Shared.FreshWords.WAITS_UNPUBLISHED + "\nAnglais : " + Shared.FreshWords.WAITS_NEEDS_APP,
			LanguageRows.coming(page())
		);
	}

	/** A search that finds nothing says so, and why while the names are still to come. */
	@Test
	public void aSearchWithoutItsFile() throws Exception {
		for (boolean here : new boolean[] { true, false }) {
			start(1170);
			if (!here) bare();
			Emoji.forget();
			String coming = here ? "" : LanguageFiles.status(c, "emoji-names", FileCatalog.ALL);
			Emojis p = picker();
			named(p, "Rechercher un emoji").performClick();
			settle();
			type("zzzq");
			settle();
			Assert.assertNotNull(
				says(p, here ? "Aucun emoji pour « zzzq »" : Shared.FreshWords.EMOJIS.replace("{status}", coming))
			);
			k.close();
			k.list();
			settle();
			named(fr, "Nom, langue").performClick();
			settle();
			type("zzzq");
			settle();
			coming = here
				? ""
				: "\n" + Shared.FreshWords.LAYOUTS.replace("{status}", LanguageFiles.status(c, "layouts", FileCatalog.ALL));
			Assert.assertNotNull(says(fr, "Aucune disposition ne correspond." + coming));
			k.close();
		}
	}

	/** The names leave the phone once the list was read: the pages stay, and the search finds nothing. */
	@Test
	public void theNamesLeaveAfterTheList() {
		Emoji.forget();
		Assert.assertTrue(Emoji.catalog(c).groups.size() > 5);
		Assert.assertTrue(LanguageFiles.stored(c, "emoji-names", FileCatalog.ALL).delete());
		EmojiUses none = new EmojiUses(c.getSharedPreferences("none", 0));
		Assert.assertTrue(Emoji.searchable(c).find("chat", none).isEmpty());
	}

	/** Emojis in other groups are for another application: this one keeps its own list, without their names. */
	@Test
	public void emojisOfAnotherApplication() throws Exception {
		File names = LanguageFiles.stored(c, "emoji-names", FileCatalog.ALL);
		byte[] own = LanguageFile.part(names, Shared.LanguageFiles.PART_EMOJI_NAMES_NAMES);
		byte[][] parts = new byte[2][];
		parts[Shared.LanguageFiles.PART_EMOJI_NAMES_LIST] = "# 1\n# A\n🐱\tchat\n".getBytes("UTF-8");
		parts[Shared.LanguageFiles.PART_EMOJI_NAMES_NAMES] = own;
		Files.write(names.toPath(), LanguageSite.file(parts));
		Emoji.forget();
		Emoji.Catalog l = Emoji.searchable(c);
		Assert.assertTrue(l.groups.size() > 5);
		Assert.assertTrue(l.find("chat", new EmojiUses(c.getSharedPreferences("none", 0))).isEmpty());
	}

	/** The file of the layouts, damaged on the phone: the list opens with the scores of the application. */
	@Test
	public void theScoresOfADamagedFile() throws Exception {
		Files.write(Packs.others(c).toPath(), new byte[] { 1, 2, 3 });
		ReflectionHelpers.setStaticField(Scores.class, "loaded", null);
		Assert.assertFalse(Float.isNaN(Scores.of(c).value("ergopti", "fr", Scores.TOTAL)));
		Assert.assertTrue(logged("scores"));
	}

	/** A backup whose layout has yet to come is taken: the keys write with it once it is there. */
	@Test
	public void aBackupBeforeTheLayouts() throws Exception {
		Store.prefs(c).edit().putString("layout", "gallium").commit();
		String file = Backup.write(c);
		bare();
		Assert.assertNotNull(Backup.plan(c, file));
	}
}
