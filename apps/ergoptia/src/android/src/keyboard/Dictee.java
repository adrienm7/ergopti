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

	interface Host {
		void heard(String text, boolean end);
		void said(String message);
	}

	static final String LOCAL = "local",
		SYSTEM = "system",
		PERMISSION = "android.permission.RECORD_AUDIO";
	private final Context c;
	private final Host host;
	private SpeechRecognizer r;
	private boolean on;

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
			r.stopListening();
			return;
		}
		if (c.checkSelfPermission(PERMISSION) != PackageManager.PERMISSION_GRANTED) {
			host.said("Autorise le micro dans les réglages du clavier");
			return;
		}
		String e = engine(c);
		if (e.equals(LOCAL) && !local(c)) {
			host.said("Ce téléphone n’a pas de dictée locale : choisis un autre moteur");
			return;
		}
		if (e.equals(SYSTEM) && !SpeechRecognizer.isRecognitionAvailable(c)) {
			host.said("Aucune dictée sur ce téléphone");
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
		r.startListening(
			new Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
				.putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
				.putExtra(RecognizerIntent.EXTRA_LANGUAGE, Store.prefs(c).getString("dictationLanguage", "fr-FR"))
				.putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
				.putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, e.equals(LOCAL))
				.putExtra(RecognizerIntent.EXTRA_CALLING_PACKAGE, c.getPackageName())
		);
		host.said("Parle…");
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
		if (on) give(b, true);
		stop();
		host.said("");
	}

	@Override
	public void onError(int e) {
		stop();
		host.heard("", true);
		host.said(
			e == SpeechRecognizer.ERROR_NO_MATCH || e == SpeechRecognizer.ERROR_SPEECH_TIMEOUT
				? "Rien entendu"
				: e == SpeechRecognizer.ERROR_NETWORK || e == SpeechRecognizer.ERROR_NETWORK_TIMEOUT
					? "Ce moteur demande le réseau"
					: e == 12 || e == 13
						? "Langue à télécharger dans les réglages de dictée d’Android"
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
