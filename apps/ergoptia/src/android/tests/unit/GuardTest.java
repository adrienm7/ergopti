package keyboard;

import android.content.*;
import android.text.*;
import android.view.*;
import android.view.inputmethod.*;
import java.io.*;
import java.util.*;
import org.junit.*;
import org.junit.runner.RunWith;
import org.robolectric.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.*;

/** What the keyboard keeps to itself, and what it does when a file, a site or an application lets it down. */
@RunWith(RobolectricTestRunner.class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = 34, qualifiers = "w390dp-h860dp-notnight-480dpi")
public class GuardTest {

	private static final int TEXT = InputType.TYPE_CLASS_TEXT,
		PASSWORD = TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD;
	/** The keyboard, its view and its fake field, with what presses its keys. */
	private final Bench t = new Bench() {};
	private final Web.Net net = Web.net;

	@Before
	public void phone() {
		t.french();
		t.start(1170);
	}

	@After
	public void offline() {
		Web.net = net;
	}

	/** Enters another field, as an application does. */
	private void field(int type, int options) {
		t.k.onFinishInputView(true);
		t.k.onFinishInput();
		t.k.i.inputType = type;
		t.k.i.imeOptions = options;
		t.k.onStartInput(t.k.i, false);
		t.k.onStartInputView(t.k.i, false);
		t.lay();
	}

	private void write(String s) {
		t.k.f.e.replace(0, t.k.f.e.length(), s);
		Selection.setSelection(t.k.f.e, s.length());
	}

	private static Object get(Object o, Class<?> c, String name) throws Exception {
		java.lang.reflect.Field f = c.getDeclaredField(name);
		f.setAccessible(true);
		return f.get(o);
	}

	private Object part(String name) throws Exception {
		return get(t.k, Clavier.class, name);
	}

	/** Leaves the other threads the time to answer. */
	private void settle() throws Exception {
		for (int i = 0; i < 12; i++) {
			Thread.sleep(40);
			ShadowLooper.idleMainLooper(500, java.util.concurrent.TimeUnit.MILLISECONDS);
			t.lay();
		}
	}

	// ----- The search of GIFs -----

	private static final String ONE =
		"{\"data\":{\"memes\":[{\"name\":\"one\",\"url\":\"https://i.imgflip.com/one.png\",\"width\":300}]}}";
	/** The addresses asked, in order. */
	private final List<String> asked = Collections.synchronizedList(new ArrayList<String>());

	private static byte[] png() {
		android.graphics.Bitmap b = android.graphics.Bitmap.createBitmap(8, 8, android.graphics.Bitmap.Config.ARGB_8888);
		ByteArrayOutputStream o = new ByteArrayOutputStream();
		b.compress(android.graphics.Bitmap.CompressFormat.PNG, 100, o);
		return o.toByteArray();
	}

	/** Turns the search on, with one source that needs a key; `pictures` gives the pictures. */
	private void web(final Web.Net pictures) {
		Store.prefs(t.k)
			.edit()
			.putBoolean(Web.ON, true)
			.putString(Web.KEY + "giphy", "k")
			.putString(Web.SOURCE, Web.Source.GIPHY.name())
			.commit();
		Web.net = new Web.Net() {
			public byte[] read(String a, int most) throws IOException {
				asked.add(a);
				return a.contains("i.imgflip.com") ? pictures.read(a, most) : ONE.getBytes("UTF-8");
			}
		};
	}

	/** How many times a text went to a site. */
	private int sent(String text) {
		int n = 0;
		synchronized (asked) {
			for (String a : asked) if (a.contains(text)) n++;
		}
		return n;
	}

	private Gifs gifs() {
		t.k.tool(9);
		return (Gifs) t.fr.getChildAt(2);
	}

	/** The last words are ready in the search; they leave only once the user asks. */
	@Test
	public void gifsWaitForATouch() throws Exception {
		web((a, n) -> png());
		field(TEXT, 0);
		write("Eddy Malou");
		Gifs g = gifs();
		settle();
		Assert.assertEquals(asked.toString(), 0, asked.size());
		View ask = (View) get(g, Gifs.class, "state");
		Assert.assertEquals(View.VISIBLE, ask.getVisibility());
		ask.performClick();
		settle();
		Assert.assertEquals(1, sent("q=Eddy+Malou"));
	}

