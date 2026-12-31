package keyboard;

import static org.junit.Assert.*;

import android.content.*;
import android.graphics.*;
import android.hardware.input.InputManager;
import android.net.Uri;
import android.os.*;
import android.text.Selection;
import android.view.*;
import android.view.textservice.*;
import java.io.File;
import java.util.*;
import java.util.concurrent.*;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.*;
import org.robolectric.util.ReflectionHelpers;
import org.robolectric.util.ReflectionHelpers.ClassParameter;

/** Corrections given back, pictures out of reach, lists that are empty: one short case for each. */
@Config(sdk = 34, qualifiers = "w390dp-h860dp-notnight-480dpi")
public class ShortEdgesTest extends Bench {

	private static ClassParameter<?> s(String x) {
		return ClassParameter.from(String.class, x);
	}

	private <T> T call(Object on, String name, ClassParameter<?>... with) {
		return ReflectionHelpers.callInstanceMethod(on, name, with);
	}

	private <T> T call(String name, ClassParameter<?>... with) {
		return ReflectionHelpers.callInstanceMethod(Clavier.class, k, name, with);
	}

	private Object of(String name) {
		return ReflectionHelpers.getField(k, name);
	}

	private void open() throws Exception {
		start(1080);
		ready();
	}

	private void text(String t) {
		k.f.e.clear();
		k.f.e.append(t);
		Selection.setSelection(k.f.e, t.length());
		call("changing");
	}

	private static Object part(String stood, String typed, String good) {
		return ReflectionHelpers.callConstructor(load("Part"), s(""), s(stood), s(typed), s(good));
	}

	private static Class<?> load(String name) {
		return ReflectionHelpers.loadClass(ShortEdgesTest.class.getClassLoader(), "keyboard.Clavier$" + name);
	}

	// ----- Corrections -----

	/** A correction given back: each of its words is left as typed; the last one is told as it stood, unless it holds no letter. */
	@Test
	public void aCorrectionOfSeveralWords() throws Exception {
		open();
		String[][] cases = {
			{ "abcc", "true" },
			{ "12?", "false" },
		};
		for (String[] x : cases) {
			((Collection<?>) of("refused")).clear();
			Object m = ReflectionHelpers.callConstructor(load("Mend"));
			LinkedList<Object> parts = ReflectionHelpers.getField(m, "parts");
			parts.add(part("aa", "aa", "aa"));
			parts.add(part("zorble", "zorble", "zorblé"));
			parts.add(part(x[0], x[0], "bon"));
			call("refuse", new ClassParameter<>((Class<Object>) load("Mend"), m));
			Set<String> no = ReflectionHelpers.getField(k, "refused");
			assertTrue(no.toString(), no.contains("zorble"));
			assertFalse("it changed nothing", no.contains("aa"));
			assertTrue(no.toString(), no.contains(x[0]));
		}
	}

	/** A better word that the user sent away is not put back by the sign after it, nor by the word after it. */
	@Test
	public void aWordSentAway() throws Exception {
		open();
		// The lists of mistakes are rules of their own: only the words are judged here.
		ReflectionHelpers.setField(k, "hotstrings", Store.none());
		for (boolean away : new boolean[] { false, true }) {
			Learned l = call("learned");
			if (away) for (String w : new String[] { "était", "très", "déjà", "problème", "mange", "as", "manges", "voilà" })
				l.ban(w);
			for (String t : new String[] { "il etait", "un probleme", "tu mange", "deja" }) {
				((Collection<?>) of("refused")).clear();
				((Collection<?>) of("ended")).clear();
				for (String sign : new String[] { ",", ".", " " }) {
					text("");
					for (char c : t.toCharArray()) k.value("" + c);
					k.value(sign);
					for (char c : "bien ".toCharArray()) k.value("" + c);
					String now = k.f.e.toString();
					if (away) assertTrue(now, now.toLowerCase().startsWith(t));
				}
			}
		}
	}

