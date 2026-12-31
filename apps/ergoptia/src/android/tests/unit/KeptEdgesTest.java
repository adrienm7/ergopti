package keyboard;

import static org.junit.Assert.*;

import android.content.*;
import android.database.Cursor;
import android.net.Uri;
import android.provider.ContactsContract;
import android.speech.tts.*;
import android.text.Selection;
import java.io.*;
import java.net.*;
import java.util.*;
import java.util.concurrent.atomic.AtomicInteger;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.*;
import org.robolectric.util.ReflectionHelpers;

/** What is kept of the user, at its last edges: words sent away, passwords, contacts out of reach, touches, a file that is too long. */
@Config(sdk = 34, qualifiers = "w390dp-h860dp-notnight-480dpi")
public class KeptEdgesTest extends Bench {

	private final Context c = RuntimeEnvironment.getApplication();
	private final Vault.Box usual = Vault.box;

	@Before
	public void safe() throws Exception {
		Vault.box = SecretsTest.box();
	}

	@After
	public void unsafe() {
		Vault.box = usual;
	}

	private SharedPreferences prefs() {
		return Store.prefs(c);
	}

	// ----- The words learned -----

	/** A word sent away is neither known, nor the user's own, nor in the list, although the memory still counts it. */
	@Test
	public void aWordSentAway() {
		Learned l = new Learned(c);
		l.add("zorblax", 9);
		l.add("zorbly", 9);
		assertTrue(l.owns("zorblax") && l.known().contains("zorblax"));
		assertEquals(2, l.all().size());
		// Another keyboard process learned it again after it was sent away.
		ergopti.dictionary.LearnedCore.neverPropose(
			ReflectionHelpers.<ergopti.dictionary.LearnedCore.Memory>getField(l, "core"),
			"zorblax"
		);
		assertFalse(l.owns("zorblax"));
		assertEquals("[zorbly]", l.known().toString());
		assertEquals(1, l.all().size());
		assertEquals("zorbly", l.all().get(0).word);
	}

	/** What follows a word is offered after its space alone, not after a sign. */
	@Test
	public void whatFollows() {
		prefs().edit().putInt(Learned.TIMES, 1).commit();
		Learned l = new Learned(c);
		for (int i = 0; i < 5; i++) for (String s : new String[] { "mon cher", "mon cher zorblax" }) l.typed(s);
		List<String> after = l.next("mon cher ", 3);
		assertEquals("[zorblax]", after.toString());
		for (String s : new String[] { "mon cher", "mon cher ! ", " ", "", "cher ) " })
			assertEquals(s, "[]", l.next(s, 3).toString());
	}

	// ----- Passwords -----

	/** A password too short, or typed while the user turns the vault off, is not kept. */
	@Test
	public void aPasswordNotKept() {
		prefs().edit().putInt(ClipLimits.TYPED, 60).commit();
		Typed t = new Typed(c);
		t.enter("org.bank", true);
		t.saw("ab");
		t.enter("org.bank", true);
		t.saw("secret-1");
		prefs().edit().putInt(ClipLimits.TYPED, ClipLimits.NEVER).commit();
		t.enter("org.bank", true);
		assertFalse(t.listens());
		prefs().edit().putInt(ClipLimits.TYPED, 60).commit();
		t.enter("org.bank", true);
		t.saw("secret-2");
		t.enter("org.other", false);
		List<Clips.Clip> all = ReflectionHelpers.callInstanceMethod(t, "known");
		assertEquals(1, all.size());
		assertEquals("secret-2", all.get(0).text);
		t.stop();
	}

	// ----- The contacts -----

	/** Contacts that answer nothing. */
	public static class Silent extends ContentProvider {

		static final AtomicInteger asked = new AtomicInteger();

		public boolean onCreate() {
			return true;
		}

