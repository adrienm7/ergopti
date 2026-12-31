package keyboard;

import android.speech.*;
import android.text.InputType;
import android.text.Selection;
import android.view.View;
import android.view.ViewGroup;
import android.widget.TextView;
import java.util.*;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.annotation.*;
import org.robolectric.shadow.api.Shadow;
import org.robolectric.shadows.*;

/** A dictation without end: pauses, signs and orders said aloud, and the spaces between. */
public class DictationTest extends Bench {

	private static final String N = "\u00a0";

	@Before
	public void open() {
		start(1170);
		Shadows.shadowOf(RuntimeEnvironment.getApplication()).grantPermissions(Dictee.PERMISSION);
		ShadowSpeechRecognizer.setIsOnDeviceRecognitionAvailable(true);
		ShadowLooper.idleMainLooper();
	}

	private void text(String s) {
		k.f.e.clear();
		k.f.e.append(s);
		Selection.setSelection(k.f.e, s.length());
		k.onUpdateSelection(0, 0, s.length(), s.length(), -1, -1);
	}

	private void says(String... pieces) {
		for (String s : pieces) {
			SpeechTest.ear().triggerOnPartialResults(SpeechTest.said(s));
			SpeechTest.ear().triggerOnResults(SpeechTest.said(s));
			ShadowLooper.idleMainLooper();
		}
	}

	/** The engine waited so many seconds for a word, and heard none. */
	private void silence(int seconds) {
		ShadowLooper.idleMainLooper(seconds, java.util.concurrent.TimeUnit.SECONDS);
		SpeechTest.ear().triggerOnError(SpeechRecognizer.ERROR_NO_MATCH);
		ShadowLooper.idleMainLooper();
	}

	private void listen() {
		k.voice();
		ShadowLooper.idleMainLooper();
	}

	/** It goes on after a pause, ends when the key is pressed again, or after a long silence. */
	@Test
	public void goesOn() {
		listen();
		says("bonjour à tous", "virgule", "je suis là", "point");
		eq("Bonjour à tous, je suis là.");
		Assert.assertTrue(v.listening);
		says("voici la suite");
		eq("Bonjour à tous, je suis là. Voici la suite");
		silence(5);
		Assert.assertTrue("one pause", v.listening);
		silence(24);
		Assert.assertTrue("not the silence of the setting yet", v.listening);
		silence(1);
		Assert.assertFalse("a long one", v.listening);
		Assert.assertFalse("nothing to blame", bar().contains("Rien entendu"));
		listen();
		says("encore");
		listen();
		Assert.assertTrue("the last words are still coming", v.listening);
		says("fini");
		Assert.assertFalse(v.listening);
		eq("Bonjour à tous, je suis là. Voici la suite encore fini");
	}

	/** Each silence of the setting ends the dictation then, no sooner; words start it anew, and « never » is never. */
	@Test
	public void aSilenceOfItsOwn() {
		for (int most : Shared.Choices.DICTATION_SILENCE_ID) {
			Store.prefs(k).edit().putInt(Dictee.SILENCE, most).commit();
			listen();
			silence(3);
			Assert.assertTrue(most + ": not a word yet", v.listening);
			says("bonjour");
			if (most == 0) {
				for (int i = 0; i < 100; i++) silence(60);
				Assert.assertTrue("never", v.listening);
				k.voice();
				silence(1);
			} else {
				silence(most - 1);
				Assert.assertTrue(most + ": too soon", v.listening);
				silence(1);
			}
			Assert.assertFalse(most + ": over", v.listening);
		}
	}

	/** An engine that hears nothing any more, and says so at once, is not asked without end. */
	@Test
	public void aBrokenEngineIsLeft() {
		Store.prefs(k).edit().putInt(Dictee.SILENCE, 0).commit();
		listen();
		says("bonjour");
		silence(0);
		silence(0);
		Assert.assertTrue(v.listening);
		silence(5);
		silence(0);
		silence(0);
		Assert.assertTrue("not in a row", v.listening);
		silence(0);
		Assert.assertFalse(v.listening);
	}

