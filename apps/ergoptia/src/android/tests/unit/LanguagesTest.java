package keyboard;

import android.content.*;
import android.net.ConnectivityManager;
import android.view.*;
import java.io.*;
import java.nio.file.*;
import java.security.MessageDigest;
import java.util.*;
import java.util.zip.GZIPOutputStream;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.*;

/** The words of the chosen languages, which come by themselves. */
@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
public class LanguagesTest extends Bench {

	private static final String PLACE = "https://example.org/v1/";
	private final Context c = RuntimeEnvironment.getApplication();
	private final List<String> asked = Collections.synchronizedList(new ArrayList<String>());
	private byte[] file;
	/** What the site does instead of answering. */
	private IOException refusal;

	@After
	public void putBack() {
		Languages.changed = Languages.arrived = null;
		Languages.carried = null;
	}

	/** German as a release publishes it, from the words of the dictionary module. */
	private void published() throws Exception {
		Path german = Paths.get(System.getProperty("ergopti.dictionary"), "catalog", "languages", "german");
		byte[] words = Files.readAllBytes(german.resolve("words.txt"));
		offer(packed((words.length + "\n").getBytes("UTF-8"), words, Files.readAllBytes(german.resolve("context.txt"))));
	}

	private static byte[] packed(byte[]... parts) throws IOException {
		ByteArrayOutputStream out = new ByteArrayOutputStream();
		OutputStream zip = new GZIPOutputStream(out);
		for (byte[] part : parts) zip.write(part);
		zip.close();
		return out.toByteArray();
	}

	/** Holds back what the site answers until it is let go. */
	private static java.util.concurrent.CountDownLatch held() {
		final java.util.concurrent.CountDownLatch go = new java.util.concurrent.CountDownLatch(1);
		final Web.Net quick = Web.net;
		Web.net = new Web.Net() {
			public byte[] read(String address, int most) throws IOException {
				return read(address, most, null);
			}

			public byte[] read(String address, int most, Web.Progress told) throws IOException {
				try {
					go.await();
				} catch (InterruptedException e) {
					throw new IOException(e);
				}
				return quick.read(address, most, told);
			}
		};
		return go;
	}

	private void offer(byte[] f) throws Exception {
		file = f;
		StringBuilder hex = new StringBuilder();
		for (byte b : MessageDigest.getInstance("SHA-256").digest(f)) hex.append(String.format("%02x", b));
		Languages.list = PLACE + "\nde\tgerman.gz\t" + f.length + "\t" + hex + "\n";
		Web.net = new Web.Net() {
			public byte[] read(String address, int most) throws IOException {
				return read(address, most, null);
			}

			public byte[] read(String address, int most, Web.Progress told) throws IOException {
				asked.add(address);
				if (refusal != null) throw refusal;
				told.read(file.length / 2);
				told.read(file.length);
				return file;
			}
		};
		network(ConnectivityManager.TYPE_WIFI);
	}

