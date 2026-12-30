package keyboard;

import android.content.Context;
import android.content.SharedPreferences;
import android.graphics.Bitmap;
import android.os.Bundle;
import android.speech.SpeechRecognizer;
import android.speech.tts.TextToSpeech;
import android.text.InputType;
import android.text.Selection;
import android.view.View;
import android.view.inputmethod.InlineSuggestion;
import android.view.inputmethod.InlineSuggestionsResponse;
import android.widget.inline.InlineContentView;
import ergopti.dictionary.KeySearch;
import java.util.*;
import java.util.concurrent.Executor;
import java.util.function.Consumer;
import org.junit.*;
import org.robolectric.annotation.*;
import org.robolectric.util.ReflectionHelpers;
import org.robolectric.util.ReflectionHelpers.ClassParameter;

/** What helps to write, where it is refused, late, or answers less than expected. */
@Config(qualifiers = "w390dp-h860dp-notnight-480dpi", shadows = AidsLimitsTest.Answer.class)
public class AidsLimitsTest extends Bench {

	private final Context c = org.robolectric.RuntimeEnvironment.getApplication();

	private SharedPreferences prefs() {
		return Store.prefs(c);
	}

	// ----- What fills a field -----

	/** What a password manager answers with, whose drawing comes from another process. */
	@Implements(InlineSuggestion.class)
	public static class Answer {

		static final List<Consumer<InlineContentView>> asked = new ArrayList<>();

		@Implementation
		protected void inflate(Context c, android.util.Size s, Executor e, Consumer<InlineContentView> then) {
			asked.add(then);
		}
	}

	private static InlineSuggestionsResponse answers(int n) {
		List<InlineSuggestion> l = new ArrayList<>();
		for (int i = 0; i < n; i++) l.add(org.robolectric.shadow.api.Shadow.newInstanceOf(InlineSuggestion.class));
		return ReflectionHelpers.callConstructor(InlineSuggestionsResponse.class, ClassParameter.from(List.class, l));
	}

	private InlineContentView drawn() {
		return ReflectionHelpers.callConstructor(InlineContentView.class, ClassParameter.from(Context.class, k));
	}

	/** Three at most, over the bar, and only for the field that asked. */
	@Test
	public void whatAManagerOffers() throws Exception {
		start(1170);
		Answer.asked.clear();
		int alone = fr.getChildCount();
		Assert.assertFalse("nothing was asked", k.onInlineSuggestionsResponse(answers(1)));
		Assert.assertNotNull(k.onCreateInlineSuggestionsRequest(new Bundle()));
		Assert.assertNotNull(k.onCreateInlineSuggestionsRequest(new Bundle()));
		Assert.assertFalse(k.onInlineSuggestionsResponse(answers(0)));
		Assert.assertTrue(k.onInlineSuggestionsResponse(answers(5)));
		Assert.assertEquals(3, Answer.asked.size());
		// One that could not be drawn.
		Answer.asked.get(0).accept(null);
		Assert.assertEquals(alone, fr.getChildCount());
		Answer.asked.get(1).accept(drawn());
		Assert.assertEquals(alone + 1, fr.getChildCount());
		// The field was left: what comes for it is late.
		k.onFinishInputView(false);
		Assert.assertEquals(alone, fr.getChildCount());
		Answer.asked.get(2).accept(drawn());
		Assert.assertEquals(alone, fr.getChildCount());
		Autofills a = new Autofills(k);
		Assert.assertNull("no room", a.ask(v.colors, 10));
		// The keyboard was made anew, and its row with it.
		a.add(new View(k), fr, v);
		fr.removeViewAt(fr.getChildCount() - 1);
		a.clear();
		Assert.assertEquals(alone, fr.getChildCount());
	}

	// ----- The keys of several letters -----

	private static final class Field implements Guess.Host {

		String text = "";
		KeySearch search;
		List<KeySearch.Found> found = new ArrayList<>();

		public String before() {
			return text;
		}

		public KeySearch search() {
			return search;
		}