	/** A field that keeps to itself what is typed gives the search no word. */
	@Test
	public void gifsForgetPrivateWords() throws Exception {
		web((a, n) -> png());
		int[][] fields = {
			{ TEXT, EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING },
			{ TEXT | InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS, 0 },
			{ TEXT | InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS, 0 },
			{ PASSWORD, 0 },
		};
		for (int[] f : fields) {
			field(f[0], f[1]);
			write("mots discrets");
			Assert.assertEquals("", get(gifs(), Gifs.class, "search").toString());
			settle();
		}
		Assert.assertEquals(0, sent("discrets"));
	}

	private void take(Gifs g) throws Exception {
		java.lang.reflect.Method m = Gifs.class.getDeclaredMethod("take", Web.Item.class);
		m.setAccessible(true);
		m.invoke(g, new Web.Item("one", "https://i.imgflip.com/one.png", "https://i.imgflip.com/full.png"));
	}

	/** A picture that arrives once its page is closed goes nowhere: another field may be in use by then. */
	@Test
	public void gifKeepsToItsField() throws Exception {
		final java.util.concurrent.CountDownLatch slow = new java.util.concurrent.CountDownLatch(1);
		web((a, n) -> {
			for (boolean open = !a.contains("full"); !open; ) try {
				slow.await();
				open = true;
			} catch (InterruptedException e) {
				// The page stops its threads; a slow site answers all the same.
			}
			return png();
		});
		field(TEXT, 0);
		take(gifs());
		Thread.sleep(100);
		t.k.i.contentMimeTypes = new String[] { "image/*" };
		field(TEXT, 0);
		Bench.sent = null;
		slow.countDown();
		settle();
		Assert.assertNull(Bench.sent);
		take(gifs());
		settle();
		Assert.assertNotNull("in its own field it is written", Bench.sent);
	}

	@Test
	public void gifThatDoesNotComeSaysSo() throws Exception {
		web((a, n) -> {
			if (a.contains("full")) throw new IOException("offline");
			return png();
		});
		field(TEXT, 0);
		Gifs g = gifs();
		settle();
		take(g);
		settle();
		android.widget.TextView said = (android.widget.TextView) get(g, Gifs.class, "state");
		Assert.assertTrue(said.getText().toString(), said.getText().toString().startsWith("L’image n’arrive pas"));
	}

	/** The sites allow no copy of their pictures: they stay in memory, and those of an older version go away. */
	@Test
	public void gifsLeaveNothingOnTheDisk() throws Exception {
		File old = new File(t.k.getCacheDir(), "web");
		Assert.assertTrue(old.mkdirs());
		Store.write(new File(old, "a-1"), "x");
		t.start(1170);
		Assert.assertFalse(old.exists());
		web((a, n) -> png());
		field(TEXT, 0);
		gifs();
		settle();
		Assert.assertEquals("shown once", 1, sent("one.png"));
		Assert.assertFalse(old.exists());
	}

	/** The sites limit the number of searches: Enter spends one. */
	@Test
	public void enterSearchesOnce() throws Exception {
		web((a, n) -> png());
		field(TEXT, 0);
		write("chat");
		gifs().entered();
		settle();
		Assert.assertEquals(asked.toString(), 1, sent("q=chat"));
	}

	private static String nested(int times) {
		StringBuilder b = new StringBuilder("{\"data\":");
		for (int i = 0; i < times; i++) b.append("{\"a\":");
		return b.toString();
	}

