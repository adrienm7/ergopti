package keyboard;

import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.content.pm.ResolveInfo;
import android.os.Build;
import android.os.Bundle;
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
		CHIME = "dictationSound";
	/** Said while an engine listens that may send the voice away. */
	static final String AWAY = "Parle… (moteur d’Android, qui peut passer par Internet)";

	interface Host {
		/** At the `end` of what is said between two pauses, `on` tells whether it still listens. */
		void heard(String text, boolean end);
		void said(String message);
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
	/** The pauses without a word since the last ones heard, or -1 while none was. */
	private int silences;
	/** It stops by itself after so many: a microphone left open is a worry, and drains the battery. */
	private static final int SILENCES = 2;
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
		silences = -1;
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
			.putExtra(RecognizerIntent.EXTRA_SEGMENTED_SESSION, SILENCE)
			.putExtra(SILENCE, SILENCE_MS);
		// Before the microphone opens, which would hear it.
		if (Store.prefs(c).getBoolean(CHIME, Shared.Defaults.DICTATION_SOUND)) Sounds.once(
			"drop",
			Feel.Touch.SPACE,
			CHIME_VOLUME
		);
		r.startListening(asked);
		host.said(e.equals(LOCAL) ? "Parle…" : AWAY);
	}

	private static final float CHIME_VOLUME = .5f;
	/**
	 * What ends a session that goes on through the pauses, from Android 13 on: a silence as long as the two that end the
	 * other way of listening. An engine that knows nothing of it answers at each pause, and is asked again.
	 */
	private static final String SILENCE = RecognizerIntent.EXTRA_SPEECH_INPUT_COMPLETE_SILENCE_LENGTH_MILLIS;
	static final int SILENCE_MS = 10_000;
	/** Whether an engine that refused such a session was asked for an ordinary one. */
	private boolean tried;

	private boolean goesOn() {
		return Store.prefs(c).getBoolean(GOES_ON, Shared.Defaults.DICTATION_GOES_ON);
	}

	/** Listens again after a pause; whether it does. */
	private boolean again() {
		if (ends || !goesOn()) return false;
		r.startListening(asked);
		return true;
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
		silences = 0;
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
		silences = 0;
		give(b, true);
		// The words heard may have been the order to stop.
		if (!on) host.said("");
	}

	/** A long silence, or the user, ended the session. */
	@Override
	public void onEndOfSegmentedSession() {
		if (!on) return;
		stop();
		host.heard("", true);
		host.said(silences < 0 ? "Rien entendu" : "");
	}

	/** Asks an engine for an ordinary session when it refused the long one before a word was heard; whether it does. */
	private boolean shorter(int e) {
		if (tried || ends || silences >= 0 || !asked.hasExtra(SILENCE)) return false;
		if (e != SpeechRecognizer.ERROR_CLIENT && e != SpeechRecognizer.ERROR_SERVER) return false;
		tried = true;
		asked.removeExtra(SILENCE);
		asked.removeExtra(RecognizerIntent.EXTRA_SEGMENTED_SESSION);
		r.startListening(asked);
		return true;
	}

	@Override
	public void onError(int e) {
		// An engine already stopped may still answer: the keyboard is closed by then, or listens to another one.
		if (!on) return;
		if (shorter(e)) return;
		boolean silent = e == SpeechRecognizer.ERROR_NO_MATCH || e == SpeechRecognizer.ERROR_SPEECH_TIMEOUT;
		if (silent && silences >= 0) {
			host.heard("", true);
			if (++silences < SILENCES && again()) return;
			stop();
			host.said("");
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
			silent
				? "Rien entendu"
				: e == SpeechRecognizer.ERROR_NETWORK || e == SpeechRecognizer.ERROR_NETWORK_TIMEOUT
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