	/** A long session whose engine has a limit of its own is asked for again, until the silence of the setting. */
	@Test
	public void aLongSessionCutShort() {
		listen();
		segments("bonjour");
		ShadowLooper.idleMainLooper(5, java.util.concurrent.TimeUnit.SECONDS);
		ear().onEndOfSegmentedSession();
		Assert.assertTrue("the engine stopped too soon", v.listening);
		ShadowLooper.idleMainLooper(28, java.util.concurrent.TimeUnit.SECONDS);
		ear().onEndOfSegmentedSession();
		Assert.assertFalse(v.listening);
		Store.prefs(k).edit().putInt(Dictee.SILENCE, 0).commit();
		listen();
		segments("encore");
		ShadowLooper.idleMainLooper(2, java.util.concurrent.TimeUnit.HOURS);
		ear().onEndOfSegmentedSession();
		Assert.assertTrue("never", v.listening);
	}

	/** What the engine answers to: Robolectric has no trigger for the segments of a session. */
	private RecognitionListener ear() {
		return org.robolectric.util.ReflectionHelpers.getField(k, "dictee");
	}

	/** What was said until a pause, in a session that goes on. */
	private void segments(String... pieces) {
		for (String s : pieces) {
			SpeechTest.ear().triggerOnPartialResults(SpeechTest.said(s));
			ear().onSegmentResults(SpeechTest.said(s));
			ShadowLooper.idleMainLooper();
		}
	}

	private static boolean isLong(android.content.Intent asked) {
		return (
			asked.hasExtra(RecognizerIntent.EXTRA_SEGMENTED_SESSION) &&
			// The way it ends has to be told too, or the engine refuses.
			asked.getIntExtra(asked.getStringExtra(RecognizerIntent.EXTRA_SEGMENTED_SESSION), 0) ==
				Shared.Defaults.DICTATION_SILENCE * 1000
		);
	}

	/** One session goes on through the pauses: the engine is asked once, so it does not beep again. */
	@Test
	public void oneSessionForAllPauses() {
		listen();
		android.content.Intent asked = SpeechTest.ear().getLastRecognizerIntent();
		Assert.assertTrue(isLong(asked));
		asked.putExtra("same", true);
		segments("bonjour à tous", "point", "voici la suite");
		eq("Bonjour à tous. Voici la suite");
		Assert.assertTrue(v.listening);
		Assert.assertSame("never asked again", asked, SpeechTest.ear().getLastRecognizerIntent());
		ShadowLooper.idleMainLooper(30, java.util.concurrent.TimeUnit.SECONDS);
		ear().onEndOfSegmentedSession();
		ShadowLooper.idleMainLooper();
		Assert.assertFalse(v.listening);
		Assert.assertFalse(bar().contains("Rien entendu"));
		eq("Bonjour à tous. Voici la suite");
		listen();
		segments("arrête la dictée");
		Assert.assertFalse("the order to stop is heard there too", v.listening);
		// The key pressed again: what was just said still comes.
		listen();
		segments("encore");
		listen();
		Assert.assertTrue(v.listening);
		segments("fini");
		ear().onEndOfSegmentedSession();
		ShadowLooper.idleMainLooper();
		Assert.assertFalse(v.listening);
		eq("Bonjour à tous. Voici la suite encore fini");
		listen();
		ShadowLooper.idleMainLooper(30, java.util.concurrent.TimeUnit.SECONDS);
		ear().onEndOfSegmentedSession();
		ShadowLooper.idleMainLooper();
		Assert.assertTrue(bar(), bar().contains("Rien entendu"));
	}

	/** An engine that refuses the long session is asked once for an ordinary one. */
	@Test
	public void aRefusedLongSession() {
		listen();
		SpeechTest.ear().triggerOnError(SpeechRecognizer.ERROR_CLIENT);
		ShadowLooper.idleMainLooper();
		Assert.assertTrue(v.listening);
		Assert.assertFalse(isLong(SpeechTest.ear().getLastRecognizerIntent()));
		says("bonjour");
		eq("Bonjour");
		Assert.assertTrue(v.listening);
		SpeechTest.ear().triggerOnError(SpeechRecognizer.ERROR_CLIENT);
		ShadowLooper.idleMainLooper();
		Assert.assertFalse("once only", v.listening);
	}