	/** An answer is only read as far as it makes sense, and a picture no larger than the screen needs. */
	@Test
	public void gifAnswersStayWithinBounds() throws Exception {
		try {
			Web.parse(nested(200000));
			Assert.fail("read");
		} catch (IOException e) {
			Assert.assertTrue(e.getMessage(), e.getMessage().contains("niveaux"));
		}
		Assert.assertEquals("a bracket in a text is no level", "[[[", Store.json("{\"a\":\"[[[\"}").getString("a"));
		android.graphics.Bitmap b = android.graphics.Bitmap.createBitmap(
			4000,
			40,
			android.graphics.Bitmap.Config.ARGB_8888
		);
		ByteArrayOutputStream o = new ByteArrayOutputStream();
		b.compress(android.graphics.Bitmap.CompressFormat.PNG, 100, o);
		Assert.assertEquals(1000, Gifs.read(t.k, o.toByteArray()).getIntrinsicWidth());
	}

	/** Each site is named in the words it asks for, beside its pictures, with a way to its page. */
	@Test
	public void gifsNameTheirSite() throws Exception {
		web((a, n) -> png());
		String[] credits = { "Powered by KLIPY", "Powered by KLIPY", "Powered By GIPHY", "imgflip.com" };
		Store.prefs(t.k)
			.edit()
			.putString(Web.KEY + "klipy", "k")
			.commit();
		for (Web.Source s : Web.Source.values()) {
			// The user's own pictures come from no site (MemesTest).
			if (s == Web.Source.MINE) continue;
			Store.prefs(t.k).edit().putString(Web.SOURCE, s.name()).commit();
			field(TEXT, 0);
			Gifs g = gifs();
			t.lay();
			android.widget.TextView credit = (android.widget.TextView) get(g, Gifs.class, "credit");
			Assert.assertEquals(credits[s.ordinal()], credit.getText().toString());
			String hint = get(get(g, Gifs.class, "field"), Page.Field.class, "hint").toString();
			Assert.assertEquals(s.name(), s.name.equals("Klipy"), hint.equals("Search KLIPY"));
			Assert.assertTrue("in sight", credit.getRight() <= t.fr.getWidth() && credit.getWidth() > 0);
			t.shot(t.fr, "gif_credit_" + s.name());
			credit.performClick();
			Assert.assertEquals(s.home, Shadows.shadowOf(t.k).getNextStartedActivity().getDataString());
			settle();
		}
	}

	// ----- What is kept -----

	private Clips clips() throws Exception {
		return (Clips) part("clips");
	}

	/** Once asked, what is copied from a private window stays out of the history; outside of any field, it is kept again. */
	@Test
	public void privateCopiesAreNotKept() throws Exception {
		// Kept as sensitive copies otherwise (SecretsTest).
		Store.prefs(t.k).edit().putBoolean(Clips.PRIVATE, false).commit();
		field(TEXT, EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING);
		clips().add("discret");
		Assert.assertTrue(clips().all.isEmpty());
		t.k.onFinishInputView(true);
		t.k.onFinishInput();
		clips().add("ordinaire");
		Assert.assertEquals(1, clips().all.size());
	}

	/** A field that refuses suggestions often holds a code, a name or a phrase of recovery: nothing is learned there. */
	@Test
	public void codesAreNotLearned() throws Exception {
		Learned l = (Learned) ((java.util.concurrent.Future<?>) part("learnedWords")).get();
		for (int[] f : new int[][] {
			{ TEXT | InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS, 0 },
			{ TEXT, 0 },
		}) {
			field(f[0], f[1]);
			for (int i = 0; i < 3; i++) {
				write("");
				t.k.value("zibeline ");
			}
			Assert.assertEquals(f[0] == TEXT, l.owns("zibeline"));
		}
	}

	/** A code serves once: it goes after an hour, whatever the limit, unless it is pinned. */
	@Test
	public void codesLeaveSoon() throws Exception {
		field(TEXT, 0);
		for (int days : new int[] { 0, 30 }) {
			Store.prefs(t.k).edit().putInt("clipDays", days).commit();
			clips().all.clear();
			for (String s : new String[] { "493 021", "1234", "un texte" }) clips().add(s);
			for (Clips.Clip k : clips().all) {
				k.at -= 61 * 60 * 1000;
				k.pinned = k.text.equals("1234");
			}
			clips().trim();
			Assert.assertEquals(2, clips().all.size());
			for (Clips.Clip k : clips().all) Assert.assertNotEquals("493 021", k.text);
		}
	}

