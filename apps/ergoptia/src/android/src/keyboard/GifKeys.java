package keyboard;

import android.app.Activity;
import android.os.Handler;
import android.os.Looper;
import java.io.IOException;

/** Tries the key of a site as soon as it is given: a letter forgotten is told there, and not at the first search. */
final class GifKeys {

	private GifKeys() {}

	/** What a site says of the key the settings hold. Never called on the main thread. */
	static String tried(Activity a, Web.Source s) {
		try {
			// What everyone likes now: no word of the user leaves the phone.
			Web.search(s, Store.prefs(a), "");
			return s.name + " accepte cette clé";
		} catch (Web.Refused e) {
			if (e.code == 429) return s.name + " accepte cette clé, mais limite les recherches pour l’instant";
			return e.code >= 500
				? s.name + " ne répond pas : clé gardée, à essayer plus tard"
				: s.name + " refuse cette clé : à vérifier sur son site";
		} catch (IOException e) {
			return s.name + " ne répond pas : clé gardée, à essayer plus tard";
		}
	}

	/** Tries it on a thread of its own, and says the answer over the settings. */
	static void check(final Activity a, final Ui ui, final Web.Source s) {
		final Handler hand = new Handler(Looper.getMainLooper());
		new Thread("key") {
			@Override
			public void run() {
				final String said = tried(a, s);
				hand.post(
					new Runnable() {
						public void run() {
							if (!a.isFinishing()) ui.say(said);
						}
					}
				);
			}
		}.start();
	}
}
