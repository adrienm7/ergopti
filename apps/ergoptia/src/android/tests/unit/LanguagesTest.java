package keyboard;

import android.content.*;
import android.net.ConnectivityManager;
import android.view.*;
import android.widget.TextView;
import java.io.*;
import java.nio.file.*;
import java.util.*;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import org.json.*;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.*;

/** The files of the languages: they come by themselves, are renewed by themselves, and nothing waits for them. */
@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
public class LanguagesTest extends Bench {

	private static final String CATALOG = "language-files.txt",
		LOOK = "Vérifier maintenant";
	private static final int DAY = 24 * 60;
	private final Context c = RuntimeEnvironment.getApplication();
	private LanguageSite site;

	@Before
	public void online() throws Exception {
		Web.net = site = new LanguageSite();
		network(ConnectivityManager.TYPE_WIFI);
	}

	@After
	public void putBack() {
		// A test that failed while a file was held back would hold the next one.
		site.go.countDown();
		LanguageFiles.changed = null;
		LanguageFiles.arrived = null;
	}

	/** A phone where nothing came yet, in French and in English unless told otherwise. */
	private void bare() {
		for (File f : LanguageFiles.folder(c).listFiles()) Assert.assertTrue(f.delete());
		c.getSharedPreferences("language-files", 0).edit().clear().commit();
		LanguageFiles.forget();
	}

	private void use(String code, boolean on) {
		Store.prefs(c)
			.edit()
			.putBoolean(Predictor.LANGUAGE + code, on)
			.commit();
	}

	@SuppressWarnings("deprecation")
	private void network(int type) {
		android.net.NetworkInfo.State on = android.net.NetworkInfo.State.CONNECTED;
		phone().setActiveNetworkInfo(
			ShadowNetworkInfo.newInstance(android.net.NetworkInfo.DetailedState.CONNECTED, type, 0, true, on)
		);
	}

	private ShadowConnectivityManager phone() {
		return Shadows.shadowOf((ConnectivityManager) c.getSystemService(Context.CONNECTIVITY_SERVICE));
	}

	private void saver(boolean on) {
		phone().setRestrictBackgroundStatus(
			on
				? ConnectivityManager.RESTRICT_BACKGROUND_STATUS_ENABLED
				: ConnectivityManager.RESTRICT_BACKGROUND_STATUS_DISABLED
		);
	}

	/** A keyboard just drawn, then everything it asked for once it was. */
	private void begun() throws Exception {
		start(1170);
		Store.prefs(k).edit().putBoolean("caps", false).commit();
		later(ASKS_AFTER, TimeUnit.MILLISECONDS);
		ready();
	}

	private static void later(long time, TimeUnit unit) throws Exception {
		ShadowLooper.idleMainLooper(time, unit);
		came();
	}

	/** Time goes on, and the clock of the phone with it. */
	private void days(int days) throws Exception {
		SharedPreferences p = c.getSharedPreferences("language-files", 0);
		SharedPreferences.Editor e = p.edit();
		for (String key : new String[] { "looked", "tried" })
			if (p.contains(key)) e.putLong(key, p.getLong(key, 0) - (long) days * DAY * 60);
		e.commit();
	}

	/** The keyboard leaves the screen, and nobody types for a while. */
	private void rests() throws Exception {
		k.onFinishInputView(true);
		k.shown = false;
		later(1, TimeUnit.MINUTES);
	}

	private Reglages opened() {
		Reglages a = page();
		a.show(Reglages.SUGGESTIONS);
		return a;
	}

	private static View all(Reglages a) {
		return a.findViewById(android.R.id.content);
	}

	private static android.widget.Switch row(Reglages a, String name) {
		return (android.widget.Switch) find(all(a), name);
	}

