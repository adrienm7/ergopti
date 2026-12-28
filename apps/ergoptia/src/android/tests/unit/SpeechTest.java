package keyboard;

import android.content.*;
import android.content.pm.*;
import android.os.*;
import android.speech.*;
import android.speech.tts.*;
import android.text.*;
import java.util.*;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.annotation.*;
import org.robolectric.shadow.api.Shadow;
import org.robolectric.shadows.*;

/** Dictation and reading aloud: every engine, every refusal and every error. */
public class SpeechTest extends Bench {

	void open() {
		start(1170);
		Shadows.shadowOf(RuntimeEnvironment.getApplication()).grantPermissions(Dictee.PERMISSION);
		Store.prefs(k)
			.edit()
			.putBoolean("caps", false)
			// One sentence at a time here; DictationTest goes on after a pause.
			.putBoolean(Dictee.GOES_ON, false)
			.putBoolean("words_fr", false)
			.putBoolean("words_en", false)
			.commit();
		ShadowLooper.idleMainLooper();
		v.shift = 0;
	}

	/** An application that listens, as Android lists it. */
	static void engine(Context c, String pack) {
		ComponentName n = new ComponentName(pack, pack + ".Ear");
		ShadowPackageManager m = Shadows.shadowOf(c.getPackageManager());
		m.addServiceIfNotPresent(n);
		m.addIntentFilterForService(n, new IntentFilter(RecognitionService.SERVICE_INTERFACE));
	}

	static ShadowSpeechRecognizer ear() {
		return Shadow.extract(ShadowSpeechRecognizer.getLatestSpeechRecognizer());
	}

	static Bundle said(String... texts) {
		Bundle b = new Bundle();
		if (texts.length > 0) b.putStringArrayList(
			SpeechRecognizer.RESULTS_RECOGNITION,
			new ArrayList<>(Arrays.asList(texts))
		);
		return b;
	}

	void listen() {
		k.voice();
		ShadowLooper.idleMainLooper();
	}

	/** No space after what opens or joins a word: « l’eau », « (bonjour ». */
	@Test
	public void heardAfterASign() {
		open();
		ShadowSpeechRecognizer.setIsOnDeviceRecognitionAvailable(true);
		for (String[] s : new String[][] {
			{ "l’", "eau", "l’eau" },
			{ "(", "bonjour", "(bonjour" },
			{ "peut-", "être", "peut-être" },
			{ "« ", "oui", "« oui" },
			{ "oui,", "merci", "oui, merci" },
		}) {
			k.f.e.clear();
			k.f.e.append(s[0]);
			Selection.setSelection(k.f.e, s[0].length());
			listen();
			ear().triggerOnResults(said(s[1]));
			ShadowLooper.idleMainLooper();
			eq(s[2]);
		}
	}