	/** A list of mistakes that only adds the accents gives way to what the words around tell. */
	@Test
	public void theAccentsOfAList() throws Exception {
		open();
		int changed = 0;
		for (String t : new String[] {
			"il est tres",
			"on a deja",
			"ca",
			"a cote",
			"il a mange",
			"elle etait",
			"le probleme",
			"meme",
			"apres",
			"la ou",
		}) {
			((Collection<?>) of("refused")).clear();
			((Collection<?>) of("ended")).clear();
			text("");
			for (char c : (t + " ").toCharArray()) k.value("" + c);
			String now = k.f.e.toString();
			assertEquals(Words.fold(t), Words.fold(now.trim()));
			if (!now.equals(t + " ")) changed++;
		}
		assertTrue("" + changed, changed > 4);
	}

	private void typed(String t) {
		((Collection<?>) of("refused")).clear();
		((Collection<?>) of("ended")).clear();
		text("");
		for (char c : t.toCharArray()) k.value("" + c);
	}

	/** A finger that missed a letter for the sign beside it: « ;e suis » is « Je suis », unless « je » was sent away. */
	@Test
	public void aSignForALetter() throws Exception {
		open();
		int changed = 0;
		for (int turn = 0; turn < 2; turn++) for (String t : new String[] {
			";e suis ",
			"il ;ange ",
			"je l’ai;e ",
			"bon;our ",
		}) {
			typed(t);
			String now = k.f.e.toString();
			if (turn == 0 && !now.equals(t)) {
				changed++;
				for (String w : now.trim().split(" ")) k.learned().ban(w);
			} else if (turn == 1) assertEquals("sent away", t, now);
		}
		assertTrue("" + changed, changed > 0);
	}

	/** A word already refused as typed is not judged again for the words around it. */
	@Test
	public void refusedAsTyped() throws Exception {
		open();
		for (boolean no : new boolean[] { false, true }) {
			typed("un probleme ");
			String was = k.f.e.toString();
			assertEquals("un problème ", was);
			List<Object> ended = ReflectionHelpers.getField(k, "ended");
			assertFalse(ended.isEmpty());
			if (no) for (Object x : ended)
				if (!ReflectionHelpers.getField(x, "typed").equals(ReflectionHelpers.getField(x, "good"))) ReflectionHelpers.<
					Set<String>
				>getField(k, "refused").add(ReflectionHelpers.getField(x, "typed"));
			for (char c : "bien ".toCharArray()) k.value("" + c);
			if (no) assertEquals(was + "bien ", k.f.e.toString());
		}
	}

	/** A list of mistakes is surer than a guess when both have an idea. */
	@Test
	public void aListIsSurerThanAGuess() throws Exception {
		open();
		int surer = 0,
			alone = 0,
			accents = 0,
			context = 0;
		java.util.Map<String, String> came = ReflectionHelpers.callStaticMethod(
			Store.class,
			"came",
			org.robolectric.util.ReflectionHelpers.ClassParameter.from(android.content.Context.class, k)
		);
		for (String list : new String[] {
			came.get("french_autocorrection"),
			Store.asset(k, "hotstrings/autocorrection.tsv"),
		})
			for (String line : list.split("\n")) {
				String[] x = line.split("\t");
				if (x.length < 2 || !x[0].matches("\\p{Ll}{5,}") || !x[1].matches("\\p{Ll}+")) continue;
				boolean accent = Words.fold(x[0]).equals(Words.fold(x[1]));
				if (accent && accents > 60) continue;
				String guess = ReflectionHelpers.<Predictor>getField(k, "words").correct("le " + x[0], Predictor.OPEN);
				typed("le " + x[0] + " ");
				String now = k.f.e.toString();
				if (accent) {
					accents++;
					assertNotEquals("the mistake of the list never stands", "le " + x[0] + " ", now);
					if (!now.equals("le " + x[1] + " ")) context++;
					continue;
				}
				assertEquals("le " + x[1] + " ", now);
				// A sign ends the word as a space does.
				typed("le " + x[0] + ",");
				assertEquals("le " + x[1] + ",", k.f.e.toString().trim());
				if (guess == null) alone++;
				else surer++;
			}
		assertTrue(surer + " " + alone + " " + context, surer > 0 && alone > 0 && context > 0);
	}

