package keyboard;

import android.content.Context;
import android.content.SharedPreferences;
import android.speech.tts.TextToSpeech;
import android.speech.tts.Voice;
import java.util.Locale;
import java.util.Set;

/** Reads a text aloud with an engine of the phone. Voices that need the network are refused unless the user allows them. */
final class Lecture implements TextToSpeech.OnInitListener {

	interface Host {
		void said(String message);
	}

	private final Context c;
	private final Host host;
	private TextToSpeech t;
	private String engine, waiting;
	private boolean ready, failed;

	Lecture(Context c, Host host) {
		this.c = c;
		this.host = host;
	}

	/** Reads, or stops when it is already reading. */
	void toggle(String text) {
		if (ready && t.isSpeaking()) {
			t.stop();
			return;
		}
		if (text.trim().isEmpty()) {
			host.said("Rien à lire : sélectionne ou écris un texte");
			return;
		}
		String e = Store.prefs(c).getString("voiceEngine", "");
		waiting = text;
		if (t == null || !e.equals(engine)) {
			stop();
			waiting = text;
			engine = e;
			failed = false;
			t = new TextToSpeech(c, this, e.isEmpty() ? null : e);
			// Without any engine, the answer comes before the line above ends.
			if (failed) stop();
		} else if (ready) speak();
	}

	/** Says a key at once: the one the finger just left is no longer waited for. */
	void key(String name) {
		if (ready && t.isSpeaking()) t.stop();
		toggle(name);
	}

	/** Says no more, and keeps the engine for the next time. */
	void hush() {
		waiting = null;
		if (ready) t.stop();
	}

	void stop() {
		if (t != null) {
			t.shutdown();
			t = null;
		}
		ready = false;
		waiting = null;
	}

	@Override
	public void onInit(int status) {
		if (status != TextToSpeech.SUCCESS || t == null) {
			stop();
			failed = true;
			host.said("Ce moteur de lecture ne répond pas");
			return;
		}
		ready = true;
		if (waiting != null) speak();
	}

	private void speak() {
		SharedPreferences s = Store.prefs(c);
		String text = waiting;
		waiting = null;
		Locale l = Locale.forLanguageTag(s.getString("dictationLanguage", Shared.Defaults.DICTATION_LANGUAGE));
		if (t.setLanguage(l) < TextToSpeech.LANG_AVAILABLE) {
			host.said("Voix absente pour cette langue : installe-la dans les réglages d’Android");
			return;
		}
		if (!s.getBoolean("voiceNetwork", Shared.Defaults.VOICE_NETWORK)) {
			Voice now = t.getVoice(),
				best = null;
			Set<Voice> all = t.getVoices();
			if (now != null && now.isNetworkConnectionRequired() && all != null) {
				for (Voice v : all)
					if (
						!v.isNetworkConnectionRequired() &&
						!v.getFeatures().contains(TextToSpeech.Engine.KEY_FEATURE_NOT_INSTALLED) &&
						v.getLocale().getLanguage().equals(l.getLanguage()) &&
						(best == null || v.getQuality() > best.getQuality())
					) best = v;
				if (best == null) {
					host.said("Ce moteur n’a pas de voix sans réseau");
					return;
				}
				t.setVoice(best);
			}
		}
		t.setSpeechRate(s.getInt("voiceRate", Shared.Defaults.VOICE_RATE) / 100f);
		int max = TextToSpeech.getMaxSpeechInputLength() - 1;
		for (int i = 0, end; i < text.length(); i = end) {
			end = cut(text, i, max);
			t.speak(text.substring(i, end), i == 0 ? TextToSpeech.QUEUE_FLUSH : TextToSpeech.QUEUE_ADD, null, "t" + i);
		}
	}

	/** Where a piece of at most `max` characters ends: after a space when it has one, never inside a character. */
	static int cut(String text, int from, int max) {
		if (text.length() - from <= max) return text.length();
		int end = from + max;
		while (end > from && !Character.isWhitespace(text.charAt(end - 1))) end--;
		if (end > from) return end;
		return from + max - (Character.isHighSurrogate(text.charAt(from + max - 1)) ? 1 : 0);
	}
}