	/** The addresses offered are those the user typed, not those the cursor went through. */
	@Test
	public void onlyTypedAddressesAreLearned() throws Exception {
		field(TEXT, 0);
		write("bob@example.org");
		t.k.onUpdateSelection(0, 0, 15, 15, -1, -1);
		field(TEXT, 0);
		Assert.assertEquals("[]", Mails.known(Store.prefs(t.k)).toString());
		write("");
		t.k.value("eve@example.org");
		t.k.onUpdateSelection(0, 0, 15, 15, -1, -1);
		field(TEXT, 0);
		Assert.assertEquals("[eve@example.org]", Mails.known(Store.prefs(t.k)).toString());
	}

	// ----- Voice -----

	/** Gives the phone an engine that listens. */
	private Dictee listens() throws Exception {
		Shadows.shadowOf(RuntimeEnvironment.getApplication()).grantPermissions(Dictee.PERMISSION);
		ComponentName engine = new ComponentName("org.voice", "org.voice.Engine");
		ShadowPackageManager p = Shadows.shadowOf(t.k.getPackageManager());
		p.addServiceIfNotPresent(engine);
		p.addIntentFilterForService(engine, new IntentFilter("android.speech.RecognitionService"));
		return (Dictee) part("dictee");
	}

	/** The voice goes to another application: never from a password field, and never without a word about which one. */
	@Test
	public void voiceStaysWhereItIsAsked() throws Exception {
		Dictee d = listens();
		field(PASSWORD, 0);
		t.k.voice();
		Assert.assertFalse(d.on());
		field(TEXT, 0);
		t.k.voice();
		Assert.assertTrue(d.on());
		java.lang.reflect.Field engine = Dictee.class.getDeclaredField("engine");
		engine.setAccessible(true);
		engine.set(d, Dictee.LOCAL);
		d.onError(12);
		Assert.assertTrue("Android's engine takes over", d.on());
		Assert.assertTrue(part("notice").toString(), part("notice").toString().contains("Internet"));
	}

	/** An engine that answers late does not open the microphone again. */
	@Test
	public void lateErrorsAreIgnored() throws Exception {
		Dictee d = listens();
		field(TEXT, 0);
		t.k.voice();
		java.lang.reflect.Field engine = Dictee.class.getDeclaredField("engine");
		engine.setAccessible(true);
		engine.set(d, Dictee.LOCAL);
		t.k.onFinishInputView(true);
		d.onError(12);
		Assert.assertFalse(d.on());
	}

	private File screenshot() throws Exception {
		File f = Partage.fresh(t.k, "png");
		try (FileOutputStream o = new FileOutputStream(f)) {
			o.write(png());
		}
		return f;
	}

	/** What was removed, or is past its time, leaves the disk when the keyboard closes. */
	@Test
	public void removedCopiesLeaveTheDisk() throws Exception {
		field(TEXT, 0);
		clips().add(screenshot(), "image/png");
		clips().add("vieux");
		Assert.assertEquals(2, Clips.pictures(t.k).list().length);
		clips().all.get(0).at -= 40 * 86400000L;
		clips().remove(new ArrayList<Clips.Clip>(clips().all.subList(1, 2)));
		clips().add("vieux");
		clips().all.get(0).at -= 40 * 86400000L;
		t.k.onFinishInputView(true);
		Assert.assertEquals(0, Clips.pictures(t.k).list().length);
		Assert.assertTrue(clips().all.isEmpty());
		Assert.assertTrue(new Clips(t.k, t.k).all.isEmpty());
	}

	/** A list that cannot be read is not quoted in the log, and costs none of the screenshots. */
	@Test
	public void brokenListsAreNeitherToldNorPunished() throws Exception {
		field(TEXT, 0);
		clips().add(screenshot(), "image/png");
		String name = clips().all.get(0).picture;
		new Clips(t.k, t.k); // Waits for the list of the screenshot.
		Store.write(Clips.file(t.k), "[[1,0,\"texte discret\"");
		Store.write(Learned.file(t.k), "{\"words\":{\"mot discret\"");
		Clips again = new Clips(t.k, t.k);
		new Learned(t.k);
		StringBuilder log = new StringBuilder();
		for (ShadowLog.LogItem i : ShadowLog.getLogsForTag("Clavier")) log.append(i.msg).append(i.throwable);
		Assert.assertTrue(log.toString(), log.toString().contains("unreadable"));
		Assert.assertFalse(log.toString(), log.toString().contains("discret"));
		Assert.assertEquals(1, again.all.size());
		Assert.assertEquals(name, again.all.get(0).picture);
		Assert.assertTrue(again.picture(again.all.get(0)).exists());
	}