	/** Where both the English list and the words have an idea of a mistake, the list writes it. */
	@Test
	public void theEnglishListIsSurer() throws Exception {
		open();
		Store.prefs(k).edit().putBoolean("family_english_autocorrection", true).commit();
		ShadowLooper.idleMainLooper();
		settle();
		for (String[] x : new String[][] {
			{ "accomodate", "accommodate" },
			{ "accout", "account" },
			{ "accidentaly", "accidentally" },
		}) {
			typed("we saw the " + x[0] + " ");
			assertEquals("we saw the " + x[1] + " ", k.f.e.toString());
		}
	}

	/** The words of the keyboard may be those of another language than the text: it is left alone. */
	@Test
	public void theSpellCheckerInAnotherLanguage() throws Exception {
		open();
		assertTrue(k.words().speaks("fr"));
		assertFalse(k.words().speaks("de"));
		Speller sp = Robolectric.buildService(Speller.class).create().get();
		File own = new File(sp.getFilesDir(), Languages.stored(sp, "fr").getName().replace("fr", "de"));
		assertTrue(own.createNewFile() || own.exists());
		Speller.lives(k);
		for (String language : new String[] { "fr", "de" }) {
			android.service.textservice.SpellCheckerService.Session x = sp.createSession();
			ReflectionHelpers.setField(x, "language", language);
			Store.prefs(sp)
				.edit()
				.putBoolean(Predictor.LANGUAGE + "de", true)
				.commit();
			assertEquals(language, language.equals("fr"), ReflectionHelpers.callInstanceMethod(x, "ready") != null);
		}
	}

	/** Enter on the keys of several letters: a word of theirs is already chosen, one typed otherwise is corrected as usual. */
	@Test
	public void enterOnTheBigKeys() throws Exception {
		open();
		Store.prefs(k).edit().putString("layout", "board-nine").commit();
		ShadowLooper.idleMainLooper();
		assertEquals(true, call("guessing"));
		Guess g = (Guess) of("guess");
		text("il y a un probleme");
		assertFalse(g.live());
		call("ends", ClassParameter.from(boolean.class, false));
		assertEquals("il y a un problème", k.f.e.toString());
		text("");
		String group = null;
		for (String[] row : ((Layout) of("layout")).rows.values()) if (group == null && Guess.is(row[0])) group = row[0];
		k.value(group);
		assertTrue(g.live());
		String was = k.f.e.toString();
		call("ends", ClassParameter.from(boolean.class, false));
		assertEquals("left as it was chosen", was, k.f.e.toString());
	}

	// ----- Pictures -----

	/** An application that refuses even to say what it shares: nothing is kept, sealed or not. */
	@Test
	public void aPictureOutOfReach() throws Exception {
		open();
		final int[] asked = new int[2];
		ShadowContentResolver.registerProviderInternal(
			"shut",
			new ContentProvider() {
				public boolean onCreate() {
					return true;
				}

				public android.database.Cursor query(Uri u, String[] a, String b, String[] c, String d) {
					return null;
				}

				public String getType(Uri u) {
					asked[0]++;
					throw new SecurityException("shut");
				}

				public Uri insert(Uri u, ContentValues v) {
					return null;
				}

				public int delete(Uri u, String a, String[] b) {
					return 0;
				}

				public int update(Uri u, ContentValues v, String a, String[] b) {
					return 0;
				}
			}
		);
		ClipPictures p = ReflectionHelpers.getField(of("clips"), "copied");
		for (String how : new String[] { "keep", "seal" })
			for (java.lang.reflect.Method m : ClipPictures.class.getDeclaredMethods()) {
				if (!m.getName().equals(how) || m.getParameterTypes()[0] != Uri.class) continue;
				m.setAccessible(true);
				m.invoke(
					p,
					Uri.parse("content://shut/1"),
					false,
					new Clips.Clip(),
					5L,
					new ArrayList<Clips.Clip>(),
					(ClipPictures.Done) (a, b, c) -> asked[1]++
				);
			}
		ShadowLooper.idleMainLooper();
		assertArrayEquals(new int[] { 2, 0 }, asked);
	}

