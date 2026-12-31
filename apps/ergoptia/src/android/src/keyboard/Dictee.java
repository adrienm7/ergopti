package keyboard;

import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.content.pm.ResolveInfo;
import android.os.Build;
import android.os.Bundle;
import android.os.SystemClock;
import android.speech.RecognitionListener;
import android.speech.RecognitionService;
import android.speech.RecognizerIntent;
import android.speech.SpeechRecognizer;
import java.util.ArrayList;
import java.util.List;

/** Turns speech into text with the engine the user chose among those of the phone. */
final class Dictee implements RecognitionListener {

	/** Goes on listening after a pause; a sound when it starts. */
	static final String GOES_ON = "dictationGoesOn",
		SILENCE = "dictationSilence",
		CHIME = "dictationSound";
	/** Said while an engine listens that may send the voice away. */
	static final String AWAY = "Parle… (moteur d’Android, qui peut passer par Internet)";

	interface Host {
		/** At the `end` of what is said between two pauses, `on` tells whether it still listens. */
		void heard(String text, boolean end);
		void said(String message);
		/** The microphone is about to open. */
		void opens();
		/** The microphone has to be allowed first. */
		void ask();
		/** Something has to be set before the engine can listen. */
		void fix(String message);
	}

	static final String LOCAL = "local",
		SYSTEM = "system",
		PERMISSION = "android.permission.RECORD_AUDIO";
	/** SpeechRecognizer.ERROR_LANGUAGE_NOT_SUPPORTED and ERROR_LANGUAGE_UNAVAILABLE, named since Android 12. */
	private static final int NO_LANGUAGE = 12,
		LANGUAGE_AWAY = 13;
	private final Context c;
	private final Host host;
	private SpeechRecognizer r;
	private boolean on;
	/** Whether the user asked it to end: what was just said still comes, and nothing after it. */
	private boolean ends;
	/** Whether a word was heard since the start, when the last one was, and when the engine was asked last. */
	private boolean heard;
	private long heardAt, askedAt;
	/** The silences in a row that came at once: an engine that hears nothing any more would be asked without end. */
	private int hasty;
	private Intent asked;

	Dictee(Context c, Host host) {
		this.c = c;
		this.host = host;
	}

	boolean on() {
		return on;
	}

	static boolean local(Context c) {
		return Build.VERSION.SDK_INT >= 31 && SpeechRecognizer.isOnDeviceRecognitionAvailable(c);
	}

	/** Every engine offered: { identity, name }. */
	static List<String[]> engines(Context c) {
		List<String[]> l = new ArrayList<String[]>();
		l.add(new String[] { LOCAL, "Sur le téléphone, sans réseau" + (local(c) ? "" : " (absent de ce téléphone)") });
		l.add(new String[] { SYSTEM, "Moteur par défaut d’Android" });
		for (ResolveInfo i : c.getPackageManager().queryIntentServices(new Intent(RecognitionService.SERVICE_INTERFACE), 0))
			l.add(new String[] {
				new ComponentName(i.serviceInfo.packageName, i.serviceInfo.name).flattenToString(),
				i.loadLabel(c.getPackageManager()) + " (" + i.serviceInfo.packageName + ")",
			});
		return l;
	}

	static String engine(Context c) {
		return Store.prefs(c).getString("dictation", local(c) ? LOCAL : SYSTEM);
	}

	void toggle() {
		if (on) {
			ends = true;
			r.stopListening();
			return;
		}
		if (c.checkSelfPermission(PERMISSION) != PackageManager.PERMISSION_GRANTED) {
			host.ask();
			return;
		}
		start(engine(c));
	}

	private String engine;