	/** What is heard is written once, however often it changes, and Undo takes the sentence whole. */
	@Test
	public void heard() {
		open();
		ShadowSpeechRecognizer.setIsOnDeviceRecognitionAvailable(true);
		k.f.e.append("Salut");
		Selection.setSelection(k.f.e, 5);
		listen();
		Assert.assertTrue(v.listening);
		Assert.assertEquals("Parle…", v.tips.get(0).label);
		Intent asked = ear().getLastRecognizerIntent();
		Assert.assertEquals("fr-FR", asked.getStringExtra(RecognizerIntent.EXTRA_LANGUAGE));
		Assert.assertTrue(asked.getBooleanExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, false));
		ear().triggerOnPartialResults(said("le"));
		ear().triggerOnPartialResults(said("les amis"));
		eq("Salut les amis");
		ear().triggerOnPartialResults(said());
		ear().triggerOnResults(said("les amis 😀", "lésa mie"));
		ShadowLooper.idleMainLooper();
		eq("Salut les amis 😀");
		Assert.assertFalse(v.listening);
		Assert.assertEquals(-1, android.view.inputmethod.BaseInputConnection.getComposingSpanStart(k.f.e));
		k.tool(0);
		eq("Salut");
		// Nothing heard changes nothing.
		listen();
		ear().triggerOnResults(said());
		eq("Salut");
		// The key pressed again only ends the sentence: what was said still comes.
		listen();
		listen();
		Assert.assertTrue(v.listening);
		ear().triggerOnResults(said("toi"));
		eq("Salut toi");
	}

	/** Each error says what to do, keeps what was already heard, and gives the keyboard back. */
	@Test
	public void errors() {
		open();
		// A message leaves after a while, which only a view of a window counts.
		Robolectric.buildActivity(android.app.Activity.class).setup().get().setContentView(fr);
		ShadowSpeechRecognizer.setIsOnDeviceRecognitionAvailable(true);
		Object[][] errors = {
			{ SpeechRecognizer.ERROR_NO_MATCH, "Rien entendu" },
			{ SpeechRecognizer.ERROR_SPEECH_TIMEOUT, "Rien entendu" },
			{ SpeechRecognizer.ERROR_NETWORK, "réseau" },
			{ SpeechRecognizer.ERROR_NETWORK_TIMEOUT, "réseau" },
			{ SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS, "micro" },
			{ SpeechRecognizer.ERROR_AUDIO, "erreur 3" },
			{ SpeechRecognizer.ERROR_SERVER, "erreur 4" },
			{ SpeechRecognizer.ERROR_CLIENT, "erreur 5" },
			{ SpeechRecognizer.ERROR_RECOGNIZER_BUSY, "erreur 8" },
			{ SpeechRecognizer.ERROR_LANGUAGE_NOT_SUPPORTED, "en choisir un autre" },
			{ SpeechRecognizer.ERROR_LANGUAGE_UNAVAILABLE, "en choisir un autre" },
		};
		for (Object[] e : errors) {
			k.f.e.clear();
			listen();
			ear().triggerOnPartialResults(said("un début"));
			ear().triggerOnError((Integer) e[0]);
			Assert.assertTrue(e[0] + " " + bar(), bar().contains((String) e[1]));
			Assert.assertFalse(v.listening);
			eq("un début");
			Assert.assertEquals(-1, android.view.inputmethod.BaseInputConnection.getComposingSpanStart(k.f.e));
			// The message leaves by itself.
			ShadowLooper.idleMainLooper(5, java.util.concurrent.TimeUnit.SECONDS);
			Assert.assertEquals("", bar());
			k.value("!");
			eq("un début!");
		}
	}

	/** Where no engine can listen, the bar says so and opens the page that settles it. */
	@Test
	public void noEngine() {
		open();
		ShadowSpeechRecognizer.setIsOnDeviceRecognitionAvailable(false);
		ShadowApplication app = Shadows.shadowOf((android.app.Application) RuntimeEnvironment.getApplication());
		for (String[] s : new String[][] {
			{ Dictee.SYSTEM, "Aucune dictée sur ce téléphone" },
			{ Dictee.LOCAL, "Pas de dictée locale : choisir un moteur" },
		}) {
			Store.prefs(k).edit().putString("dictation", s[0]).commit();
			ShadowLooper.idleMainLooper();
			listen();
			Assert.assertFalse(v.listening);
			Assert.assertEquals(s[1], v.tips.get(0).label);
			v.tips.get(0).run();
			Assert.assertEquals(Reglages.VOICE, app.getNextStartedActivity().getIntExtra(Reglages.PAGE, -1));
		}
	}

	/** The phone's own engine without this language gives way to Android's, unless the user chose it. */
	@Test
	public void engines() {
		open();
		engine(k, "org.ear");
		ShadowSpeechRecognizer.setIsOnDeviceRecognitionAvailable(true);
		List<String> names = new ArrayList<>();
		for (String[] e : Dictee.engines(k)) names.add(e[0]);
		Assert.assertEquals("[local, system, org.ear/org.ear.Ear]", names.toString());
		listen();
		SpeechRecognizer first = ShadowSpeechRecognizer.getLatestSpeechRecognizer();
		ear().triggerOnError(SpeechRecognizer.ERROR_LANGUAGE_UNAVAILABLE);
		ShadowLooper.idleMainLooper();
		Assert.assertNotSame(first, ShadowSpeechRecognizer.getLatestSpeechRecognizer());
		Assert.assertTrue(v.listening);
		Assert.assertFalse(ear().getLastRecognizerIntent().getBooleanExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, true));
		ear().triggerOnResults(said("oui"));
		eq("oui");
		Store.prefs(k).edit().putString("dictation", Dictee.LOCAL).putString("dictationLanguage", "de-DE").commit();
		listen();
		Assert.assertEquals("de-DE", ear().getLastRecognizerIntent().getStringExtra(RecognizerIntent.EXTRA_LANGUAGE));
		ear().triggerOnError(SpeechRecognizer.ERROR_LANGUAGE_UNAVAILABLE);
		Assert.assertFalse(v.listening);
		Store.prefs(k).edit().putString("dictation", "org.ear/org.ear.Ear").commit();
		listen();
		Assert.assertTrue(v.listening);
		// The keyboard closes: nothing listens any more.
		ShadowSpeechRecognizer open = ear();
		k.onFinishInputView(true);
		Assert.assertTrue(open.isDestroyed());
		Assert.assertFalse(v.listening);
	}

	/** An engine that speaks until it is told to stop. */
	@Implements(TextToSpeech.class)
	public static class Mouth extends ShadowTextToSpeech {

		@Implementation
		protected boolean isSpeaking() {
			return getLastSpokenText() != null && !isStopped();
		}
	}

	static ShadowTextToSpeech mouth() {
		return Shadow.extract(ShadowTextToSpeech.getLastTextToSpeechInstance());
	}

	static Voice voice(String name, String language, int quality, boolean network, String... features) {
		return new Voice(
			name,
			Locale.forLanguageTag(language),
			quality,
			Voice.LATENCY_NORMAL,
			network,
			new HashSet<>(Arrays.asList(features))
		);
	}

	/** The selection is read, else what stands before the cursor, in pieces the engine takes. */
	@Test
	@Config(shadows = SpeechTest.Mouth.class)
	public void read() {
		open();
		ShadowTextToSpeech.addLanguageAvailability(Locale.forLanguageTag("fr-FR"));
		k.speak();
		Assert.assertTrue(bar(), bar().contains("Rien à lire"));
		k.f.e.append("un deux trois");
		Selection.setSelection(k.f.e, 3, 7);
		k.speak();
		mouth().getOnInitListener().onInit(TextToSpeech.SUCCESS);
		Assert.assertEquals("deux", mouth().getLastSpokenText());
		Selection.setSelection(k.f.e, 7);
		// Pressed while it reads, the key stops it.
		k.speak();
		Assert.assertTrue(mouth().isStopped());
		k.speak();
		Assert.assertEquals("un deux", mouth().getLastSpokenText());
		k.speak();
		// A long text is cut, but never inside an emoji or a word.
		StringBuilder b = new StringBuilder();
		while (b.length() < 9000) b.append("abc😀 ");
		k.f.e.clear();
		k.f.e.append(b);
		Selection.setSelection(k.f.e, 0, b.length());
		int before = mouth().getSpokenTextList().size();
		k.speak();
		List<String> parts = mouth().getSpokenTextList().subList(before, mouth().getSpokenTextList().size());
		Assert.assertTrue("" + parts.size(), parts.size() > 2);
		StringBuilder all = new StringBuilder();
		for (String p : parts) {
			Assert.assertTrue("" + p.length(), p.length() < TextToSpeech.getMaxSpeechInputLength());
			Assert.assertTrue(p, p.startsWith("abc") && p.endsWith(" "));
			all.append(p);
		}
		Assert.assertEquals(b.toString(), all.toString());
		Assert.assertEquals("without a space, whole characters", 3, Lecture.cut("abc😀d", 0, 4));
	}

	/** No voice of the network reads unless the user allows it; an engine that fails says so. */
	@Test
	@Config(shadows = SpeechTest.Mouth.class)
	public void voices() {
		open();
		k.f.e.append("texte");
		Selection.setSelection(k.f.e, 5);
		k.speak();
		mouth().getOnInitListener().onInit(TextToSpeech.SUCCESS);
		Assert.assertTrue(bar(), bar().contains("Voix absente"));
		ShadowTextToSpeech.addLanguageAvailability(Locale.forLanguageTag("fr-FR"));
		Voice far = voice("far", "fr-FR", 500, true);
		ShadowTextToSpeech.addVoice(far);
		ShadowTextToSpeech.addVoice(voice("missing", "fr-FR", 500, false, TextToSpeech.Engine.KEY_FEATURE_NOT_INSTALLED));
		ShadowTextToSpeech.addVoice(voice("german", "de-DE", 500, false));
		ShadowTextToSpeech.getLastTextToSpeechInstance().setVoice(far);
		k.speak();
		Assert.assertTrue(bar(), bar().contains("pas de voix sans réseau"));
		Assert.assertNull(mouth().getLastSpokenText());
		ShadowTextToSpeech.addVoice(voice("low", "fr-FR", 100, false));
		ShadowTextToSpeech.addVoice(voice("good", "fr-FR", 300, false));
		k.speak();
		Assert.assertEquals("good", mouth().getCurrentVoice().getName());
		Assert.assertEquals("texte", mouth().getLastSpokenText());
		k.speak();
		Store.prefs(k).edit().putBoolean("voiceNetwork", true).commit();
		ShadowTextToSpeech.getLastTextToSpeechInstance().setVoice(far);
		k.speak();
		Assert.assertEquals("far", mouth().getCurrentVoice().getName());
		k.speak();
		// Another engine takes the place of the first one.
		ShadowTextToSpeech old = mouth();
		Store.prefs(k).edit().putString("voiceEngine", "org.mouth").commit();
		k.speak();
		Assert.assertTrue(old.isShutdown());
		mouth().getOnInitListener().onInit(TextToSpeech.ERROR);
		Assert.assertTrue(bar(), bar().contains("ne répond pas"));
		ShadowTextToSpeech last = mouth();
		k.onDestroy();
		Assert.assertTrue(last.isShutdown());
	}
}