	/** One sentence at a time, or before Android 13: the engine is asked as it always was. */
	@Test
	public void noLongSessionWhereItHasNoUse() {
		Store.prefs(k).edit().putBoolean(Dictee.GOES_ON, false).commit();
		listen();
		Assert.assertFalse(isLong(SpeechTest.ear().getLastRecognizerIntent()));
	}

	@Test
	@Config(sdk = 26)
	public void noLongSessionBeforeAndroid13() {
		SpeechTest.engine(RuntimeEnvironment.getApplication(), "un.moteur");
		Store.prefs(k).edit().putString("dictation", "un.moteur/un.moteur.Ear").commit();
		listen();
		Assert.assertFalse(isLong(SpeechTest.ear().getLastRecognizerIntent()));
	}

	/** Another field, above all a password, never gets what was said for the first one. */
	@Test
	public void notInAnotherField() throws Exception {
		for (int type : new int[] {
			InputType.TYPE_CLASS_TEXT,
			InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD,
		}) {
			listen();
			says("un");
			ShadowSpeechRecognizer was = SpeechTest.ear();
			field(type);
			Assert.assertTrue(was.isDestroyed());
			Assert.assertFalse(v.listening);
			eq("");
		}
	}

	/** Orders alone between two pauses are obeyed; inside a sentence they are words. */
	@Test
	public void orders() {
		listen();
		says("il fait beau", "souvent");
		says("Efface le dernier mot.");
		eq("Il fait beau ");
		says("demain matin", "efface ça");
		eq("Il fait beau ");
		says("ici", "annule");
		eq("Il fait beau ");
		says("efface ça puis recommence");
		eq("Il fait beau efface ça puis recommence");
		says("arrête la dictée");
		eq("Il fait beau efface ça puis recommence");
		Assert.assertFalse(v.listening);
		Store.prefs(k).edit().putBoolean(Speech.ORDERS, false).commit();
		text("");
		listen();
		says("annule");
		eq("Annule");
	}

	/** The space before what is said is the one the text wants. */
	@Test
	public void spaces() {
		String[][] cases = {
			{ "le mot (", "entre parenthèses", "le mot (entre parenthèses" },
			{ "c’est l’", "été", "c’est l’été" },
			{ "porte-", "monnaie", "porte-monnaie" },
			{ "il dit \"", "oui", "il dit \"oui" },
			{ "il dit \"oui\"", "puis", "il dit \"oui\" puis" },
			{ "il dit «" + N, "oui", "il dit «" + N + "oui" },
			{ "un mot", "deux", "un mot deux" },
			{ "un mot ", "deux", "un mot deux" },
			{ "ligne\n", "deux", "ligne\nDeux" },
			{ "bien", "point d’exclamation", "bien" + N + "!" },
			{ "bien ", "point d’exclamation", "bien !" },
		};
		for (String[] c : cases) {
			text(c[0]);
			listen();
			says(c[1]);
			eq(c[2]);
			listen();
			silence(1);
		}
	}

	/** In the middle of a text, the word that follows keeps its space. */
	@Test
	public void before() {
		text("un trois");
		Selection.setSelection(k.f.e, 3);
		k.onUpdateSelection(8, 8, 3, 3, -1, -1);
		listen();
		says("deux");
		eq("un deux trois");
	}

	/** A new line is one where the field has several, and a space elsewhere, which sends nothing. */
	@Test
	public void lines() throws Exception {
		listen();
		says("bonjour à la ligne merci");
		eq("Bonjour\nMerci");
		field(InputType.TYPE_CLASS_TEXT);
		listen();
		says("bonjour à la ligne merci");
		Assert.assertFalse(k.f.e.toString(), k.f.e.toString().contains("\n"));
	}