	/** A screenshot written in a private field stays there alone, as a text does. */
	@Test
	public void privateScreenshotsAreNotKept() throws Exception {
		field(PASSWORD, 0);
		clips().add(screenshot(), "image/png");
		Assert.assertTrue(clips().all.isEmpty());
	}

	// ----- What Android does around the keyboard -----

	/** When the screen turns during a search, the keys go back to the application before Android asks where they write. */
	@Test
	public void turningTheScreenEndsTheSearch() throws Exception {
		field(TEXT, 0);
		t.k.emojis();
		java.lang.reflect.Method search = Emojis.class.getDeclaredMethod("search");
		search.setAccessible(true);
		search.invoke(t.fr.getChildAt(2));
		Assert.assertNotSame(t.k.f, t.k.getCurrentInputConnection());
		android.content.res.Configuration turned = new android.content.res.Configuration(
			t.k.getResources().getConfiguration()
		);
		t.k.onConfigurationChanged(turned);
		Assert.assertSame(t.k.f, t.k.getCurrentInputConnection());
		// The same while the bar takes the abbreviation of a hotstring.
		write("un texte");
		Selection.setSelection(t.k.f.e, 0, 8);
		Assert.assertTrue(((Selected) part("selected")).make());
		Assert.assertNotSame(t.k.f, t.k.getCurrentInputConnection());
		t.k.onConfigurationChanged(turned);
		Assert.assertSame(t.k.f, t.k.getCurrentInputConnection());
	}

	// ----- Files of other applications -----

	/** A broken layout is refused in words, whatever is wrong with it. */
	@Test
	public void brokenLayoutsAreRefused() throws Exception {
		StringBuilder tags = new StringBuilder("<keyboard name=\"x\">");
		for (int i = 0; i < 50000; i++) tags.append("<a>");
		String[] files = {
			"<keyboard name=\"x\"><modifierMap id=\"a\"/></keyboard>",
			tags.toString(),
			nested(200000),
			"{}",
			"",
			"<",
		};
		for (String f : files)
			try {
				Store.importLayout(t.k, "", f.getBytes("UTF-8"));
				Assert.fail(f.substring(0, Math.min(40, f.length())));
			} catch (IOException e) {
				Assert.assertNotNull(e.getMessage());
			} catch (org.json.JSONException e) {
				Assert.assertNotNull(e.getMessage());
			}
	}

	/** A photo that cannot be read, for whatever reason, is no more than one that is not offered. */
	@Test
	public void unreadablePhotosAreLeftAside() throws Exception {
		Captures c = (Captures) part("captures");
		java.lang.reflect.Method thumb = Captures.class.getDeclaredMethod(
			"thumb",
			ContentResolver.class,
			android.net.Uri.class
		);
		thumb.setAccessible(true);
		RuntimeException[] whys = {
			new IllegalStateException("Only owner is able to interact with pending item"),
			new SecurityException("no permission"),
		};
		for (int i = 0; i < whys.length; i++) {
			final RuntimeException why = whys[i];
			android.net.Uri u = android.net.Uri.parse("content://media/external/images/media/" + (70 + i));
			Shadows.shadowOf(t.k.getContentResolver()).registerInputStreamSupplier(u, () -> {
				throw why;
			});
			Assert.assertNull(thumb.invoke(c, t.k.getContentResolver(), u));
			c.uri = u;
			c.mime = "image/png";
			c.picture = android.graphics.Bitmap.createBitmap(8, 8, android.graphics.Bitmap.Config.ARGB_8888);
			field(TEXT, 0);
			c.uri = u;
			c.mime = "image/png";
			java.lang.reflect.Method take = Clavier.class.getDeclaredMethod("capture", boolean.class);
			take.setAccessible(true);
			take.invoke(t.k, false);
			settle();
			Assert.assertEquals("Capture illisible", part("notice"));
		}
	}