	/** A picture not there any more asks nothing of the threads that are gone; a tap on the state of an empty page does nothing. */
	@Test
	public void theGifsThatAreGone() throws Exception {
		open();
		Gifs g = new Gifs(k, k, v.colors, 1080, "");
		settle();
		((View) ReflectionHelpers.getField(g, "state")).performClick();
		((List<?>) ReflectionHelpers.getField(g, "items")).clear();
		ReflectionHelpers.setField(g, "waiting", false);
		String said = ((android.widget.TextView) ReflectionHelpers.getField(g, "state")).getText().toString();
		((View) ReflectionHelpers.getField(g, "state")).performClick();
		assertEquals(said, ((android.widget.TextView) ReflectionHelpers.getField(g, "state")).getText().toString());
		ExecutorService work = ReflectionHelpers.getField(g, "work");
		work.shutdownNow();
		call(
			g,
			"change",
			new ClassParameter<>(
				(Class<Object>) ReflectionHelpers.loadClass(getClass().getClassLoader(), "keyboard.Gifs$Change"),
				null
			)
		);
		assertTrue(work.isShutdown());
	}

	/** Cutting out a subject: the corners belong to two sides of the picture and are emptied once. */
	@Test
	public void theCornersOfAPicture() {
		int w = 40;
		for (int spot : new int[] { 0, 5, w - 1 }) {
			int[] p = new int[w * w];
			Arrays.fill(p, 0xffffffff);
			for (int y = 10; y < 30; y++) for (int x = 10; x < 30; x++) p[y * w + x] = 0xff800000;
			p[spot] = 0xff0000ff;
			assertEquals(
				true,
				ReflectionHelpers.callStaticMethod(
					Sticker.class,
					"cut",
					ClassParameter.from(int[].class, p),
					ClassParameter.from(int.class, w),
					ClassParameter.from(int.class, w)
				)
			);
			assertEquals("the background is gone", 0, p[w + 1] >>> 24);
			assertEquals("the subject stays", 0xff, p[20 * w + 20] >>> 24);
			assertEquals("a spot of the border is no background", 0xff, p[spot] >>> 24);
		}
	}

	// ----- Keyboards, voice, spelling -----

	/** The keyboard of the phone itself is no keyboard to remember; one that was plugged in is. */
	@Test
	public void theKeyboardsToRemember() throws Exception {
		open();
		InputManager m = (InputManager) k.getSystemService(Context.INPUT_SERVICE);
		String[] of = { null, "abc", "abc" };
		for (int i = 0; i < of.length; i++) {
			InputDevice.Builder b = new InputDevice.Builder()
				.setId(40 + i)
				.setName("n" + i)
				.setSources(InputDevice.SOURCE_KEYBOARD);
			if (of[i] != null) b.setDescriptor(of[i]);
			else b.setDescriptor(null);
			if (i == 1) b.setId(-1);
			InputDevice d = b.build();
			Shadows.shadowOf(m).addInputDevice(d);
			assertEquals("" + i, i == 2 ? "abc" : "", Keyboards.id(d.getId()));
		}
	}

	/** Android tells how the voice of the phone is only from Android 13 on. */
	@Test
	@Config(sdk = 26)
	public void theVoiceOnAndroid8() throws Exception {
		open();
		Reglages a = Robolectric.buildActivity(Reglages.class).setup().get();
		android.widget.LinearLayout into = new android.widget.LinearLayout(a);
		Ui ui = new Ui(a);
		ui.begin(into);
		for (java.lang.reflect.Method m : Offline.class.getDeclaredMethods())
			if (m.getParameterCount() == 2 && m.getParameterTypes()[1] == Ui.class) {
				m.setAccessible(true);
				m.invoke(null, a, ui);
			}
		assertTrue(Options.words(into), Options.words(into).contains(Offline.NAME));
	}