	@Test
	public void signs() {
		Dictated f = new Dictated("fr-FR");
		String[][] cases = {
			{ "oui virgule bien sûr", "oui, bien sûr" },
			{ "il manque une virgule ici", "il manque une virgule ici" },
			{ "ça va point d'interrogation", "ça va" + N + "?" },
			{ "ça va point d'interrogation oui", "ça va" + N + "? Oui" },
			{ "un point important", "un point important" },
			{ "c'est un bon point", "c'est un bon point" },
			{ "c'est fini point", "c'est fini." },
			{ "fini point à la ligne merci", "fini.\nMerci" },
			{ "voici deux points du pain", "voici" + N + ": du pain" },
			{ "il a deux points", "il a deux points" },
			{ "3 virgule 5", "3,5" },
			{ "jean ouvrez la parenthèse paul fermez la parenthèse part", "jean (paul) part" },
			{ "il dit ouvrez les guillemets oui fermez les guillemets", "il dit «" + N + "oui" + N + "»" },
			{ "porte trait d'union monnaie", "porte-monnaie" },
			{ "moi arobase exemple", "moi@exemple" },
			{ "bien trois petits points", "bien…" },
			{ "nouveau paragraphe suite", "\n\nSuite" },
		};
		for (String[] c : cases) Assert.assertEquals(c[1], f.signed(c[0], true));
		Assert.assertEquals("fini. merci", new Dictated("fr-FR").signed("fini. merci", true));
		Assert.assertEquals("a point?", new Dictated("en-US").signed("a point question mark", true));
		Assert.assertEquals("yes, sir!", new Dictated("en-GB").signed("yes comma sir exclamation mark", true));
		Assert.assertEquals("ja, gut.", new Dictated("de-DE").signed("ja Komma gut Punkt", true));
		Assert.assertEquals("untouched virgule", new Dictated("xx-XX").signed("untouched virgule", true));
		Assert.assertNull(new Dictated("xx-XX").order("annule"));
		// Every language offered knows its signs.
		for (String tag : Shared.Choices.DICTATION_LANGUAGE_ID)
			Assert.assertTrue(tag, Arrays.asList(Shared.Dictation.LANGUAGES_ID).contains(tag.split("-")[0]));
		Store.prefs(k).edit().putBoolean(Speech.SIGNS, false).commit();
		listen();
		says("oui virgule non");
		eq("Oui virgule non");
	}

	/** An engine that may use the network says so, each time. */
	@Test
	public void saysWhereItGoes() {
		Store.prefs(k).edit().putString("dictation", Dictee.SYSTEM).putBoolean(Dictee.CHIME, true).commit();
		ShadowLooper.idleMainLooper();
		SpeechTest.engine(k, "org.ear");
		android.provider.Settings.Secure.putString(k.getContentResolver(), "voice_recognition_service", "org.ear/.Ear");
		listen();
		Assert.assertTrue(bar(), bar().contains("Internet"));
	}