		public List<KeySearch.Found> found(String before, int count) {
			return found;
		}

		public void write(int remove, String t) {
			text = text.substring(0, text.length() - remove) + t;
		}
	}

	private static final String ABC = "\u0002abc",
		DEF = "\u0002def";

	private static KeySearch.Found found(String text, boolean whole) {
		return ReflectionHelpers.callConstructor(
			KeySearch.Found.class,
			ClassParameter.from(String.class, text),
			ClassParameter.from(boolean.class, whole),
			ClassParameter.from(int.class, 1)
		);
	}

	private static KeySearch words() throws Exception {
		return new KeySearch(
			Tiny.letters(),
			Tiny.rules(),
			Collections.singletonList(Tiny.french()),
			new ergopti.dictionary.UserWords(Tiny.letters(), Tiny.rules())
		);
	}

	/** Without words, as in a password, the same key goes through its letters. */
	@Test
	public void theLettersOfAKeyOneByOne() {
		Field f = new Field();
		Guess g = new Guess(f);
		Assert.assertFalse(Guess.is(null));
		Assert.assertFalse(Guess.is("\u0002"));
		Assert.assertFalse(Guess.is("ab"));
		Assert.assertTrue(Guess.is(ABC));
		Assert.assertTrue(g.takes(ABC, 1000));
		Assert.assertTrue(g.takes(ABC, 1100));
		Assert.assertEquals("b", f.text);
		Assert.assertTrue(g.takes(ABC, 5000));
		Assert.assertEquals("ba", f.text);
		Assert.assertTrue(g.takes(DEF, 5100));
		Assert.assertEquals("bad", f.text);
		Assert.assertFalse(g.takes("x", 5200));
		Assert.assertFalse(g.back());
	}

	/** Once a word is guessed, a letter told for certain joins it; a sign or a digit does not. */
	@Test
	public void aLetterWithinAGuessedWord() throws Exception {
		Field f = new Field();
		f.search = words();
		Guess g = new Guess(f);
		Assert.assertFalse("no word is begun", g.takes("x", 0));
		Assert.assertTrue(g.takes(ABC, 0));
		Assert.assertEquals("a", f.text);
		Assert.assertTrue(g.live());
		Assert.assertFalse(g.takes("1", 0));
		Assert.assertFalse(g.takes("xy", 0));
		Assert.assertFalse(g.takes(".", 0));
		Assert.assertTrue(g.takes("x", 0));
		Assert.assertEquals("ax", f.text);
		// The field became private meanwhile, or the words were read again: these keys are of no use there.
		KeySearch was = f.search;
		f.search = null;
		Assert.assertFalse(g.takes("x", 0));
		Assert.assertFalse(g.back());
		f.search = words();
		Assert.assertFalse(g.back());
		f.search = was;
		Assert.assertTrue(g.back());
		Assert.assertEquals("a", f.text);
		// The same letters at the end of a longer word are not those of the keys.
		f.text = "la";
		Assert.assertFalse(g.live());
		f.text = "l’a";
		Assert.assertTrue(g.live());
		f.text = "b";
		Assert.assertFalse(g.live());
	}

	/** A longer word shows as many letters as there were keys, whatever they are written with. */
	@Test
	public void theBeginningOfALongerWord() throws Exception {
		Field f = new Field();
		f.search = words();
		f.found.add(found("l’abri", false));
		Guess g = new Guess(f);
		g.takes("\u0002LMN", 0);
		g.takes(ABC, 0);
		Assert.assertEquals("L’a", f.text);
		Assert.assertEquals("[L’abri]", g.words().toString());
		f.found.set(0, found("œ", false));
		g.takes(DEF, 0);
		Assert.assertEquals("one letter for two keys", "Œ", f.text);
		f.text = "";
		Assert.assertEquals("[]", g.words().toString());
	}

	// ----- The selected text -----

	private void selects(String text) {
		k.f.e.clear();
		k.f.e.append(text);
		Selection.setSelection(k.f.e, 0, text.length());
		k.onUpdateSelection(0, 0, 0, text.length(), -1, -1);
	}