	private static int photoThreads() {
		int n = 0;
		for (Thread one : Thread.getAllStackTraces().keySet()) if (one.getName().equals("captures")) n++;
		return n;
	}

	/** Hundreds of photos that arrive together are looked at once or twice, by one thread. */
	@Test
	public void manyNewPhotosTakeOneThread() throws Exception {
		Captures c = (Captures) part("captures");
		java.lang.reflect.Method look = Captures.class.getDeclaredMethod("look");
		look.setAccessible(true);
		int before = photoThreads();
		for (int i = 0; i < 300; i++) look.invoke(c);
		Assert.assertTrue(photoThreads() + " threads", photoThreads() <= before + 1);
	}

	/** A field that also takes a name, or several people, keeps its spaces. */
	@Test
	public void namesKeepTheirSpace() throws Exception {
		int mail = TEXT | InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS;
		int[] types = { TEXT, mail | InputType.TYPE_TEXT_FLAG_MULTI_LINE, mail };
		String[] hints = { "Nom ou e-mail", null, null },
			wanted = { "Jean Dupont", "Jean Dupont", "JeanDupont" };
		for (int i = 0; i < types.length; i++) {
			t.k.i.hintText = hints[i];
			field(types[i], 0);
			write("");
			for (String s : new String[] { "Jean", " ", "Dupont" }) t.k.value(s);
			t.eq(wanted[i]);
		}
	}

	/** The history stays small enough to be read at each start; what is pinned is never counted. */
	@Test
	public void copiesHaveALimit() throws Exception {
		field(TEXT, 0);
		clips().add("epingle");
		clips().all.get(0).pinned = true;
		char[] big = new char[90000];
		Arrays.fill(big, 'x');
		for (int i = 0; i < 40; i++) clips().add(new String(big) + i);
		long sum = 0;
		for (Clips.Clip k : clips().all) sum += k.text.length();
		Assert.assertTrue(sum + " characters", sum <= Shared.Defaults.CLIP_WEIGHT + 10);
		Assert.assertTrue("the last one stays", clips().all.get(0).text.endsWith("39"));
		Assert.assertTrue("so does the pinned one", clips().all.get(clips().all.size() - 1).pinned);
		Assert.assertEquals(clips().all.size(), new Clips(t.k, t.k).all.size());
	}

	/** The copy of a screenshot takes a while: it is written in the field it was asked for, or nowhere. */
	@Test
	public void screenshotsKeepToTheirField() throws Exception {
		Captures c = (Captures) part("captures");
		android.net.Uri u = android.net.Uri.parse("content://media/external/images/media/90");
		Shadows.shadowOf(t.k.getContentResolver()).registerInputStreamSupplier(u, () -> new ByteArrayInputStream(png()));
		java.lang.reflect.Method take = Clavier.class.getDeclaredMethod("capture", boolean.class);
		take.setAccessible(true);
		t.k.i.contentMimeTypes = new String[] { "image/*" };
		for (boolean leaves : new boolean[] { true, false }) {
			field(TEXT, 0);
			c.uri = u;
			c.mime = "image/png";
			Bench.sent = null;
			take.invoke(t.k, true);
			if (leaves) field(TEXT, 0);
			settle();
			Assert.assertEquals(leaves, Bench.sent == null);
		}
	}

	/** The words heard are only lent to the field until the sentence ends: a key keeps them. */
	@Test
	public void keysKeepTheWordsHeard() throws Exception {
		field(TEXT, 0);
		t.k.heard("bonjour tout le monde", false);
		t.k.value(",");
		t.eq("bonjour tout le monde,");
		write("");
		t.k.heard("bonsoir", false);
		t.k.back();
		t.eq("bonsoi");
	}