	private static String all(View v) {
		if (v instanceof TextView) return ((TextView) v).getText() + "\n";
		StringBuilder b = new StringBuilder();
		if (v instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) v).getChildCount(); i++) b.append(
			all(((ViewGroup) v).getChildAt(i))
		);
		return b.toString();
	}

	/** The settings tell whether the phone listens by itself in this language, and fetch it. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-port-480dpi")
	public void offline() throws Exception {
		String[][] cases = {
			{ "installed", "Prête" },
			{ "pending", "En téléchargement" },
			{ "supported", "À télécharger" },
			{ "none", "Langue absente" },
		};
		for (String[] c : cases) {
			Reglages r = page();
			r.show(Reglages.VOICE);
			ShadowLooper.idleMainLooper();
			View root = r.getWindow().getDecorView();
			RecognitionSupport.Builder b = new RecognitionSupport.Builder();
			if (c[0].equals("installed")) b.addInstalledOnDeviceLanguage("fr-FR");
			if (c[0].equals("pending")) b.addPendingOnDeviceLanguage("fr-FR");
			if (c[0].equals("supported")) b.addSupportedOnDeviceLanguage("fr-FR");
			SpeechTest.ear().triggerSupportResult(b.build());
			ShadowLooper.idleMainLooper();
			Assert.assertTrue(c[0] + all(root), all(root).contains(c[1]));
			if (c[0].equals("supported")) {
				row(root, Offline.NAME).performClick();
				Assert.assertTrue(all(root).contains("En téléchargement"));
			}
			if (c[0].equals("installed")) shot(((ViewGroup) root).getChildAt(0), "voice-settings");
		}
		Reglages told = page();
		told.show(Reglages.VOICE);
		ShadowLooper.idleMainLooper();
		SpeechTest.ear().triggerSupportError(SpeechRecognizer.ERROR_CANNOT_CHECK_SUPPORT);
		ShadowLooper.idleMainLooper();
		Assert.assertTrue(all(told.getWindow().getDecorView()).contains("Présente"));
		ShadowSpeechRecognizer.setIsOnDeviceRecognitionAvailable(false);
		Reglages none = page();
		none.show(Reglages.VOICE);
		Assert.assertTrue(all(none.getWindow().getDecorView()).contains("Absente"));
	}

	private static View row(View v, String name) {
		if (v instanceof TextView && name.contentEquals(((TextView) v).getText())) {
			while (!v.hasOnClickListeners()) v = (View) v.getParent();
			return v;
		}
		if (v instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) v).getChildCount(); i++) {
			View r = row(((ViewGroup) v).getChildAt(i), name);
			if (r != null) return r;
		}
		return null;
	}

	/** The same field that starts again keeps its dictation, unless it became a password meanwhile. */
	@Test
	public void sameFieldAgain() {
		listen();
		says("un");
		k.onStartInput(k.i, true);
		Assert.assertTrue(v.listening);
		says("deux");
		eq("Un deux");
		ShadowSpeechRecognizer was = SpeechTest.ear();
		k.i.inputType = InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD;
		k.onStartInput(k.i, true);
		Assert.assertTrue(was.isDestroyed());
		Assert.assertFalse(v.listening);
	}

	/** Once the microphone is allowed the dictation starts by itself: soon after only, and never in a password. */
	@Test
	public void onceAllowed() throws Exception {
		int text = InputType.TYPE_CLASS_TEXT,
			password = text | InputType.TYPE_TEXT_VARIATION_PASSWORD;
		Object[][] cases = {
			{ text, 5, true },
			{ text, 120, false },
			{ password, 5, false },
		};
		for (Object[] c : cases) {
			field(text);
			Shadows.shadowOf(RuntimeEnvironment.getApplication()).denyPermissions(Dictee.PERMISSION);
			listen();
			Assert.assertFalse("not allowed yet", v.listening);
			ShadowLooper.idleMainLooper((Integer) c[1], java.util.concurrent.TimeUnit.SECONDS);
			Shadows.shadowOf(RuntimeEnvironment.getApplication()).grantPermissions(Dictee.PERMISSION);
			field((Integer) c[0]);
			Assert.assertEquals(c[0] + " after " + c[1] + " s", c[2], v.listening);
			if (v.listening) k.voice();
			field(text);
			Assert.assertFalse(v.listening);
		}
	}

	/** An engine already stopped still answers: nothing it says is written. */
	@Test
	public void nothingFromAnEngineAlreadyStopped() {
		listen();
		says("un");
		RecognitionListener late = ear();
		k.onFinishInputView(true);
		k.onFinishInput();
		ShadowLooper.idleMainLooper();
		late.onSegmentResults(SpeechTest.said("deux"));
		late.onEndOfSegmentedSession();
		ShadowLooper.idleMainLooper();
		eq("Un");
	}

	/** An engine whose service fails on the long session is asked for an ordinary one too. */
	@Test
	public void aLongSessionThatBreaksTheEngine() {
		listen();
		SpeechTest.ear().triggerOnError(SpeechRecognizer.ERROR_SERVER);
		ShadowLooper.idleMainLooper();
		Assert.assertTrue(v.listening);
		Assert.assertFalse(isLong(SpeechTest.ear().getLastRecognizerIntent()));
	}
}
