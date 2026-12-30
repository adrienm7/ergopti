package keyboard;

import android.annotation.TargetApi;
import android.app.Activity;
import android.content.Intent;
import android.os.Build;
import android.speech.RecognitionSupport;
import android.speech.RecognitionSupportCallback;
import android.speech.RecognizerIntent;
import android.speech.SpeechRecognizer;
import android.widget.TextView;

/**
 * The line of the settings that says whether this phone listens without the network, in the language chosen, and fetches
 * this language when it only has to be downloaded: Android does it, and the voice never leaves the phone then.
 */
final class Offline {

	static final String NAME = "Dictée sans réseau";
	private static final String NONE = "Absente",
		HERE = "Prête",
		SOON = "En téléchargement",
		TO_GET = "À télécharger",
		NO_LANGUAGE = "Langue absente",
		UNKNOWN = "Présente";

	private Offline() {}

	private static Intent asks(String language) {
		return new Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
			.putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
			.putExtra(RecognizerIntent.EXTRA_LANGUAGE, language);
	}

	static void row(final Activity a, Ui ui) {
		if (!Dictee.local(a)) {
			ui.row(
				NAME,
				"Android n’en offre pas sur ce téléphone : la voix passe par le moteur choisi, qui peut l’envoyer sur Internet",
				ui.text(NONE, SIZE, ui.dim, true)
			);
			return;
		}
		final String language = Store.prefs(a).getString("dictationLanguage", Shared.Defaults.DICTATION_LANGUAGE);
		final String[] state = { UNKNOWN };
		final TextView[] value = new TextView[1];
		value[0] = ui.link(
			NAME,
			"La voix reste sur le téléphone",
			UNKNOWN,
			new Act() {
				@Override
				void run() {
					if (!state[0].equals(TO_GET)) return;
					fetch(a, language);
					value[0].setText((state[0] = SOON));
				}
			}
		);
		if (Build.VERSION.SDK_INT >= 33) check(a, language, state, value[0]);
	}

	private static final float SIZE = 15;

	@TargetApi(33)
	private static void check(Activity a, String language, final String[] state, final TextView value) {
		final SpeechRecognizer r = SpeechRecognizer.createOnDeviceSpeechRecognizer(a);
		final String asked = language;
		r.checkRecognitionSupport(
			asks(language),
			a.getMainExecutor(),
			new RecognitionSupportCallback() {
				@Override
				public void onSupportResult(RecognitionSupport s) {
					value.setText(
						(state[0] = s.getInstalledOnDeviceLanguages().contains(asked)
							? HERE
							: s.getPendingOnDeviceLanguages().contains(asked)
								? SOON
								: s.getSupportedOnDeviceLanguages().contains(asked)
									? TO_GET
									: NO_LANGUAGE)
					);
					r.destroy();
				}

				@Override
				public void onError(int e) {
					// This engine tells nothing of its languages: the dictation itself will.
					r.destroy();
				}
			}
		);
	}

	private static void fetch(Activity a, String language) {
		SpeechRecognizer r = SpeechRecognizer.createOnDeviceSpeechRecognizer(a);
		r.triggerModelDownload(asks(language));
		r.destroy();
	}
}