	@Test
	public void whatIsDoneToASelection() {
		Assert.assertEquals("oui", Selected.quoted("«\u00a0oui\u00a0»"));
		Assert.assertEquals("«\u00a0«\u00a0»", Selected.quoted("«"));
		Assert.assertEquals("«\u00a0« oui\u00a0»", Selected.quoted("« oui"));
		Assert.assertEquals("«\u00a0oui »\u00a0»", Selected.quoted("oui »"));
		Assert.assertEquals(" «\u00a0oui\u00a0» ", Selected.quoted(" oui "));
		Assert.assertEquals("Oui", Selected.turned("oui"));
		Assert.assertEquals("OUI", Selected.turned("Oui"));
		Assert.assertEquals("oui", Selected.turned("OUI"));
		Assert.assertEquals("oui non", Selected.turned("oUi non"));
		Assert.assertEquals("12", Selected.turned("12"));
	}

	@Test
	public void aHotstringOfTheSelection() throws Exception {
		start(1170);
		ready();
		Selected s = (Selected) f(k, "selected");
		Assert.assertFalse(s.making());
		Assert.assertFalse("nothing is selected", s.make());
		selects("   ");
		Assert.assertFalse("spaces alone", s.make());
		selects(new String(new char[6000]).replace('\0', 'a'));
		Assert.assertFalse("a whole page", s.make());
		prefs().edit().putBoolean(Selected.ON, false).commit();
		selects("bonne journée");
		Assert.assertFalse("turned off", s.make());
		Assert.assertFalse(s.offer(new ArrayList<Tip>()));
		prefs().edit().putBoolean(Selected.ON, true).putString("mine", "bj★ = ancien\nqs★ = qui sait\nno line\n").commit();
		Assert.assertTrue(s.make());
		Assert.assertTrue(s.making());
		Assert.assertTrue(bar(), bar().contains("Abréviation à taper…"));
		s.save();
		Assert.assertTrue("nothing typed yet", s.making());
		k.value("b");
		k.value("=");
		Assert.assertTrue(bar(), bar().contains("Sans le signe ="));
		s.save();
		Assert.assertTrue("this sign parts the two", s.making());
		k.back();
		k.value("j");
		Assert.assertTrue(bar(), bar().contains("bj★ → bonne journée"));
		s.save();
		Assert.assertFalse(s.making());
		Assert.assertEquals("qs★ = qui sait\nbj★ = bonne journée\n", Store.mine(k));
		// Another page took the keys: they are not taken from it.
		selects("autre");
		Assert.assertTrue(s.make());
		PageInput other = new PageInput(k.keys(), () -> {});
		k.aside(other);
		Assert.assertFalse(s.making());
		s.stop();
		Assert.assertTrue(k.writes(other));
		k.aside(null);
	}

	/** The application goes, or tells nothing of its text: what was asked changes what it can. */
	@Test
	public void aSelectionThatGoes() throws Exception {
		start(1170);
		ready();
		Selected s = (Selected) f(k, "selected");
		List<Tip> l = new ArrayList<>();
		selects("oui");
		Assert.assertTrue(s.offer(l));
		Tip capital = null;
		for (Tip t : l) if (t.label.equals("Abc")) capital = t;
		Fake f = k.f;
		k.f = null;
		capital.run();
		Assert.assertFalse(s.offer(new ArrayList<Tip>()));
		k.f = f;
		eq("oui");
		f.mute = false;
		Fake silent = new Fake(v) {
			@Override
			public android.view.inputmethod.ExtractedText getExtractedText(
				android.view.inputmethod.ExtractedTextRequest r,
				int flags
			) {
				return null;
			}
		};
		k.f = silent;
		selects("oui");
		capital.run();
		eq("Oui");
		Assert.assertEquals("nothing says where it was", 3, Selection.getSelectionStart(k.f.e));
	}

	// ----- Reading aloud and dictation -----