	private void start(String e) {
		engine = e;
		if (e.equals(LOCAL) && !local(c)) {
			host.fix("Pas de dictée locale : choisir un moteur");
			return;
		}
		if (e.equals(SYSTEM) && !SpeechRecognizer.isRecognitionAvailable(c)) {
			host.fix("Aucune dictée sur ce téléphone");
			return;
		}
		stop();
		r = e.equals(LOCAL)
			? SpeechRecognizer.createOnDeviceSpeechRecognizer(c)
			: e.equals(SYSTEM)
				? SpeechRecognizer.createSpeechRecognizer(c)
				: SpeechRecognizer.createSpeechRecognizer(c, ComponentName.unflattenFromString(e));
		r.setRecognitionListener(this);
		on = true;
		ends = false;
		heard = false;
		heardAt = SystemClock.elapsedRealtime();
		hasty = 0;
		tried = false;
		asked = new Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
			.putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
			.putExtra(
				RecognizerIntent.EXTRA_LANGUAGE,
				Store.prefs(c).getString("dictationLanguage", Shared.Defaults.DICTATION_LANGUAGE)
			)
			.putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
			.putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, e.equals(LOCAL))
			.putExtra(RecognizerIntent.EXTRA_CALLING_PACKAGE, c.getPackageName());
		if (goesOn() && Build.VERSION.SDK_INT >= 33) asked
			.putExtra(RecognizerIntent.EXTRA_SEGMENTED_SESSION, ENDS_AFTER)
			.putExtra(ENDS_AFTER, silence() > 0 ? silence() : Shared.Tuning.DICTATION_ENDLESS_MS);
		// Before the microphone opens, which would hear it.
		host.opens();
		if (Store.prefs(c).getBoolean(CHIME, Shared.Defaults.DICTATION_SOUND)) Sounds.once(
			c,
			CHIME_VOICE,
			CHIME_ROLE,
			CHIME_VOLUME
		);
		ask();
		host.said(e.equals(LOCAL) ? "Parle…" : AWAY);
	}

	/** The sound that says the microphone opens. */
	private static final String CHIME_VOICE = "drop",
		CHIME_ROLE = "space";
	private static final float CHIME_VOLUME = .5f;
	/**
	 * What ends a session that goes on through the pauses, from Android 13 on: the silence of the setting. An engine
	 * that knows nothing of it answers at each pause, and is asked again until that silence has passed.
	 */
	private static final String ENDS_AFTER = RecognizerIntent.EXTRA_SPEECH_INPUT_COMPLETE_SILENCE_LENGTH_MILLIS;
	/** Whether an engine that refused such a session was asked for an ordinary one. */
	private boolean tried;

	private boolean goesOn() {
		return Store.prefs(c).getBoolean(GOES_ON, Shared.Defaults.DICTATION_GOES_ON);
	}

	/** The silence that ends a dictation, in milliseconds; 0 when none does. */
	private int silence() {
		return Store.prefs(c).getInt(SILENCE, Shared.Defaults.DICTATION_SILENCE) * 1000;
	}

	private void ask() {
		askedAt = SystemClock.elapsedRealtime();
		r.startListening(asked);
	}

	/** Listens again after a pause; whether it does. */
	private boolean again() {
		if (ends || !goesOn()) return false;
		ask();
		return true;
	}

	/** Notes that words came. */
	private void hears() {
		heard = true;
		heardAt = SystemClock.elapsedRealtime();
		hasty = 0;
	}

	/** Listens again after a silence, while less than so many milliseconds passed without a word; whether it does. */
	private boolean waits(int most) {
		long now = SystemClock.elapsedRealtime();
		hasty = now - askedAt < Shared.Tuning.DICTATION_HASTY_MS ? hasty + 1 : 0;
		return hasty < Shared.Tuning.DICTATION_HASTY_MOST && (silence() == 0 || now - heardAt < most) && again();
	}

	void stop() {
		on = false;
		if (r != null) {
			r.destroy();
			r = null;
		}
	}

	private void give(Bundle b, boolean end) {
		ArrayList<String> l = b.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION);
		host.heard(l == null || l.isEmpty() ? "" : l.get(0), end);
	}

	@Override
	public void onPartialResults(Bundle b) {
		if (on) give(b, false);
	}

	@Override
	public void onResults(Bundle b) {
		if (!on) return;
		hears();
		boolean more = again();
		if (!more) stop();
		give(b, true);
		// The words heard may have been the order to stop.
		if (!on) host.said("");
	}

	/** What was said until a pause, in a session that goes on. */
	@Override
	public void onSegmentResults(Bundle b) {
		if (!on) return;
		hears();
		give(b, true);
		// The words heard may have been the order to stop.
		if (!on) host.said("");
	}

	/**
	 * A long silence, or the user, ended the session. An engine counts from the end of the last word, which it gives
	 * later: half of the silence is enough to know that it waited, and less means that it has a limit of its own.
	 */
	@Override
	public void onEndOfSegmentedSession() {
		if (on) silent(silence() / 2);
	}

	/** Nothing was said for a while: it listens again, or ends. */
	private void silent(int most) {
		boolean more = waits(most);
		if (!more) stop();
		host.heard("", true);
		if (!more) host.said(heard ? "" : "Rien entendu");
	}

	/** Asks an engine for an ordinary session when it refused the long one before a word was heard; whether it does. */
	private boolean shorter(int e) {
		if (tried || ends || heard || !asked.hasExtra(ENDS_AFTER)) return false;
		if (e != SpeechRecognizer.ERROR_CLIENT && e != SpeechRecognizer.ERROR_SERVER) return false;
		tried = true;
		asked.removeExtra(ENDS_AFTER);
		asked.removeExtra(RecognizerIntent.EXTRA_SEGMENTED_SESSION);
		ask();
		return true;
	}

	@Override
	public void onError(int e) {
		// An engine already stopped may still answer: the keyboard is closed by then, or listens to another one.
		if (!on) return;
		if (shorter(e)) return;
		if (e == SpeechRecognizer.ERROR_NO_MATCH || e == SpeechRecognizer.ERROR_SPEECH_TIMEOUT) {
			silent(silence());
			return;
		}
		stop();
		// The phone's own engine lacks this language, and the user chose none: Android's usual one may know it.
		if (
			(e == NO_LANGUAGE || e == LANGUAGE_AWAY) &&
			engine.equals(LOCAL) &&
			!Store.prefs(c).contains("dictation") &&
			SpeechRecognizer.isRecognitionAvailable(c)
		) {
			start(SYSTEM);
			return;
		}
		host.heard("", true);
		if (e == NO_LANGUAGE || e == LANGUAGE_AWAY) {
			host.fix("Langue absente de ce moteur : en choisir un autre");
			return;
		}
		host.said(
			e == SpeechRecognizer.ERROR_NETWORK || e == SpeechRecognizer.ERROR_NETWORK_TIMEOUT
				? "Ce moteur demande le réseau"
				: e == SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS
					? "Ce moteur n’a pas accès au micro"
					: "Dictée interrompue (erreur " + e + ")"
		);
	}

	@Override
	public void onReadyForSpeech(Bundle b) {}

	@Override
	public void onBeginningOfSpeech() {}

	@Override
	public void onRmsChanged(float v) {}

	@Override
	public void onBufferReceived(byte[] b) {}

	@Override
	public void onEndOfSpeech() {}

	@Override
	public void onEvent(int t, Bundle b) {}
}