	private static Object judge(Lexicon x, String text, int most) {
		return ReflectionHelpers.callStaticMethod(
			Speller.class,
			"judge",
			ClassParameter.from(Lexicon.class, x),
			s(text),
			ClassParameter.from(int.class, text.length()),
			ClassParameter.from(int.class, most)
		);
	}

	/** The spell checker: a word of the user is right, unless it lacks an accent; the others never offer the word itself, twice, nor one sent away. */
	@Test
	public void theSpellCheckerAtItsEdges() throws Exception {
		open();
		Learned l = k.learned();
		for (String w : new String[] { "zorglub", "zorble", "zorblé", "probleme" }) l.add(w, 30);
		k.names().add("Zoubida");
		assertEquals(0, ((SuggestionsInfo) judge(k, "Zoubida", 5)).getSuggestionsCount());
		int offered = 0;
		for (String w : new String[] {
			"zorglub",
			"zorble",
			"probleme",
			"bonjoru",
			"maisno",
			"etait",
			"ordinatuer",
			"tabel",
			"Bonjoru",
			"chein",
		})
			for (int turn = 0; turn < 8; turn++) {
				SuggestionsInfo one = (SuggestionsInfo) judge(k, w, 1 + (turn % 5));
				if (one == null) continue;
				Set<String> all = new HashSet<>();
				String first = null;
				for (int i = 0; i < one.getSuggestionsCount(); i++) {
					String said = one.getSuggestionAt(i);
					if (first == null) first = said;
					assertNotEquals("never the word itself", w, said);
					assertTrue("never twice " + said, all.add(said));
					assertTrue(said, l.offers(said));
					offered++;
				}
				if (first != null) l.ban(first);
				if (w.equals("zorglub")) assertEquals(0, one.getSuggestionsCount());
			}
		assertTrue("" + offered, offered > 5);
	}

	// ----- The settings -----

	/** What a page of the settings asked Android for comes back to the page that asked, and to no other. */
	@Test
	public void whoAskedAndroid() throws Exception {
		open();
		Reglages a = Robolectric.buildActivity(Reglages.class).setup().get();
		Uri u = Uri.parse("content://files/1");
		for (int request : new int[] { BackupPage.SAVE, 999 }) {
			java.io.ByteArrayOutputStream out = new java.io.ByteArrayOutputStream();
			Shadows.shadowOf(a.getContentResolver()).registerOutputStream(u, out);
			ReflectionHelpers.callInstanceMethod(
				a,
				"onActivityResult",
				ClassParameter.from(int.class, request),
				ClassParameter.from(int.class, -1),
				ClassParameter.from(Intent.class, new Intent().setData(u))
			);
			assertEquals("" + request, request == BackupPage.SAVE, out.size() > 0);
		}
	}

	/** The board read by a scan has no gesture to teach. */
	@Test
	public void theBoardWithoutGestures() throws Exception {
		open();
		for (String id : new String[] { "board-scan", "board-wheel" }) {
			Store.prefs(k).edit().putString("layout", id).commit();
			Reglages a = Robolectric.buildActivity(Reglages.class).setup().get();
			a.show(Reglages.LAYOUTS);
			assertEquals(
				id,
				id.equals("board-wheel"),
				Options.words(a.getWindow().getDecorView()).contains("Apprendre les gestes")
			);
		}
	}

	/** Every layout filtered by what it writes well: French, English, or both. */
	@Test
	public void theLayoutsForTwoLanguages() throws Exception {
		open();
		Map<Integer, Integer> counts = new TreeMap<>();
		for (int filter = 0; filter < 9; filter++) {
			Store.prefs(k).edit().putInt("pickFilter", filter).commit();
			Chooser c = new Chooser(k, k, v.colors, 1080, true);
			counts.put(filter, c.listed().size());
		}
		assertTrue(counts.toString(), new HashSet<>(counts.values()).size() > 3);
	}
}