	/** What is read aloud stops with the keyboard, whose button is the only way to stop it. */
	@Test
	public void readingEndsWithTheKeyboard() throws Exception {
		field(TEXT, 0);
		write("un texte");
		t.k.speak();
		Lecture l = (Lecture) part("lecture");
		Assert.assertEquals("un texte", get(l, Lecture.class, "waiting"));
		t.k.onFinishInputView(true);
		Assert.assertNull(get(l, Lecture.class, "waiting"));
	}

	/** Android's own class, which finds no engine here and says so from its constructor. */
	@Implements(android.speech.tts.TextToSpeech.class)
	public static class NoEngine {}

	/** The button says so each time, not only the first. */
	@Test
	@Config(shadows = NoEngine.class)
	public void missingReadingEngineIsToldEachTime() {
		final List<String> said = new ArrayList<String>();
		Lecture l = new Lecture(
			t.k,
			new Lecture.Host() {
				public void said(String m) {
					said.add(m);
				}
			}
		);
		for (int i = 1; i < 4; i++) {
			l.toggle("bonjour");
			Assert.assertEquals(i, said.size());
		}
	}

	/** The engine is never told more words than it holds: it would drop them one by one at the first word typed. */
	@Test
	public void theEngineHoldsWhatItIsTold() throws Exception {
		Learned l = new Learned(t.k);
		for (int i = 0; i < 3000; i++) {
			String w = "mot";
			for (int k = i; k > 0; k /= 26) w += (char) ('a' + (k % 26));
			l.typed("un " + w);
			l.typed("deux trois " + w);
		}
		int told = l.memory().split("\n").length,
			held = new ergopti.dictionary.Rules(Store.asset(t.k, "words/context.toml")).number("learning.max_entries");
		Assert.assertTrue(told + " told, " + held + " held", told > 1000 && told < held);
	}

	/** A long row of emojis is removed whole, never by halves. */
	@Test
	public void emojisAreNotCutInHalf() throws Exception {
		field(TEXT, 0);
		StringBuilder b = new StringBuilder();
		for (int i = 0; i < 60; i++) b.append("\ud83d\ude00");
		write(b + "!");
		t.k.word();
		String s = t.k.f.e.toString();
		Assert.assertEquals(0, s.length() % 2);
		write("!" + b);
		Selection.setSelection(t.k.f.e, 0);
		t.k.act("deleteword");
		Assert.assertEquals(b.toString(), t.k.f.e.toString());
	}

	/** Two layouts named in another script keep a file each; the others keep the name they had. */
	@Test
	public void layoutsOfAnyScriptKeepTheirFile() {
		Assert.assertNotEquals(Store.id("Русская"), Store.id("Ελληνικά"));
		Assert.assertEquals("own-bepo-ete-2", Store.id("Bépo été 2"));
		for (String s : new String[] { "Русская", "日本 (かな)" })
			Assert.assertTrue(Store.id(s), Store.id(s).matches("own-[a-z0-9-]*"));
	}

	/** The picture behind the keys stays light, however tall it is. */
	@Test
	public void tallBackgroundsStayLight() throws Exception {
		android.graphics.Bitmap b = android.graphics.Bitmap.createBitmap(
			1080,
			26000,
			android.graphics.Bitmap.Config.ARGB_8888
		);
		try (FileOutputStream o = new FileOutputStream(Fond.file(t.k))) {
			b.compress(android.graphics.Bitmap.CompressFormat.PNG, 100, o);
		}
		b.recycle();
		Store.prefs(t.k).edit().putString("back", "image").putLong("backAt", 5).commit();
		Fond f = new Fond(t.k);
		f.refresh(Palette.of(f.getContext()));
		android.graphics.Bitmap shown = (android.graphics.Bitmap) get(f, Fond.class, "still");
		Assert.assertTrue(shown.getByteCount() + " bytes", shown.getByteCount() <= 4 * 12000000);
	}

	/** The words typed on a physical keyboard are saved too, although no key is on screen. */
	@Test
	public void physicalWordsAreSaved() throws Exception {
		field(TEXT, 0);
		for (int i = 0; i < 2; i++) t.k.value("zibeline ");
		t.k.onFinishInput();
		Assert.assertTrue(new Learned(t.k).owns("zibeline"));
	}