	@SuppressWarnings("deprecation")
	private void network(int type) {
		android.net.NetworkInfo.State on = android.net.NetworkInfo.State.CONNECTED;
		Shadows.shadowOf((ConnectivityManager) c.getSystemService(Context.CONNECTIVITY_SERVICE)).setActiveNetworkInfo(
			ShadowNetworkInfo.newInstance(android.net.NetworkInfo.DetailedState.CONNECTED, type, 0, true, on)
		);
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

	private static String size(byte[] f) {
		return String.format(Locale.FRANCE, "%.1f Mo", f.length / 1000000f);
	}

	private void later(int minutes) throws Exception {
		ShadowLooper.idleMainLooper(minutes, java.util.concurrent.TimeUnit.MINUTES);
		came();
	}

	/** An app built by hand carries its words: a first start has French and English, whatever the network and the data saver. */
	@Test
	@SuppressWarnings("deprecation")
	public void carriedWordsNeedNoNetwork() throws Exception {
		final Map<String, byte[]> all = new HashMap<String, byte[]>();
		StringBuilder list = new StringBuilder("asset:words/\n");
		for (String code : new String[] { "fr", "en", "de" }) {
			for (File f : c.getFilesDir().listFiles()) if (f.getName().startsWith("words-")) f.delete();
			byte[] b = Files.readAllBytes(published(code).toPath());
			StringBuilder hex = new StringBuilder();
			for (byte x : MessageDigest.getInstance("SHA-256").digest(b)) hex.append(String.format("%02x", x));
			all.put("words/" + code + ".packed", b);
			list.append(code + "\t" + code + ".packed\t" + b.length + "\t" + hex + "\n");
		}
		Languages.list = list.toString();
		Web.net = (address, most) -> {
			throw new AssertionError("the network was asked for " + address);
		};
		Languages.carried = (name, most) -> {
			asked.add(name);
			return all.get(name);
		};
		ConnectivityManager m = (ConnectivityManager) c.getSystemService(Context.CONNECTIVITY_SERVICE);
		Shadows.shadowOf(m).setActiveNetworkInfo(null);
		start(1170);
		came();
		ready();
		Assert.assertNotNull(Languages.stored(c, "fr"));
		Assert.assertNotNull(Languages.stored(c, "en"));
		Assert.assertNull("only what is chosen", Languages.stored(c, "de"));
		Assert.assertEquals("[words/fr.packed, words/en.packed]", asked.toString());
		Assert.assertEquals("", Languages.status(c, "fr"));
		Assert.assertTrue(after("Elle etait "), after("Elle etait ").contains("était"));
		// Another start finds them there.
		start(1170);
		came();
		Assert.assertEquals(2, asked.size());
	}

	/** The words of a former version of the app, in a format this one refuses: French of @format 1, and one cut short. */
	private void former(String code, boolean cut) throws Exception {
		byte[][] now = Languages.read(published(code));
		byte[] context = new String(now[1], "UTF-8").replaceFirst("(?m)^@format \\d+$", "@format 1").getBytes("UTF-8");
		if (cut) context = "@words\nx:un\n".getBytes("UTF-8");
		for (File f : c.getFilesDir().listFiles()) if (f.getName().startsWith("words-" + code)) f.delete();
		Files.write(
			new File(c.getFilesDir(), "words-" + code + "-0123456789abcdef.gz").toPath(),
			packed((now[0].length + "\n").getBytes("UTF-8"), now[0], context)
		);
	}

	private void updatedApp(boolean carried, boolean cut) throws Exception {
		final byte[] b = Files.readAllBytes(published("fr").toPath());
		offer(b);
		Languages.list = Languages.list
			.replace("de\tgerman.gz", "fr\tfr.gz")
			.replace(PLACE, carried ? "asset:words/" : PLACE);
		Languages.carried = (name, most) -> b;
		former("fr", cut);
		Store.prefs(c)
			.edit()
			.putBoolean(Predictor.LANGUAGE + "en", false)
			.putBoolean(Drawn.ON, true)
			.putBoolean("caps", false)
			.commit();
		refusal = new IOException("no network");
		if (carried) Languages.carried = (name, most) -> {
			throw new IOException("not yet");
		};
		start(1170);
		came();
		ready();
		// Nothing to read yet: the keys write what they are told, and nothing stops.
		Assert.assertEquals("bonjuor ", after("bonjuor "));
		k.drew(new float[] { 1, 2 }, new float[] { 1, 1 }, 2, letter -> new float[] { 1, 1 });
		refusal = null;
		Languages.carried = (name, most) -> b;
		later(1);
		ready();
		Assert.assertEquals("one file of French", 1, c.getFilesDir().listFiles((d, n) -> n.startsWith("words-fr")).length);
		Assert.assertNotEquals("words-fr-0123456789abcdef.gz", Languages.stored(c, "fr").getName());
		Assert.assertEquals("", Languages.status(c, "fr"));
		Assert.assertEquals("bonjour ", after("bonjuor "));
	}

	/** After an update of the app, its own words take the place of those it cannot read, from the app or from the network. */
	@Test
	public void wordsOfAFormerFormatAreReplaced() throws Exception {
		for (boolean carried : new boolean[] { true, false })
			for (boolean cut : new boolean[] { false, true }) updatedApp(carried, cut);
	}

	/** A carried file is checked like one that came from the network. */
	@Test
	public void aDamagedCarriedFileIsNotKept() throws Exception {
		published();
		Languages.list = Languages.list.replace(PLACE, "asset:words/");
		Languages.carried = (name, most) -> new byte[] { 1, 2, 3 };
		Store.prefs(c)
			.edit()
			.putBoolean(Predictor.LANGUAGE + "de", true)
			.commit();
		start(1170);
		came();
		Assert.assertNull(Languages.stored(c, "de"));
		Assert.assertTrue(Languages.status(c, "de"), Languages.status(c, "de").contains("abîmés"));
	}

	/** Choosing a language is enough: its words come, serve, and leave with it. */
	@Test
	public void chosen() throws Exception {
		published();
		start(1170);
		Store.prefs(k).edit().putBoolean("caps", false).commit();
		ready();
		came();
		Assert.assertEquals("natürlcih ", after("natürlcih "));
		Assert.assertTrue("Only what is chosen comes", asked.isEmpty());
		Reglages a = opened();
		row(a, "Allemand").setChecked(true);
		came();
		Assert.assertEquals("[" + PLACE + "german.gz]", asked.toString());
		Assert.assertEquals("", Languages.status(c, "de"));
		shot(all(a), "languages");
		Assert.assertEquals("natürlich ", after("natürlcih "));
		row(a, "Allemand").setChecked(false);
		came();
		Assert.assertNull(Languages.stored(c, "de"));
		Assert.assertEquals("natürlcih ", after("natürlcih "));
	}

	/** The languages of the phone come at the first opening of the keyboard, without a page of settings. */
	@Test
	public void firstOpening() throws Exception {
		RuntimeEnvironment.setQualifiers("+de");
		published();
		java.util.concurrent.CountDownLatch go = held();
		start(1170);
		Assert.assertEquals("natürlcih ", after("natürlcih "));
		go.countDown();
		came();
		Assert.assertNotNull(Languages.stored(c, "de"));
		Assert.assertEquals("natürlich ", after("natürlcih "));
	}

	/** The words of an earlier version serve until those of this one are there, then leave. */
	@Test
	public void updated() throws Exception {
		published();
		words(c, "de");
		Store.prefs(c)
			.edit()
			.putBoolean(Predictor.LANGUAGE + "de", true)
			.putBoolean("caps", false)
			.commit();
		refusal = new IOException("no network");
		start(1170);
		ready();
		came();
		Assert.assertEquals("natürlich ", after("natürlcih "));
		File former = Languages.stored(c, "de");
		refusal = null;
		later(1);
		Assert.assertEquals(2, asked.size());
		Assert.assertFalse(former.exists());
		Assert.assertNotNull(Languages.stored(c, "de"));
		Assert.assertEquals("natürlich ", after("natürlcih "));
	}

	/** How far it is shows under the name, and nothing is asked twice. */
	@Test
	public void progress() throws Exception {
		published();
		final java.util.concurrent.CountDownLatch go = new java.util.concurrent.CountDownLatch(1);
		final java.util.concurrent.CountDownLatch half = new java.util.concurrent.CountDownLatch(1);
		final Web.Net quick = Web.net;
		Web.net = new Web.Net() {
			public byte[] read(String address, int most) throws IOException {
				return quick.read(address, most);
			}

			public byte[] read(String address, int most, Web.Progress told) throws IOException {
				told.read(most / 2 + 1);
				half.countDown();
				try {
					go.await();
				} catch (InterruptedException e) {
					throw new IOException(e);
				}
				return quick.read(address, most, told);
			}
		};
		Reglages a = opened();
		row(a, "Allemand").setChecked(true);
		Languages.sync(c);
		half.await();
		ShadowLooper.idleMainLooper();
		Assert.assertNotNull(says(all(a), size(file) + ", 50 %"));
		a.show(Reglages.SUGGESTIONS);
		Assert.assertNotNull(says(all(a), size(file) + ", 50 %"));
		// Not wanted any more while it comes: it leaves as soon as it is there.
		row(a, "Allemand").setChecked(false);
		go.countDown();
		came();
		Assert.assertEquals(1, asked.size());
		Assert.assertNull(Languages.stored(c, "de"));
		Assert.assertEquals("", Languages.status(c, "de"));
	}

	/** Each failure keeps nothing, says why in one line, and is tried again by itself. */
	@Test
	public void failures() throws Exception {
		published();
		byte[] good = file;
		String blocked = "Ce réseau bloque le téléchargement des mots : nouvel essai bientôt";
		Object[][] all = {
			{ new java.net.UnknownHostException("github.com"), "Mots en attente du réseau" },
			{ new Web.Refused(407), blocked },
			{ new javax.net.ssl.SSLHandshakeException("unknown issuer"), blocked },
		};
		refusal = (IOException) all[0][0];
		Reglages a = opened();
		row(a, "Allemand").setChecked(true);
		came();
		for (Object[] g : all) {
			refusal = (IOException) g[0];
			later(30);
			Assert.assertNotNull((String) g[1], says(all(a), (String) g[1]));
			Assert.assertNull(Languages.stored(c, "de"));
		}
		refusal = null;
		file = good.clone();
		file[good.length / 2]++;
		later(30);
		Assert.assertNotNull(says(all(a), "Mots reçus abîmés : nouvel essai bientôt"));
		Assert.assertNull(Languages.stored(c, "de"));
		file = good;
		// The network that comes back does not wait for the next try.
		for (ConnectivityManager.NetworkCallback n : phone().getNetworkCallbacks()) n.onAvailable(null);
		came();
		Assert.assertNotNull(Languages.stored(c, "de"));
		Assert.assertEquals("", Languages.status(c, "de"));
	}

	/** Android spares the network paid by the megabyte when the user asked for it: the words wait for another. */
	@Test
	public void dataSaver() throws Exception {
		published();
		network(ConnectivityManager.TYPE_MOBILE);
		ShadowConnectivityManager m = Shadows.shadowOf(
			(ConnectivityManager) c.getSystemService(Context.CONNECTIVITY_SERVICE)
		);
		m.setRestrictBackgroundStatus(ConnectivityManager.RESTRICT_BACKGROUND_STATUS_ENABLED);
		Reglages a = opened();
		row(a, "Allemand").setChecked(true);
		came();
		Assert.assertTrue(asked.isEmpty());
		String wait = size(file) + " : en attente du Wi-Fi, car l’économiseur de données est activé";
		Assert.assertNotNull(says(all(a), wait));
		m.setRestrictBackgroundStatus(ConnectivityManager.RESTRICT_BACKGROUND_STATUS_DISABLED);
		Languages.sync(c);
		came();
		Assert.assertEquals("Without the saver, a phone plan is good enough", 1, asked.size());
	}

	private ShadowConnectivityManager phone() {
		return Shadows.shadowOf((ConnectivityManager) c.getSystemService(Context.CONNECTIVITY_SERVICE));
	}

	/** The network is only watched once the keyboard is drawn: a start has nothing else to wait for. */
	@Test
	public void theFirstDrawingComesBeforeTheNetwork() throws Exception {
		start(1170);
		Assert.assertEquals(0, phone().getNetworkCallbacks().size());
		ShadowLooper.idleMainLooper(Clavier.TIDY_MS + Downloads.LISTENS_AFTER, java.util.concurrent.TimeUnit.MILLISECONDS);
		Assert.assertEquals("words, emojis and pictures", 3, phone().getNetworkCallbacks().size());
	}

	/** What waits for the network never holds a page: opened again, the settings watch nothing more. */
	@Test
	public void thePagesShareWhatWatchesTheNetwork() throws Exception {
		for (int i = 0; i < 3; i++) {
			page();
			ShadowLooper.idleMainLooper(Downloads.LISTENS_AFTER, java.util.concurrent.TimeUnit.MILLISECONDS);
			Assert.assertEquals("words, emojis and pictures", 3, phone().getNetworkCallbacks().size());
		}
	}

	private static String refused(byte[] file) throws IOException {
		File f = File.createTempFile("words", ".gz");
		try {
			Files.write(f.toPath(), file);
			return Assert.assertThrows(IOException.class, () -> Languages.read(f)).getMessage();
		} finally {
			Assert.assertTrue(f.delete());
		}
	}

	/** A file gives its two parts as they were written, and one that is damaged anywhere gives none. */
	@Test
	public void unpacked() throws Exception {
		byte[] good = packed("3\nabcdefg".getBytes("UTF-8"));
		File f = new File(c.getFilesDir(), "whole.gz");
		Files.write(f.toPath(), good);
		byte[][] parts = Languages.read(f);
		Assert.assertEquals("abc|defg", new String(parts[0], "UTF-8") + "|" + new String(parts[1], "UTF-8"));
		Assert.assertEquals("cut short", refused(packed("30\nabc".getBytes("UTF-8"))));
		Assert.assertEquals("cut short", refused(packed("-3\nabc".getBytes("UTF-8"))));
		Assert.assertEquals("no length", refused(packed("x\nabc".getBytes("UTF-8"))));
		Assert.assertEquals("no length", refused(packed("0000000000003\nabc".getBytes("UTF-8"))));
		Assert.assertEquals("too large", refused(packed(new byte[(16 << 20) + 1])));
		byte[] shorter = good.clone(),
			other = good.clone();
		shorter[good.length - Integer.BYTES]--;
		other[good.length - 2 * Integer.BYTES]++;
		Assert.assertEquals("longer than it says", refused(shorter));
		Assert.assertNotNull("another sum", refused(other));
	}

	/** Words another engine wrote, or cut short, leave the other languages at work. */
	@Test
	public void unreadable() throws Exception {
		start(1170);
		Store.prefs(k)
			.edit()
			.putBoolean("caps", false)
			.putBoolean(Predictor.LANGUAGE + "de", true)
			.commit();
		for (String w : new String[] { "", "x\n", "3\nab", "-4\nabc", "3\nabcdef" }) {
			offer(packed(w.getBytes("UTF-8")));
			Languages.sync(c);
			came();
			Assert.assertNotNull(w, Languages.stored(c, "de"));
			ready();
			Assert.assertEquals(w, "see you tomorrow ", after("see you tomorow "));
		}
	}

	/** A phone without place says so, keeps nothing, and the words come once there is some. */
	@Test
	public void full() throws Exception {
		published();
		File taken = new File(c.getFilesDir(), "words.part/taken");
		Assert.assertTrue(taken.mkdirs());
		Reglages a = opened();
		row(a, "Allemand").setChecked(true);
		came();
		Assert.assertNotNull(says(all(a), "Plus de place pour les mots : nouvel essai bientôt"));
		Assert.assertNull(Languages.stored(c, "de"));
		Assert.assertTrue(taken.delete() && taken.getParentFile().delete());
		later(1);
		Assert.assertNotNull(Languages.stored(c, "de"));
	}

	/** Asked before any word is read, the predictions answer nothing and stop nothing. */
	@Test
	public void beforeTheWords() {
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

	/** Without any words, typing goes on, and a build that no release publishes says why. */
	@Test
	public void none() throws Exception {
		for (String code : new String[] { "fr", "en" }) Assert.assertTrue(Languages.stored(c, code).delete());
		start(1170);
		ready();
		Assert.assertEquals("bonjuor ", after("bonjuor "));
		Assert.assertTrue(Languages.offers(c).isEmpty());
		Assert.assertNotNull(says(all(opened()), "Cette version d’essai n’a pas ces mots"));
	}
}
