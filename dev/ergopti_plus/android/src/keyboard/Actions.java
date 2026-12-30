package keyboard;

import android.app.SearchManager;
import android.content.Context;
import android.content.Intent;
import android.media.AudioManager;
import android.os.SystemClock;
import android.view.KeyEvent;
import android.view.inputmethod.InputConnection;

/**
 * The actions of the computers a phone keyboard can run too, beside those of its own keys: the media, a search of
 * the web, the settings of the system and deletions up to an end of the line. Nothing leaves the phone but what the
 * user asks the browser to search.
 */
final class Actions {

	/** The identities a gesture or a key may hold, in the order of their names. */
	static final String[] IDS = {
		"capsword",
		"deletestart",
		"deleteend",
		"search",
		"playpause",
		"nexttrack",
		"previoustrack",
		"volumeup",
		"volumedown",
		"mute",
		"systemsettings",
	};
	static final String[] NAMES = {
		"CapsWord : majuscules jusqu’à la fin du mot",
		"Effacer jusqu’au début de la ligne",
		"Supprimer jusqu’à la fin de la ligne",
		"Chercher sur le Web la sélection ou le mot",
		"Lecture ou pause",
		"Morceau suivant",
		"Morceau précédent",
		"Monter le son",
		"Baisser le son",
		"Couper ou remettre le son",
		"Réglages du téléphone",
	};
	/** How much of the line around the cursor a deletion reads at most. */
	private static final int LINE = 4000;

	private Actions() {}

	static boolean has(String id) {
		for (String a : IDS) if (a.equals(id)) return true;
		return false;
	}

	/** Whether the action changes the text, so that the history must keep what was there. */
	static boolean edits(String id) {
		return id.equals("deletestart") || id.equals("deleteend");
	}

	/** How many characters before the cursor stand on its line. */
	static int toLineStart(CharSequence before) {
		if (before == null) return 0;
		int n = before.length();
		int i = n;
		while (i > 0 && before.charAt(i - 1) != '\n') i--;
		return n - i;
	}

	/** How many characters after the cursor stand on its line. */
	static int toLineEnd(CharSequence after) {
		if (after == null) return 0;
		int i = 0;
		while (i < after.length() && after.charAt(i) != '\n') i++;
		return i;
	}

	/** What a search reads: the selection, else the word before the cursor; null when there is none. */
	static String query(CharSequence selected, String word) {
		String s = selected == null ? "" : selected.toString().trim();
		if (s.isEmpty()) s = word == null ? "" : word.trim();
		return s.isEmpty() ? null : s;
	}

	/** Runs one action of IDS but CapsWord, which the keyboard holds; `word` is the word before the cursor. */
	static void run(Context k, InputConnection c, String id, String word) {
		AudioManager audio = (AudioManager) k.getSystemService(Context.AUDIO_SERVICE);
		if (id.equals("deletestart")) {
			int n = toLineStart(c.getTextBeforeCursor(LINE, 0));
			if (n > 0) c.deleteSurroundingText(n, 0);
		} else if (id.equals("deleteend")) {
			int n = toLineEnd(c.getTextAfterCursor(LINE, 0));
			if (n > 0) c.deleteSurroundingText(0, n);
		} else if (id.equals("search")) {
			String q = query(c.getSelectedText(0), word);
			if (q != null) open(k, new Intent(Intent.ACTION_WEB_SEARCH).putExtra(SearchManager.QUERY, q));
		} else if (id.equals("systemsettings")) open(k, new Intent(android.provider.Settings.ACTION_SETTINGS));
		else if (id.equals("volumeup") || id.equals("volumedown") || id.equals("mute")) audio.adjustStreamVolume(
			AudioManager.STREAM_MUSIC,
			id.equals("volumeup")
				? AudioManager.ADJUST_RAISE
				: id.equals("volumedown")
					? AudioManager.ADJUST_LOWER
					: AudioManager.ADJUST_TOGGLE_MUTE,
			AudioManager.FLAG_SHOW_UI
		);
		else media(
			audio,
			id.equals("playpause")
				? KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE
				: id.equals("nexttrack")
					? KeyEvent.KEYCODE_MEDIA_NEXT
					: KeyEvent.KEYCODE_MEDIA_PREVIOUS
		);
	}

	private static void media(AudioManager audio, int code) {
		long now = SystemClock.uptimeMillis();
		audio.dispatchMediaKeyEvent(new KeyEvent(now, now, KeyEvent.ACTION_DOWN, code, 0));
		audio.dispatchMediaKeyEvent(new KeyEvent(now, now, KeyEvent.ACTION_UP, code, 0));
	}

	private static void open(Context k, Intent i) {
		try {
			k.startActivity(i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
		} catch (android.content.ActivityNotFoundException e) {
			android.widget.Toast.makeText(k, "Aucune application ne peut le faire", android.widget.Toast.LENGTH_SHORT).show();
		}
	}
}