	/** A field of digits takes them as they are typed, Enter included. */
	@Test
	public void digitsStartNoHotstring() throws Exception {
		Store.prefs(t.k).edit().putString("mine", "06 = 06 11 22 33 44\n").commit();
		ShadowLooper.idleMainLooper();
		field(InputType.TYPE_CLASS_PHONE, 0);
		write("");
		t.k.value("06");
		t.k.enter();
		t.eq("06");
	}

	// ----- The manifest -----

	private static String manifest() throws IOException {
		return Store.text(new File("out/AndroidManifest.xml"));
	}

	/** No file follows to a cloud or to another phone, by either of the two ways Android has. */
	@Test
	public void nothingFollowsToAnotherPhone() throws Exception {
		Assert.assertTrue(manifest().contains("android:dataExtractionRules=\"@xml/transfer\""));
		android.content.res.XmlResourceParser x = t.k.getResources().getXml(R.xml.transfer);
		Map<String, Set<String>> left = new HashMap<String, Set<String>>();
		String way = "";
		for (int e = x.next(); e != android.content.res.XmlResourceParser.END_DOCUMENT; e = x.next()) {
			if (e != android.content.res.XmlResourceParser.START_TAG) continue;
			if (x.getName().equals("exclude")) {
				Assert.assertEquals(".", x.getAttributeValue(null, "path"));
				left.get(way).add(x.getAttributeValue(null, "domain"));
			} else left.put((way = x.getName()), new HashSet<String>());
		}
		for (String w : new String[] { "cloud-backup", "device-transfer" })
			Assert.assertEquals(
				new HashSet<String>(Arrays.asList("root", "file", "database", "sharedpref", "external")),
				left.get(w)
			);
	}

	/** The access to some photos is named beside the full one, so that Android never gives one for the other. */
	@Test
	public void somePhotosAreNotAllPhotos() throws Exception {
		String[] asked = Captures.asked();
		Assert.assertEquals(Captures.PERMISSION, asked[0]);
		Assert.assertEquals(2, asked.length);
		for (String p : asked) Assert.assertTrue(p, manifest().contains("\"" + p + "\""));
		Store.prefs(t.k).edit().putBoolean("captures", true).commit();
		Shadows.shadowOf(RuntimeEnvironment.getApplication()).grantPermissions(asked[1]);
		Assert.assertFalse(Captures.allowed(t.k));
	}

	/** Android 16 lets the keyboard reach under its own bar: the last row stays above it. */
	@Test
	public void theLastRowStaysAboveTheBar() {
		int keys = t.v.getHeight(),
			all = t.fr.getHeight();
		t.fr.dispatchApplyWindowInsets(
			new WindowInsets.Builder()
				.setInsets(WindowInsets.Type.navigationBars(), android.graphics.Insets.of(0, 0, 0, 144))
				.setInsetsIgnoringVisibility(WindowInsets.Type.navigationBars(), android.graphics.Insets.of(0, 0, 0, 144))
				.build()
		);
		t.lay();
		Assert.assertEquals(keys, t.v.getHeight());
		Assert.assertEquals(all + 144, t.fr.getHeight());
		Assert.assertEquals(t.fr.getHeight() - 144, t.v.getBottom());
	}

	/** Back returns from a page of the settings to their menu, and from the menu leaves them. */
	@Test
	public void backReturnsToTheMenu() throws Exception {
		Reglages a = Robolectric.buildActivity(Reglages.class).setup().get();
		for (int page : new int[] { Reglages.TYPING, Reglages.MENU }) {
			a.show(page);
			Object back = get(a, Reglages.class, "back");
			boolean taken = (Boolean) get(back, back.getClass(), "taken");
			Assert.assertEquals(page != Reglages.MENU, taken);
			if (taken) ((android.window.OnBackInvokedCallback) back).onBackInvoked();
			Assert.assertEquals(Reglages.MENU, get(a, Reglages.class, "page"));
		}
		Assert.assertTrue(manifest().contains("android:enableOnBackInvokedCallback=\"true\""));
	}
}