	@Test
	public void aTextIsReadInPieces() {
		Assert.assertEquals(3, Lecture.cut("abc", 0, 5));
		Assert.assertEquals(4, Lecture.cut("abc defgh", 0, 5));
		Assert.assertEquals("a word longer than a piece", 5, Lecture.cut("abcdefgh", 0, 5));
		Assert.assertEquals("no emoji is cut", 4, Lecture.cut("abcd😀fgh", 0, 5));
		Assert.assertEquals(6, Lecture.cut("abcd😀fgh", 0, 6));
	}

	@Test
	public void anEngineThatIsReadyTooLate() {
		final List<String> said = new ArrayList<>();
		Lecture l = new Lecture(c, said::add);
		l.toggle("bonjour");
		l.hush();
		l.onInit(TextToSpeech.SUCCESS);
		Assert.assertEquals("what was asked is no longer wanted", "[]", said.toString());
		l.hush();
		l.stop();
		l.onInit(TextToSpeech.SUCCESS);
		Assert.assertEquals("stopped before it answered", 1, said.size());
	}

	/** What an engine tells besides words changes nothing, and what comes after the end is lost. */
	@Test
	public void whatAnEngineTells() {
		final List<String> heard = new ArrayList<>();
		org.robolectric.Shadows.shadowOf(org.robolectric.RuntimeEnvironment.getApplication()).grantPermissions(
			Dictee.PERMISSION
		);
		org.robolectric.shadows.ShadowSpeechRecognizer.setIsOnDeviceRecognitionAvailable(true);
		prefs().edit().putBoolean(Dictee.GOES_ON, false).commit();
		Dictee d = new Dictee(
			c,
			new Dictee.Host() {
				public void heard(String text, boolean end) {
					heard.add(text + (end ? "." : "…"));
				}

				public void said(String message) {
					heard.add("said " + message);
				}

				public void ask() {
					heard.add("ask");
				}

				public void fix(String message) {
					heard.add("fix");
				}
			}
		);
		d.onPartialResults(SpeechTest.said("trop tôt"));
		d.onResults(SpeechTest.said("trop tôt"));
		Assert.assertEquals("[]", heard.toString());
		d.toggle();
		org.robolectric.shadows.ShadowLooper.idleMainLooper();
		Assert.assertTrue(d.on());
		heard.clear();
		d.onReadyForSpeech(new Bundle());
		d.onBeginningOfSpeech();
		d.onRmsChanged(1);
		d.onBufferReceived(new byte[1]);
		d.onEndOfSpeech();
		d.onEvent(1, new Bundle());
		Assert.assertTrue(d.on());
		Assert.assertEquals("[]", heard.toString());
		d.onPartialResults(SpeechTest.said("bon"));
		d.onPartialResults(SpeechTest.said());
		Bundle none = new Bundle();
		none.putStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION, new ArrayList<String>());
		d.onPartialResults(none);
		Assert.assertEquals("[bon…, …, …]", heard.toString());
		d.stop();
	}

	/** Another language than the phone's own engine knows: Android's is asked, unless the user chose one. */
	@Test
	public void aLanguageAnEngineLacks() {
		final List<String> fixed = new ArrayList<>();
		start(1170);
		org.robolectric.Shadows.shadowOf(org.robolectric.RuntimeEnvironment.getApplication()).grantPermissions(
			Dictee.PERMISSION
		);
		org.robolectric.shadows.ShadowSpeechRecognizer.setIsOnDeviceRecognitionAvailable(false);
		SpeechTest.engine(k, "org.voice");
		prefs().edit().putString("dictation", "org.voice/org.voice.Ear").commit();
		k.voice();
		org.robolectric.shadows.ShadowLooper.idleMainLooper();
		SpeechTest.ear().triggerOnError(12);
		org.robolectric.shadows.ShadowLooper.idleMainLooper();
		Assert.assertTrue(bar(), bar().contains("Langue absente de ce moteur"));
	}

	// ----- The spell checker -----

	/** How many words of a text are mistakes, as an application asks it. */
	private static int underlined(String language, String text) {
		android.service.textservice.SpellCheckerService.Session x = org.robolectric.Robolectric.buildService(Speller.class)
			.create()
			.get()
			.createSession();
		Class<?> binder = ReflectionHelpers.loadClass(
			AidsLimitsTest.class.getClassLoader(),
			"android.service.textservice.SpellCheckerService$InternalISpellCheckerSession"
		);
		Object inside = ReflectionHelpers.newInstance(binder);
		ReflectionHelpers.setField(binder, inside, "mLocale", language);
		ReflectionHelpers.setField(
			android.service.textservice.SpellCheckerService.Session.class,
			x,
			"mInternalSession",
			inside
		);
		x.onCreate();
		android.view.textservice.SentenceSuggestionsInfo r = x.onGetSentenceSuggestionsMultiple(
			new android.view.textservice.TextInfo[] { new android.view.textservice.TextInfo(text, 1, 1) },
			5
		)[0];
		int n = 0;
		for (int i = 0; i < r.getSuggestionsCount(); i++) if (
			(r.getSuggestionsInfoAt(i).getSuggestionsAttributes() &
				android.view.textservice.SuggestionsInfo.RESULT_ATTR_LOOKS_LIKE_TYPO) !=
			0
		) n++;
		return n;
	}

	/** Words that are not those of the keyboard's languages, or not read in time, underline nothing. */
	@Test
	public void theWordsOfAnotherLanguageUnderlineNothing() throws Exception {
		start(1080);
		ready();
		words(c, "es");
		prefs()
			.edit()
			.putBoolean(Predictor.LANGUAGE + "es", true)
			.commit();
		final Predictor words = k.words();
		Assert.assertFalse(words.speaks("xx"));
		final Names names = (Names) ((Names.Reader) f(k, "named")).names();
		class Few implements Lexicon {

			private final Predictor p;

			Few(Predictor p) {
				this.p = p;
			}

			public Predictor words() {
				return p;
			}

			public Learned learned() {
				return k.learned();
			}

			public Names names() {
				return names;
			}
		}
		final Predictor unread = new Predictor(c);
		Few empty = new Few(unread);
		Speller.lives(empty);
		// The clock of a test stands still: the time the checker waits for has to pass by itself.
		Thread clock = new Thread(() -> {
			while (!Thread.interrupted()) {
				org.robolectric.shadows.ShadowSystemClock.advanceBy(java.time.Duration.ofSeconds(1));
				synchronized (unread) {
					unread.notifyAll();
				}
				Thread.yield();
			}
		});
		clock.start();
		Assert.assertEquals("not read in time", 0, underlined("fr", "Elle etait partie"));
		clock.interrupt();
		clock.join();
		Few other = new Few(words);
		Speller.lives(other);
		// The end of a keyboard that is no longer the one in use changes nothing.
		Speller.ends(empty);
		Assert.assertEquals(1, underlined("fr", "Elle etait partie"));
		Assert.assertEquals("a code", 0, underlined("fr", "le mot2pasze ici"));
		Assert.assertEquals(1, underlined("fr", "le pasze ici"));
		Assert.assertEquals(0, underlined("fr", "dans notess.txtt"));
		Assert.assertEquals("a word the user types often", 1, underlined("fr", "le zorgluque ici"));
		for (int i = 0; i < 3; i++) k.learned().typed("le zorgluque");
		Assert.assertEquals(0, underlined("fr", "le zorgluque ici"));
		for (int i = 0; i < 3; i++) k.learned().typed("le probleme");
		Assert.assertEquals("without its accent, it stays a mistake", 1, underlined("fr", "le probleme ici"));
		Speller.lives(null);
	}

	// ----- The pictures copied -----

	@Test
	public void theTypeOfAPicture() {
		Assert.assertEquals("image/gif", ClipPictures.mime("a.gif"));
		Assert.assertEquals("image/png", ClipPictures.mime("a"));
		java.io.File part = new java.io.File(c.getFilesDir(), "x.part");
		Assert.assertFalse("one a stopped keyboard left", ClipPictures.coming(part));
	}
}