	private static View find(View v, String name) {
		if (v instanceof android.widget.Switch && name.contentEquals("" + v.getContentDescription())) return v;
		if (v instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) v).getChildCount(); i++) {
			View f = find(((ViewGroup) v).getChildAt(i), name);
			if (f != null) return f;
		}
		return null;
	}

	private String size(String code) throws Exception {
		return String.format(Locale.FRANCE, "%.1f Mo", site.bytes("words", code) / 1000000f);
	}

	/** French with one word more, as the next publication brings it. */
	private String richer(String word) throws Exception {
		byte[][] now = LanguageFile.read(published("fr"));
		String list = new String(now[0], "UTF-8");
		Assert.assertTrue(list.contains(" quadrige ") && !list.contains(word));
		list = list.replace(" quadrige ", " quadrige " + word + " ");
		return site.publish("words", "fr", "2027-02-03", LanguageSite.file(list.getBytes("UTF-8"), now[1], now[2]));
	}

	private List<String> held() {
		List<String> r = new ArrayList<String>(Arrays.asList(LanguageFiles.folder(c).list()));
		Collections.sort(r);
		return r;
	}

	// ----- They come -----

	/** A first start: the keys write at once, everything the languages of the phone need comes, and nothing else. */
	@Test
	public void firstOpening() throws Exception {
		bare();
		RuntimeEnvironment.setQualifiers("+de");
		site.go = new CountDownLatch(1);
		start(1170);
		Store.prefs(k).edit().putBoolean("caps", false).commit();
		Assert.assertTrue("The first drawing waits for nothing", site.asked.isEmpty());
		Assert.assertEquals("natürlcih ", after("natürlcih "));
		site.go.countDown();
		later(ASKS_AFTER, TimeUnit.MILLISECONDS);
		ready();
		Assert.assertEquals("natürlich ", after("natürlcih "));
		List<String> kinds = new ArrayList<String>();
		for (String a : site.asked) kinds.add(a.split("\\.")[0] + "." + a.split("\\.")[1]);
		Assert.assertEquals(
			"[language-files.txt, words.en, words.de, hotstrings.fr, emoji-names.all, layouts.all]",
			kinds.toString()
		);
		// Another start asks for nothing.
		site.asked.clear();
		begun();
		Assert.assertTrue(site.asked.toString(), site.asked.isEmpty());
	}

	/** Choosing a language is enough: its words come, serve, and leave with it. */
	@Test
	public void chosen() throws Exception {
		begun();
		Assert.assertEquals("natürlcih ", after("natürlcih "));
		Assert.assertTrue("Only what is missing comes", site.asked.isEmpty());
		Reglages a = opened();
		row(a, "Allemand").setChecked(true);
		came();
		Assert.assertEquals("[" + site.name("words", "de") + "]", site.asked.toString());
		Assert.assertEquals("", Languages.status(c, "de"));
		shot(all(a), "languages");
		Assert.assertEquals("natürlich ", after("natürlcih "));
		row(a, "Allemand").setChecked(false);
		came();
		Assert.assertNull(Languages.stored(c, "de"));
		Assert.assertEquals("natürlcih ", after("natürlcih "));
	}

	/** The hotstrings of a language come and leave with its families, whether its words are offered or not. */
	@Test
	public void hotstringsComeWithTheirFamilies() throws Exception {
		begun();
		use("fr", false);
		came();
		ready();
		Assert.assertNull(Languages.stored(c, "fr"));
		Assert.assertEquals("bonjour ", after("bjr★"));
		for (String family : Shared.HotstringLanguages.FAMILY) family(family, false);
		came();
		ready();
		Assert.assertNull("no family asks for them", LanguageFiles.stored(c, "hotstrings", "fr"));
		Assert.assertFalse(after("bjr★").contains("bonjour"));
		Assert.assertNotNull(Store.hotstrings(c).match("youtube", " "));
		site.go = new CountDownLatch(1);
		Reglages a = page();
		a.show(Reglages.HOTSTRINGS);
		row(a, "Abréviations françaises avec ★").setChecked(true);
		site.half.await();
		ShadowLooper.idleMainLooper();
		Assert.assertEquals("[" + site.name("hotstrings", "fr") + "]", site.asked.toString());
		a.show(Reglages.HOTSTRINGS);
		Assert.assertNotNull(says(all(a), "bjr★ → bonjour\n21 Ko, 50 %"));
		site.go.countDown();
		came();
		ready();
		Assert.assertEquals("bonjour ", after("bjr★"));
		Assert.assertNotNull(LanguageFiles.stored(c, "hotstrings", "fr"));
		// A file nobody can read leaves the others at work.
		for (byte[] wrong : new byte[][] { { 1, 2, 3 }, LanguageSite.packed("5\nx\ty\tz".getBytes("UTF-8")) }) {
			Files.write(LanguageFiles.stored(c, "hotstrings", "fr").toPath(), wrong);
			Assert.assertNull(Store.hotstrings(c).match("bjr", "★"));
			Assert.assertNotNull(Store.hotstrings(c).match("youtube", " "));
		}
	}

	private void family(String id, boolean on) {
		Store.prefs(c)
			.edit()
			.putBoolean("family_" + id, on)
			.commit();
	}

	/** The rarer layouts and the names of the emojis come too, and what is open then uses them. */
	@Test
	public void layoutsAndEmojiNamesArrive() throws Exception {
		bare();
		Store.choose(c, "gallium");
		site.go = new CountDownLatch(1);
		start(1170);
		ShadowLooper.idleMainLooper(ASKS_AFTER, TimeUnit.MILLISECONDS);
		Layout ours = Packs.layout(c, Shared.Defaults.LAYOUT);
		Assert.assertArrayEquals(ours.rows.get("KeyQ"), ((Layout) f(k, "layout")).rows.get("KeyQ"));
		Emoji.forget();
		Emoji.Catalog before = Emoji.searchable(c);
		EmojiUses none = new EmojiUses(c.getSharedPreferences("none", 0));
		Assert.assertTrue(before.groups.size() > 5);
		Assert.assertTrue("no name yet", before.find("coeur", none).isEmpty());
		site.go.countDown();
		came();
		Assert.assertEquals("gallium", ((Layout) f(k, "layout")).id);
		Assert.assertArrayEquals(Packs.layout(c, "gallium").rows.get("KeyQ"), ((Layout) f(k, "layout")).rows.get("KeyQ"));
		Assert.assertFalse(Emoji.searchable(c).find("coeur", none).isEmpty());
		Assert.assertTrue(Scores.of(c) != null && Store.items(c).size() > 800);
	}

	/** What comes while the keyboard is hidden is there when it shows again. */
	@Test
	public void layoutsArriveWhileTheKeyboardIsHidden() throws Exception {
		bare();
		Store.choose(c, "gallium");
		site.go = new CountDownLatch(1);
		start(1170);
		ShadowLooper.idleMainLooper(ASKS_AFTER, TimeUnit.MILLISECONDS);
		k.onFinishInputView(false);
		k.shown = false;
		site.go.countDown();
		came();
		k.shown = true;
		k.onStartInputView(k.i, false);
		Assert.assertArrayEquals(Packs.layout(c, "gallium").rows.get("KeyQ"), ((Layout) f(k, "layout")).rows.get("KeyQ"));
	}

	/** What is still to come is said where one would look for it. */
	@Test
	public void whatIsMissingIsSaid() throws Exception {
		bare();
		site.refusal = new java.net.UnknownHostException("github.com");
		LanguageFiles.sync(c);
		came();
		String none = "Pas de réseau : les mots arriveront dès qu’il y en aura. Les touches écrivent déjà.";
		Assert.assertEquals(none, LanguageFiles.status(c, "layouts", "all"));
		Reglages a = page();
		Assert.assertNotNull(says(all(a), "Français, Anglais : " + none));
		Assert.assertNotNull(says(all(a), "Langues que j’écris"));
		shot(all(a), "first-start");
		a.show(Reglages.LAYOUTS);
		Assert.assertNotNull(says(all(a), "Les autres dispositions arrivent. " + none));
		a.show(Reglages.MENU);
		site.refusal = null;
		LanguageFiles.sync(c);
		came();
		Assert.assertNull("the open page follows", says(all(a), "Français, Anglais : " + none));
		a.show(Reglages.LAYOUTS);
		Assert.assertNull(says(all(a), "Les autres dispositions arrivent. " + none));
	}

	/** How far a file is shows under its name, two updates at once are one, and one not wanted any more leaves. */
	@Test
	public void progress() throws Exception {
		site.go = new CountDownLatch(1);
		Reglages a = opened();
		row(a, "Allemand").setChecked(true);
		LanguageFiles.sync(c);
		LanguageFiles.look(c);
		site.half.await();
		ShadowLooper.idleMainLooper();
		Assert.assertNotNull(says(all(a), size("de") + ", 50 %"));
		a.show(Reglages.SUGGESTIONS);
		Assert.assertNotNull(says(all(a), size("de") + ", 50 %"));
		Assert.assertNotNull(says(all(a), "Vérification…"));
		row(a, "Allemand").setChecked(false);
		site.go.countDown();
		came();
		Assert.assertEquals("asked once", 1, site.times("words.de"));
		Assert.assertNull(Languages.stored(c, "de"));
		Assert.assertEquals("", Languages.status(c, "de"));
	}

	/** Each failure keeps nothing, says why in one line, and is tried again by itself. */
	@Test
	public void failures() throws Exception {
		String blocked = "Ce réseau bloque le téléchargement : nouvel essai bientôt",
			none = "Pas de réseau : les mots arriveront dès qu’il y en aura. Les touches écrivent déjà.";
		Object[][] all = {
			{ new java.net.UnknownHostException("github.com"), none },
			{ new Web.Refused(407), blocked },
			{ new javax.net.ssl.SSLHandshakeException("unknown issuer"), blocked },
			{ new Web.Refused(404), "Pas encore publié : nouvel essai plus tard" },
		};
		start(1170);
		later(ASKS_AFTER, TimeUnit.MILLISECONDS);
		Reglages a = opened();
		site.refusal = (IOException) all[0][0];
		row(a, "Allemand").setChecked(true);
		came();
		for (Object[] g : all) {
			site.refusal = (IOException) g[0];
			later(30, TimeUnit.MINUTES);
			Assert.assertNotNull((String) g[1], says(all(a), (String) g[1]));
			Assert.assertNull(Languages.stored(c, "de"));
		}
		site.refusal = null;
		String name = site.name("words", "de");
		byte[] good = site.files.get(name),
			altered = good.clone();
		altered[good.length / 2]++;
		for (byte[] bad : new byte[][] {
			altered,
			Arrays.copyOf(good, good.length / 2),
			Arrays.copyOf(good, good.length + 1),
		}) {
			site.files.put(name, bad);
			later(30, TimeUnit.MINUTES);
			Assert.assertNotNull(says(all(a), "Fichier reçu abîmé : nouvel essai bientôt"));
			Assert.assertNull(Languages.stored(c, "de"));
		}
		site.files.put(name, good);
		// The network that comes back does not wait for the next try.
		for (ConnectivityManager.NetworkCallback n : phone().getNetworkCallbacks()) n.onAvailable(null);
		ShadowLooper.idleMainLooper();
		came();
		Assert.assertNotNull(Languages.stored(c, "de"));
		Assert.assertEquals("", Languages.status(c, "de"));
	}

	/** One file that never comes holds back none of the others. */
	@Test
	public void theOthersComeAllTheSame() throws Exception {
		bare();
		site.refusal = new Web.Refused(500);
		site.refused = "words.fr";
		LanguageFiles.sync(c);
		came();
		Assert.assertNull(Languages.stored(c, "fr"));
		Assert.assertNotNull(Languages.stored(c, "en"));
		Assert.assertNotNull(Packs.others(c));
		Assert.assertEquals(1, site.times("words.fr"));
		Assert.assertEquals("Ce réseau bloque le téléchargement : nouvel essai bientôt", Languages.status(c, "fr"));
	}

	/** Android spares the network paid by the megabyte when the user asked for it: only the button passes. */
	@Test
	public void dataSaver() throws Exception {
		network(ConnectivityManager.TYPE_MOBILE);
		saver(true);
		Reglages a = opened();
		row(a, "Allemand").setChecked(true);
		came();
		Assert.assertTrue(site.asked.isEmpty());
		Assert.assertNotNull(says(all(a), size("de") + " : attend le Wi-Fi, car l’économiseur de données est activé"));
		says(all(a), LOOK).performClick();
		came();
		Assert.assertEquals("asked by hand", 1, site.times("words.de"));
		row(a, "Allemand").setChecked(false);
		came();
		saver(false);
		row(a, "Allemand").setChecked(true);
		came();
		Assert.assertEquals("Without the saver, a phone plan is good enough", 2, site.times("words.de"));
		bare();
		saver(true);
		LanguageFiles.sync(c);
		came();
		Assert.assertEquals(
			"Attend le Wi-Fi, car l’économiseur de données est activé",
			LanguageFiles.status(c, "layouts", "all")
		);
	}

	/** The network is only watched once the keyboard is drawn: a start has nothing else to wait for. */
	@Test
	public void theFirstDrawingComesBeforeTheNetwork() throws Exception {
		start(1170);
		Assert.assertEquals(0, phone().getNetworkCallbacks().size());
		ShadowLooper.idleMainLooper(ASKS_AFTER, TimeUnit.MILLISECONDS);
		Assert.assertEquals("languages and emojis", 2, phone().getNetworkCallbacks().size());
	}

	/** What waits for the network never holds a page: opened again, the settings watch nothing more. */
	@Test
	public void thePagesShareWhatWatchesTheNetwork() throws Exception {
		for (int i = 0; i < 3; i++) {
			page();
			ShadowLooper.idleMainLooper(ASKS_AFTER, TimeUnit.MILLISECONDS);
			// The files of the languages are watched from the keyboard alone.
			Assert.assertEquals("emojis", 1, phone().getNetworkCallbacks().size());
		}
	}

	/** A phone without place says so, keeps nothing, and the file comes once there is some. */
	@Test
	public void full() throws Exception {
		File taken = new File(LanguageFiles.folder(c), "coming.part/taken");
		Assert.assertTrue(taken.mkdirs());
		Reglages a = opened();
		row(a, "Allemand").setChecked(true);
		came();
		Assert.assertNotNull(says(all(a), "Plus de place sur le téléphone : nouvel essai bientôt"));
		Assert.assertNull(Languages.stored(c, "de"));
		Assert.assertTrue(taken.delete());
		taken.getParentFile().delete();
		later(1, TimeUnit.MINUTES);
		Assert.assertNotNull(Languages.stored(c, "de"));
	}

	// ----- They are renewed -----

	/** About once a week, once nobody types: the newer words take the place of the others, and what was learned stays. */
	@Test
	public void newerWordsComeByThemselves() throws Exception {
		begun();
		Learned mine = k.learned();
		mine.add("zorblax", 9);
		mine.save();
		written();
		String before = Store.text(Learned.file(c)),
			newer = richer("quadrigelle");
		File old = Languages.stored(c, "fr");
		rests();
		Assert.assertTrue("not a week yet", site.asked.isEmpty());
		k.shown = true;
		k.onStartInputView(k.i, false);
		days(8);
		// Typed again before the minute is over: nothing goes.
		k.onFinishInputView(false);
		later(30, TimeUnit.SECONDS);
		k.onStartInputView(k.i, false);
		later(5, TimeUnit.MINUTES);
		Assert.assertTrue("never while typing", site.asked.isEmpty());
		rests();
		Assert.assertEquals("[" + CATALOG + ", " + newer + "]", site.asked.toString());
		Assert.assertFalse(old.exists());
		Assert.assertEquals(newer, Languages.stored(c, "fr").getName());
		Assert.assertEquals("Mots du 3 février 2027", LanguageFiles.dated(c));
		k.shown = true;
		ready();
		Assert.assertTrue(((Predictor) f(k, "words")).knows("quadrigelle"));
		Assert.assertEquals("what was learned is never touched", before, Store.text(Learned.file(c)));
		rests();
		Assert.assertEquals("again in a week", 2, site.asked.size());
	}

	/** What comes in the place of words that serve is only read once the keyboard has left. */
	@Test
	public void whatIsNewWaitsForTheKeyboardToLeave() throws Exception {
		begun();
		richer("quadrigelle");
		LanguageFiles.look(c);
		came();
		Predictor p = (Predictor) f(k, "words");
		Assert.assertFalse("the keys are on the screen", p.knows("quadrigelle"));
		Assert.assertTrue(p.knows("bonjour"));
		rests();
		ready();
		Assert.assertTrue(((Predictor) f(k, "words")).knows("quadrigelle"));
	}

	/** On a paid network the look goes, for it weighs nothing, and the newer files wait for a free one. */
	@Test
	public void newerWordsWaitForAFreeNetwork() throws Exception {
		begun();
		String newer = richer("quadrigelle");
		days(8);
		network(ConnectivityManager.TYPE_MOBILE);
		rests();
		Assert.assertEquals("[" + CATALOG + "]", site.asked.toString());
		Assert.assertEquals("Des mots plus récents attendent le Wi-Fi", LanguageFiles.looked(c));
		network(ConnectivityManager.TYPE_WIFI);
		k.onStartInputView(k.i, false);
		rests();
		Assert.assertEquals("[" + CATALOG + ", " + newer + "]", site.asked.toString());
	}

	/** The switch stops the look, not the first words; the button still looks. */
	@Test
	public void switchedOff() throws Exception {
		Store.prefs(c).edit().putBoolean(LanguageFiles.AUTOMATIC, false).commit();
		begun();
		days(100);
		rests();
		Assert.assertTrue(site.asked.isEmpty());
		use("de", true);
		came();
		Assert.assertEquals("[" + site.name("words", "de") + "]", site.asked.toString());
		Reglages a = opened();
		says(all(a), LOOK).performClick();
		came();
		Assert.assertEquals(1, site.times(CATALOG));
		Assert.assertTrue(LanguageFiles.looked(c), LanguageFiles.looked(c).startsWith("À jour, vérifié le "));
		shot(all(a), "fresh-words");
	}

	/** A catalog nobody signed, an older one and one of a format to come change nothing, and are asked again later. */
	@Test
	public void aCatalogThatIsNotTheNext() throws Exception {
		begun();
		List<String> before = held();
		site.number(3);
		LanguageFiles.look(c);
		came();
		Assert.assertEquals("[" + CATALOG + "]", site.asked.toString());
		byte[] third = site.signed;
		site.number(2);
		LanguageFiles.look(c);
		came();
		Assert.assertArrayEquals(
			"an older one",
			third,
			Files.readAllBytes(new File(LanguageFiles.folder(c), CATALOG).toPath())
		);
		site.number(4);
		site.say("format", 2);
		LanguageFiles.look(c);
		came();
		Assert.assertEquals("Demande une version plus récente de l’application", LanguageFiles.looked(c));
		site.signed = "<html>Connexion au portail</html>".getBytes("UTF-8");
		LanguageFiles.look(c);
		came();
		Assert.assertEquals("Ce réseau bloque le téléchargement : nouvel essai bientôt", LanguageFiles.looked(c));
		Assert.assertArrayEquals(third, Files.readAllBytes(new File(LanguageFiles.folder(c), CATALOG).toPath()));
		Assert.assertEquals(before, held());
		Assert.assertEquals("", Languages.status(c, "fr"));
		Assert.assertEquals("bonjour ", after("bonjuor "));
	}

	/**
	 * A stable application over a prerelease, or the reverse: the list of the other is signed for it alone, so it is
	 * forgotten whatever its number. The words serve meanwhile, and only what differs comes.
	 */
	@Test
	public void anotherChannel() throws Exception {
		begun();
		List<String> before = held();
		String header = site.header;
		site.header = header + "/v2.0.0-dev.99";
		site.number(99);
		Files.write(new File(LanguageFiles.folder(c), CATALOG).toPath(), site.signed);
		site.header = header;
		site.number(1);
		LanguageFiles.forget();
		site.go = new CountDownLatch(1);
		start(1170);
		ready();
		Assert.assertEquals("the words serve before anything is asked", "bonjour ", after("bonjuor "));
		site.go.countDown();
		site.asked.clear();
		begun();
		Assert.assertEquals("[" + CATALOG + "]", site.asked.toString());
		Assert.assertEquals(before, held());
		Assert.assertArrayEquals(
			"the list of this application, though its number is lower",
			site.signed,
			Files.readAllBytes(new File(LanguageFiles.folder(c), CATALOG).toPath())
		);
		String newer = richer("quadrigelle");
		LanguageFiles.look(c);
		came();
		Assert.assertEquals("and its next one is taken", newer, Languages.stored(c, "fr").getName());
	}

	/** A newer file that comes damaged leaves the older one at work. */
	@Test
	public void theOlderWordsServeMeanwhile() throws Exception {
		begun();
		String newer = richer("quadrigelle"),
			old = Languages.stored(c, "fr").getName();
		byte[] good = site.files.get(newer);
		site.files.put(newer, Arrays.copyOf(good, good.length - 1));
		LanguageFiles.look(c);
		came();
		Assert.assertEquals(old, Languages.stored(c, "fr").getName());
		Assert.assertEquals("Fichier reçu abîmé : nouvel essai bientôt", LanguageFiles.looked(c));
		Assert.assertEquals("bonjour ", after("bonjuor "));
	}

	/** The time of the last look, nothing before the first one. */
	@Test
	public void theDayOfTheLook() {
		bare();
		Assert.assertEquals("Pas encore vérifié", LanguageFiles.looked(c));
		Assert.assertEquals("", LanguageFiles.dated(c));
	}

	// ----- What a complete application carries -----

	/** The files of this build, as an application that carries them. */
	private void carried(final String... kinds) {
		LanguageFiles.inside = new LanguageFiles.Inside() {
			public String[] names() {
				List<String> r = new ArrayList<String>();
				for (String name : site.files.keySet())
					for (String kind : kinds) if (name.startsWith(kind)) r.add(name.replace(".gz", ".packed"));
				return r.toArray(new String[0]);
			}

			public InputStream open(String name) throws IOException {
				return new ByteArrayInputStream(name.equals(CATALOG) ? site.signed : inside.get(name));
			}
		};
		inside.clear();
		inside.putAll(site.files);
		LanguageFiles.forget();
	}

	private final Map<String, byte[]> inside = new HashMap<String, byte[]>();

	private void offline() {
		phone().setActiveNetworkInfo(null);
		site.refusal = new java.net.UnknownHostException("github.com");
	}

	/** A complete application has every word at its first start, without a network, and only those of the languages chosen. */
	@Test
	public void carriedFilesNeedNoNetwork() throws Exception {
		bare();
		carried("");
		offline();
		begun();
		Assert.assertTrue(site.asked.toString(), site.asked.isEmpty());
		Assert.assertEquals("bonjour ", after("bonjuor "));
		Assert.assertNotNull(Languages.stored(c, "en"));
		Assert.assertNull("only what is chosen", Languages.stored(c, "de"));
		Assert.assertTrue(Store.items(c).size() > 800);
		use("de", true);
		came();
		Assert.assertNotNull(Languages.stored(c, "de"));
		Assert.assertEquals("", Languages.status(c, "de"));
		Assert.assertTrue(site.asked.isEmpty());
	}

	/** An application made for some languages says of the others that it has none, and asks nobody for them. */
	@Test
	public void aLanguageItDoesNotCarry() throws Exception {
		bare();
		carried(CATALOG, "words.fr", "hotstrings.fr", "emoji-names", "layouts");
		begun();
		Assert.assertNotNull(Languages.stored(c, "fr"));
		Assert.assertEquals("Cette version de l’application n’a pas ces mots", Languages.status(c, "en"));
		later(1, TimeUnit.HOURS);
		Assert.assertTrue(site.asked.toString(), site.asked.isEmpty());
	}

	/** Whatever happens to it, a complete application asks the network for nothing, and its pages offer no such thing. */
	@Test
	public void neverOnTheInternet() throws Exception {
		bare();
		carried("");
		begun();
		String before = Languages.stored(c, "fr").getName();
		richer("quadrigelle");
		network(ConnectivityManager.TYPE_WIFI);
		days(400);
		rests();
		later(1, TimeUnit.HOURS);
		LanguageFiles.look(c);
		came();
		use("de", true);
		came();
		Assert.assertTrue(site.asked.toString(), site.asked.isEmpty());
		Assert.assertEquals(before, Languages.stored(c, "fr").getName());
		Assert.assertNotNull(Languages.stored(c, "de"));
		Assert.assertTrue(phone().getNetworkCallbacks().isEmpty());
		Reglages a = opened();
		Assert.assertNull(row(a, "Mettre à jour les mots automatiquement"));
		Assert.assertNull(says(all(a), LOOK));
		LanguageFiles.inside = null;
		LanguageFiles.forget();
		a = opened();
		Assert.assertNotNull(row(a, "Mettre à jour les mots automatiquement"));
		Assert.assertNotNull(says(all(a), LOOK));
	}

	/** The settings and their page of privacy say what each application asks the Internet for, and no more. */
	@Test
	public void whatEachSaysOfTheInternet() throws Exception {
		bare();
		begun();
		for (boolean complete : new boolean[] { false, true }) {
			if (complete) carried("");
			for (boolean gifs : new boolean[] { false, true }) {
				Store.prefs(c).edit().putBoolean(Web.ON, gifs).commit();
				String said = complete
					? gifs
						? "Internet : GIF"
						: "Internet : jamais utilisé"
					: gifs
						? "Internet : mots des langues choisies et GIF"
						: "Internet : mots des langues choisies";
				Assert.assertTrue(said, texts(page()).contains(said + "\n"));
			}
			Intent i = new Intent().putExtra(Reglages.PAGE, Reglages.PRIVACY);
			String privacy = texts(org.robolectric.Robolectric.buildActivity(Reglages.class, i).setup().get());
			Assert.assertEquals(complete, privacy.contains(Shared.FreshWords.ANDROID_COMPLETE));
			Assert.assertEquals(!complete, privacy.contains(Shared.FreshWords.PRIVACY));
		}
	}

	private static String texts(Reglages a) {
		StringBuilder b = new StringBuilder();
		written(a.getWindow().getDecorView(), b);
		return b.toString();
	}

	private static void written(View w, StringBuilder b) {
		if (w instanceof TextView) b.append(((TextView) w).getText()).append('\n');
		if (w instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) w).getChildCount(); i++) written(
			((ViewGroup) w).getChildAt(i),
			b
		);
	}

	/** A complete application whose list names files it lacks, or that nobody can read, still asks nobody. */
	@Test
	public void aCompleteApplicationThatLacksSomething() throws Exception {
		bare();
		begun();
		String before = Languages.stored(c, "fr").getName();
		// Its list has newer words than the phone, and it carries none.
		richer("quadrigelle");
		site.asked.clear();
		carried(CATALOG);
		begun();
		Assert.assertEquals(before, Languages.stored(c, "fr").getName());
		Assert.assertEquals("", Languages.status(c, "fr"));
		// Its list does not even name the words of a language.
		JSONObject list = new JSONObject(new String(site.signed, "UTF-8").split("\n", 2)[1]);
		JSONArray named = new JSONArray(),
			all = list.getJSONArray("files");
		for (int i = 0; i < all.length(); i++) if (!all.getJSONObject(i).getString("language").equals("de")) named.put(
			all.get(i)
		);
		site.say("files", named);
		site.number(list.getInt("sequence") + 1);
		carried(CATALOG);
		use("de", true);
		begun();
		Assert.assertEquals("Cette version de l’application n’a pas ces mots", Languages.status(c, "de"));
		// Nobody can read its list.
		bare();
		site.signed = new byte[] { 1 };
		carried(CATALOG);
		begun();
		later(1, TimeUnit.HOURS);
		Assert.assertNull(Languages.stored(c, "fr"));
		Assert.assertTrue(site.asked.toString(), site.asked.isEmpty());
	}

	/** An application whose own files cannot be listed stops at once. */
	@Test
	public void filesThatCannotBeListed() {
		LanguageFiles.inside = new LanguageFiles.Inside() {
			public String[] names() throws IOException {
				throw new IOException("closed");
			}

			public InputStream open(String name) {
				throw new AssertionError(name);
			}
		};
		LanguageFiles.forget();
		Exception e = Assert.assertThrows(IllegalStateException.class, () -> LanguageFiles.complete(c));
		Assert.assertEquals("files of the application", e.getMessage());
	}

	/** One over the other, the newest words stay: the light one brought them, the complete one never puts older ones back. */
	@Test
	public void newerThanWhatItCarries() throws Exception {
		bare();
		byte[] own = site.signed;
		begun();
		String newer = richer("quadrigelle");
		days(8);
		rests();
		Assert.assertEquals(newer, Languages.stored(c, "fr").getName());
		// The complete one, with the words of an earlier day.
		byte[] later = site.signed;
		site.signed = own;
		carried("");
		LanguageFiles.sync(c);
		came();
		Assert.assertEquals(newer, Languages.stored(c, "fr").getName());
		Assert.assertArrayEquals(later, Files.readAllBytes(new File(LanguageFiles.folder(c), CATALOG).toPath()));
		// The light one over it: everything stays.
		List<String> before = held();
		LanguageFiles.inside = null;
		LanguageFiles.forget();
		site.asked.clear();
		LanguageFiles.sync(c);
		came();
		Assert.assertEquals(before, held());
		Assert.assertTrue(site.asked.isEmpty());
	}

	/** The complete application over a light one that never had a network brings what is missing. */
	@Test
	public void completeOverALightOne() throws Exception {
		bare();
		offline();
		begun();
		Assert.assertEquals("bonjuor ", after("bonjuor "));
		carried("");
		begun();
		Assert.assertEquals("bonjour ", after("bonjuor "));
	}

	/** A carried file is checked like one that came from the network. */
	@Test
	public void aDamagedCarriedFileIsNotKept() throws Exception {
		bare();
		carried("");
		offline();
		inside.put(site.name("words", "fr"), new byte[] { 1, 2, 3 });
		LanguageFiles.sync(c);
		came();
		Assert.assertNull(Languages.stored(c, "fr"));
		Assert.assertNotNull(Languages.stored(c, "en"));
		Assert.assertFalse(Languages.status(c, "fr").isEmpty());
	}

	// ----- What was there before -----

	/** The words of an application before the signed list: they serve until the new ones are there, then leave. */
	private void former(String context) throws Exception {
		bare();
		byte[][] now = LanguageFile.read(published("fr"));
		byte[] pairs = context == null ? now[1] : context.getBytes("UTF-8");
		Files.write(
			new File(c.getFilesDir(), "words-fr-0123456789abcdef.gz").toPath(),
			LanguageSite.packed((now[0].length + "\n").getBytes("UTF-8"), now[0], pairs)
		);
		use("en", false);
		site.refusal = new java.net.UnknownHostException("github.com");
		begun();
		Assert.assertEquals("words-fr-0123456789abcdef.gz", Languages.stored(c, "fr").getName());
		Assert.assertEquals(context == null ? "bonjour " : "bonjuor ", after("bonjuor "));
		k.drew(new float[] { 1, 2 }, new float[] { 1, 1 }, 2, letter -> new float[] { 1, 1 });
		site.refusal = null;
		LanguageFiles.sync(c);
		came();
		rests();
		Assert.assertEquals(site.name("words", "fr"), Languages.stored(c, "fr").getName());
		Assert.assertEquals(0, c.getFilesDir().listFiles((d, n) -> n.startsWith("words-")).length);
		ready();
		Assert.assertEquals("bonjour ", after("bonjuor "));
	}

	@Test
	public void wordsOfAnEarlierVersionServeMeanwhile() throws Exception {
		former(null);
	}

	/** Those in a format this version does not read are replaced as well. */
	@Test
	public void wordsOfAFormerFormatAreReplaced() throws Exception {
		former("@format 1\n@words\nx:un\n");
	}

	@Test
	public void wordsWithoutAFormatAreReplaced() throws Exception {
		former("@words\nx:un\n");
	}

	/** An earlier version kept a language that is no longer chosen: its words leave. */
	@Test
	public void formerWordsOfNoLanguageLeave() throws Exception {
		File old = new File(c.getFilesDir(), "words-de-0123456789abcdef.gz");
		Files.write(old.toPath(), new byte[] { 1 });
		LanguageFiles.sync(c);
		came();
		Assert.assertFalse(old.exists());
	}

	// ----- The files -----

	private static String refused(byte[] file) throws IOException {
		File f = File.createTempFile("words", ".gz");
		try {
			Files.write(f.toPath(), file);
			return Assert.assertThrows(IOException.class, () -> LanguageFile.read(f)).getMessage();
		} finally {
			Assert.assertTrue(f.delete());
		}
	}

	private static byte[] packed(String text) throws IOException {
		return LanguageSite.packed(text.getBytes("UTF-8"));
	}

	/** A file gives its parts as they were written, one by one or together, and one that is damaged anywhere gives none. */
	@Test
	public void unpacked() throws Exception {
		File f = new File(c.getFilesDir(), "whole.gz");
		Files.write(f.toPath(), packed("3 4 0\nabcdefg"));
		StringBuilder said = new StringBuilder();
		for (byte[] part : LanguageFile.read(f)) said.append(new String(part, "UTF-8")).append('|');
		Assert.assertEquals("abc|defg||", said.toString());
		Assert.assertEquals("abc", new String(LanguageFile.part(f, 0), "UTF-8"));
		Assert.assertEquals("defg", new String(LanguageFile.part(f, 1), "UTF-8"));
		Assert.assertEquals(0, LanguageFile.part(f, 2).length);
		InputStream in = LanguageFile.from(f, 1);
		Assert.assertEquals("d", String.valueOf((char) in.read()));
		byte[] rest = new byte[9];
		Assert.assertEquals(3, in.read(rest, 0, 9));
		Assert.assertEquals("nothing of the next part", -1, in.read());
		Assert.assertEquals(-1, in.read(rest, 0, 9));
		in.close();
		Assert.assertThrows(IOException.class, () -> LanguageFile.part(f, 3));
		// Only the length of the first part was said before the signed list.
		Files.write(f.toPath(), packed("3\nabcdefg"));
		Assert.assertEquals("defg", new String(LanguageFile.read(f)[1], "UTF-8"));
		Assert.assertEquals("cut short", refused(packed("30\nabc")));
		Assert.assertEquals("cut short", refused(packed("2 9\nabc")));
		Assert.assertEquals("cut short", refused(packed("-3\nabc")));
		Assert.assertEquals("longer than it says", refused(packed("1 1\nabc")));
		Assert.assertEquals("no length", refused(packed("x\nabc")));
		Assert.assertEquals("no length", refused(packed("3 \nabc")));
		Assert.assertEquals("too large", refused(LanguageSite.packed(new byte[(16 << 20) + 1])));
		byte[] good = packed("3\nabcdefg"),
			shorter = good.clone(),
			other = good.clone();
		shorter[good.length - Integer.BYTES]--;
		other[good.length - 2 * Integer.BYTES]++;
		Assert.assertEquals("longer than it says", refused(shorter));
		Assert.assertNotNull("another sum", refused(other));
	}

	/** Words another engine wrote, or cut short, leave the other languages at work. */
	@Test
	public void unreadable() throws Exception {
		begun();
		int day = 1;
		for (String w : new String[] { "", "x\n", "3\nab", "-4\nabc", "3\nabcdef", "1 1 1\nabc" }) {
			site.publish("words", "de", "2027-01-0" + day++, packed(w));
			use("de", true);
			LanguageFiles.look(c);
			came();
			Assert.assertNotNull(w, Languages.stored(c, "de"));
			rests();
			k.shown = true;
			ready();
			Assert.assertEquals(w, "see you tomorrow ", after("see you tomorow "));
		}
	}

	/** The names of the emojis that nobody can read, or made for other tabs, leave the list of the application. */
	@Test
	public void emojiNamesNobodyCanRead() throws Exception {
		EmojiUses none = new EmojiUses(c.getSharedPreferences("none", 0));
		String list = Store.asset(c, "emoji-list.txt");
		byte[] names = LanguageFile.part(LanguageSite.made("emoji-names", "all"), 1);
		for (byte[] wrong : new byte[][] {
			{ 1, 2 },
			LanguageSite.file(list.getBytes("UTF-8"), new byte[] { 1, 2, 3 }),
			LanguageSite.file(list.replace("# Smileys & Emotion", "# Autre").getBytes("UTF-8"), names),
		}) {
			Files.write(LanguageFiles.stored(c, "emoji-names", "all").toPath(), wrong);
			Emoji.forget();
			Assert.assertTrue(Emoji.catalog(c).groups.size() > 5);
			Emoji.searchable(c).find("coeur", none);
		}
		Emoji.forget();
	}

	/** The coarse words are read once, then kept apart from the megabytes before them. */
	@Test
	public void coarseWordsAreKeptApart() throws Exception {
		File words = Languages.stored(c, "fr");
		String all = Languages.refused(c, words);
		Assert.assertTrue(all.split("\n").length > 5);
		File apart = new File(c.getCodeCacheDir(), words.getName().replace(".gz", ".refused"));
		Assert.assertEquals(all, Store.text(apart));
		Store.write(apart, "kept");
		Assert.assertEquals("kept", Languages.refused(c, words));
		use("fr", false);
		LanguageFiles.sync(c);
		came();
		Assert.assertFalse(apart.exists());
	}

	/** A phone without room keeps nothing apart, and hides them all the same. */
	@Test
	public void aFullPhoneReadsTheCoarseWordsAgain() throws Exception {
		File words = Languages.stored(c, "fr");
		String apart = words.getName().replace(".gz", ".refused");
		File taken = new File(c.getCodeCacheDir(), apart + "/taken");
		new File(c.getCodeCacheDir(), apart).delete();
		Assert.assertTrue(taken.mkdirs());
		String coarse = Languages.refused(c, words);
		Assert.assertTrue(coarse.contains("putain"));
		Assert.assertEquals(coarse, Languages.refused(c, words));
		for (File f : c.getCodeCacheDir().listFiles()) Assert.assertFalse(f.getName(), f.getName().endsWith(".part"));
		// What cannot be deleted is tried again the next time.
		Assert.assertTrue(words.delete());
		Languages.clean(c);
		Assert.assertTrue(taken.isDirectory());
		Assert.assertTrue(taken.delete());
		Languages.clean(c);
		Assert.assertFalse(taken.getParentFile().exists());
	}

	/** Asked before any word is read, the predictions answer nothing and stop nothing. */
	@Test
	public void beforeTheWords() {
		Assert.assertThrows(IllegalArgumentException.class, () -> Languages.named("tlh"));
		Predictor p = new Predictor(c);
		Assert.assertFalse(p.ready() || p.knows("bonjour") || p.lists("bonjour"));
		Assert.assertNull(p.joined("bon jour", "bon", Predictor.OPEN));
		Assert.assertNull(p.unbroken("un ", "par", new float[2], "ing", Predictor.OPEN));
		Assert.assertNull(p.correct("bonjuor", Predictor.END));
		Assert.assertTrue(p.suggest("bonj").isEmpty() && p.alternatives("bonj", 2).isEmpty() && p.next("bonj").isEmpty());
		p.keep("zorblax");
		p.forget("zorblax");
		Assert.assertFalse(p.ready());
	}

	/** Without any words nor network, typing goes on. */
	@Test
	public void none() throws Exception {
		bare();
		offline();
		begun();
		Assert.assertEquals("bonjuor ", after("bonjuor "));
		Assert.assertEquals("bonjour ", after("bonjour "));
	}
}