		public Cursor query(Uri u, String[] cols, String s, String[] a, String o) {
			asked.incrementAndGet();
			return null;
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

	/** A phone whose contacts answer nothing gives no name, and is asked again only when a setting changed or time passed. */
	@Test
	public void contactsThatAnswerNothing() throws Exception {
		Robolectric.buildContentProvider(Silent.class).create(ContactsContract.AUTHORITY);
		Shadows.shadowOf((android.app.Application) c).grantPermissions(android.Manifest.permission.READ_CONTACTS);
		prefs().edit().putBoolean(Names.CONTACTS, true).putBoolean(Names.APPS, false).commit();
		Names.Reader r = new Names.Reader(c);
		int[] wanted = { 1, 1, 2, 3 };
		int before = Silent.asked.get();
		for (int i = 0; i < wanted.length; i++) {
			if (i == 3) ShadowSystemClock.advanceBy(java.time.Duration.ofDays(2));
			r.refresh(i == 2);
			for (int n = 0; Silent.asked.get() - before < wanted[i] && n < 400; n++) Thread.sleep(5);
			Thread.sleep(30);
			assertEquals("" + i, wanted[i], Silent.asked.get() - before);
		}
		assertFalse(r.names().each().iterator().hasNext());
	}

	// ----- Where the fingers fall -----

	/** A touch erased, or a sign that ends the word, does not move the letters of a corrected word. */
	@Test
	public void aCorrectedWord() throws Exception {
		Layout l = Store.layout(c);
		List<Board.Key> keys = new ArrayList<>();
		String[] codes = new String[2];
		for (String code : l.rows.keySet()) {
			String s = l.at(code, 0);
			int i = "n".equals(s) ? 0 : "s".equals(s) ? 1 : -1;
			if (i < 0) continue;
			codes[i] = code;
			keys.add(new Board.Key(Board.CHAR, code, i, 0, 1));
		}
		assertEquals(2, keys.size());
		String[][] all = {
			{ "man", "", "1" },
			{ "man", ".", "1" },
			{ "man", "x", "1" },
			{ "ban", "", "0" },
			{ "", "", "0" },
			{ "mannnnn", "", "0" },
		};
		for (String[] g : all) {
			Aims.forget(c);
			Aims a = new Aims(c);
			a.at("test");
			keys.get(0).h = keys.get(1).h = 1;
			ReflectionHelpers.setField(a, "listens", true);
			float at = keys.get(0).code.equals(codes[1]) ? keys.get(0).x : keys.get(1).x;
			for (char x : ("man" + g[1]).toCharArray()) a.touch("k" + x, "" + x, at + .6f, .5f, 0, 0);
			a.mended(g[0], g[0].isEmpty() ? "" : g[0].substring(0, g[0].length() - 1) + "s", keys, l);
			assertEquals(g[0] + g[1], g[2].equals("1"), a.spot(codes[1]) != null);
			a.save();
		}
	}

	// ----- The words drawn -----

	/** A name in two casings counts once, the most used first; a name that is also a word comes after it. */
	@Test
	public void theCapitalsOfWhatIsDrawn() throws Exception {
		Drawn d = new Drawn(c);
		Names none = new Names(),
			some = new Names();
		ReflectionHelpers.callInstanceMethod(
			some,
			"add",
			ReflectionHelpers.ClassParameter.from(String.class, "Pierre Zorblax")
		);
		Predictor p = new Predictor(c);
		List<List<String>> often = Arrays.asList(
			Arrays.asList("Zorblax", "zorblax", "QWERTZ"),
			Collections.<String>emptyList()
		);
		String[] made = {
			"[Zorblax, QWERTZ, pierre]",
			"[Zorblax, QWERTZ, Pierre]",
			"[Zorblax, qwertz, Pierre]",
			"[zorblax, qwertz, pierre]",
		};
		List<String> found = Arrays.asList("zorblax", "qwertz", "pierre"),
			got = new ArrayList<>();
		Map<String, Integer> whole = new HashMap<>();
		for (String w : found) whole.put(w, 0);
		for (int i = 0; i < 4; i++) {
			d.own(often.get(i / 2), i == 0 || i == 3 ? none : some, Collections.<String>emptyList());
			got.add(
				ReflectionHelpers.callInstanceMethod(
					d,
					"written",
					ReflectionHelpers.ClassParameter.from(List.class, found),
					ReflectionHelpers.ClassParameter.from(Map.class, whole),
					ReflectionHelpers.ClassParameter.from(Predictor.class, p)
				).toString()
			);
		}
		assertEquals(Arrays.asList(made), got);
	}

	// ----- The voice that reads -----

	/** An engine that tells no voice reads with its own; the best voice of the phone stays the best, whatever the order. */
	@Test
	@Config(shadows = SpeechTest.Mouth.class)
	public void theVoiceOfTheEngine() throws Exception {
		start(1170);
		k.f.e.append("texte");
		Selection.setSelection(k.f.e, 5);
		k.speak();
		ShadowTextToSpeech.addLanguageAvailability(Locale.forLanguageTag("fr-FR"));
		SpeechTest.mouth().getOnInitListener().onInit(TextToSpeech.SUCCESS);
		assertEquals("texte", SpeechTest.mouth().getLastSpokenText());
		k.speak();
		Voice far = SpeechTest.voice("far", "fr-FR", 500, true);
		for (String name : new String[] { "a", "b", "c", "d", "e" })
			ShadowTextToSpeech.addVoice(SpeechTest.voice(name, "fr-FR", name.equals("c") ? 400 : 100, false));
		ShadowTextToSpeech.addVoice(far);
		ShadowTextToSpeech.getLastTextToSpeechInstance().setVoice(far);
		k.speak();
		assertEquals("c", SpeechTest.mouth().getCurrentVoice().getName());
	}

	// ----- What the network gives -----

	/** The answers of the network of these tests: so many bytes, whatever is asked. */
	private static int bytes;

	private static void network() {
		try {
			URL.setURLStreamHandlerFactory(protocol ->
				!protocol.equals("https")
					? null
					: new URLStreamHandler() {
							@Override
							protected URLConnection openConnection(URL u) {
								return new HttpURLConnection(u) {
									public void connect() {}

									public void disconnect() {}

									public boolean usingProxy() {
										return false;
									}

									public int getResponseCode() {
										return u.getPath().equals("/none") ? 404 : 200;
									}

									public InputStream getInputStream() {
										return new ByteArrayInputStream(new byte[bytes]);
									}
								};
							}
						}
			);
		} catch (Error e) {
			// Set once for all the tests of this process.
		}
	}

	/** An answer longer than allowed is refused, whether or not someone follows it. */
	@Test
	public void anAnswerTooLong() throws Exception {
		network();
		Web.Net net = Web.net;
		int[] told = new int[1];
		for (Web.Progress p : new Web.Progress[] { null, n -> told[0] = n }) {
			bytes = 20000;
			assertEquals(20000, net.read("https://example.org/a", 20000, p).length);
			assertEquals(p == null ? 0 : 20000, told[0]);
			try {
				net.read("https://example.org/a", 19999, p);
				fail("read");
			} catch (IOException e) {
				assertEquals("too large", e.getMessage());
			}
		}
		try {
			net.read("https://example.org/none", 9, null);
			fail("read");
		} catch (Web.Refused e) {
			assertEquals(404, e.code);
		}
		try {
			net.read("http://example.org/a", 9, null);
			fail("read");
		} catch (IOException e) {
			assertEquals("not https", e.getMessage());
		}
		assertEquals("without anyone to tell", 9, net.read("https://example.org/a", (bytes = 9)).length);
	}

	// ----- What the clean-up wakes -----

	/** The keyboard that lives cleans its own copies and its own passwords. */
	@Test
	public void theWakeOfTheForgetting() {
		prefs().edit().putInt(ClipLimits.TYPED, 60).commit();
		Typed t = new Typed(c);
		t.enter("org.bank", true);
		t.saw("secret-1");
		t.enter("", false);
		List<Clips.Clip> all = ReflectionHelpers.callInstanceMethod(t, "known");
		assertEquals(1, all.size());
		all.get(0).at = 1;
		new Forget().onReceive(c, new Intent(Vault.TYPED));
		assertEquals("[]", ReflectionHelpers.callInstanceMethod(t, "known").toString());
		new Forget().onReceive(c, new Intent("other"));
		t.stop();
	}

	// ----- Backspace and the finger that slides -----

	/** The letter Backspace took is given back with the word before it, whatever the line held. */
	@Test
	public void theFirstLetterComesBack() throws Exception {
		start(1080);
		prefs().edit().putBoolean("caps", false).commit();
		ShadowLooper.idleMainLooper();
		for (String[] g : new String[][] {
			{ "a", "", "a" },
			{ "ab", "a", "ab" },
			{ "un\nb", "un\n", "un\nb" },
			{ "mot 😀", "mot ", "mot 😀" },
			{ "ailleurs", "tout autre", "tout autre" },
		}) {
			k.f.e.clear();
			k.f.e.append(g[1]);
			Selection.setSelection(k.f.e, g[1].length());
			Eraser e = new Eraser(k);
			e.lands(g[0].substring(g[0].lastIndexOf('\n') + 1));
			e.slides(0);
			assertEquals(g[0], g[2], k.f.e.toString());
			e.slides(1);
			assertTrue(g[0], k.f.e.length() < g[2].length());
			e.slides(0);
			assertEquals(g[0], g[2], k.f.e.toString());
		}
	}
}
