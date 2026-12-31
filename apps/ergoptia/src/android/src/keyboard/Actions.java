package keyboard;

import android.app.SearchManager;
import android.content.Context;
import android.content.Intent;
import android.media.AudioManager;
import android.os.SystemClock;
import android.view.KeyEvent;
import android.view.inputmethod.ExtractedText;
import android.view.inputmethod.ExtractedTextRequest;
import android.view.inputmethod.InputConnection;

/**
 * The actions of the computers a phone keyboard can run too, beside those of its own keys: the media, a search of
 * the web, the settings of the system, and what acts on a line or a paragraph. Nothing leaves the phone but what the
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
		"find",
		"selectline",
		"parens",
		"paraprev",
		"paranext",
		"pageup",
		"pagedown",
	};
	static final String[] NAMES = {
		Shared.Texts.ACTIONS_CAPS_WORD,
		Shared.Texts.ACTIONS_ERASE_TO_START,
		Shared.Texts.ACTIONS_DELETE_TO_END,
		Shared.Texts.ACTIONS_SEARCH_WEB,
		Shared.Texts.ACTIONS_PLAY_PAUSE,
		"Morceau suivant",
		"Morceau précédent",
		Shared.Texts.ACTIONS_LOUDER,
		Shared.Texts.ACTIONS_QUIETER,
		Shared.Texts.ACTIONS_MUTE,
		Shared.Texts.ACTIONS_SYSTEM_SETTINGS,
		Shared.Texts.ACTIONS_FIND,
		Shared.Texts.ACTIONS_SELECT_LINE,
		Shared.Texts.ACTIONS_WRAP_LINE,
		"Paragraphe précédent",
		"Paragraphe suivant",
		"Page précédente",
		"Page suivante",
	};
	/** How much of the text on each side of the cursor is read at most, to find the end of its line. */
	private static final int LINE = 4000;

	private Actions() {}

	static boolean has(String id) {
		for (String a : IDS) if (a.equals(id)) return true;
		return false;
	}

	/** Whether the action changes the text, so that the history must keep what was there. */
	static boolean edits(String id) {
		return id.equals("deletestart") || id.equals("deleteend") || id.equals("parens");
	}

	/** The key and the modifiers of an action that is only a shortcut of the applications, or null. */
	static int[] keys(String id) {
		if (id.equals("pageup")) return new int[] { KeyEvent.KEYCODE_PAGE_UP, 0 };
		if (id.equals("pagedown")) return new int[] { KeyEvent.KEYCODE_PAGE_DOWN, 0 };
		return id.equals("find") ? new int[] { KeyEvent.KEYCODE_F, Modifiers.CONTROL } : null;
	}

	/** How many characters before the cursor stand on its line. */
	static int toLineStart(CharSequence before) {
		if (before == null) return 0;
		int n = before.length();
		int i = n;
		while (i > 0 && before.charAt(i - 1) != '\n') i--;
		// The application cuts where it was told to, even in the middle of an emoji.
		if (i == 0 && n > 0 && Character.isLowSurrogate(before.charAt(0))) i++;
		return n - i;
	}

	/** How many characters after the cursor stand on its line. */
	static int toLineEnd(CharSequence after) {
		if (after == null) return 0;
		int i = 0;
		while (i < after.length() && after.charAt(i) != '\n') i++;
		if (i > 0 && i == after.length() && Character.isHighSurrogate(after.charAt(i - 1))) i--;
		return i;
	}

	/** Where the selection stands in the whole text, its start first, or null when the application does not tell. */
	private static int[] selection(InputConnection c) {
		ExtractedText t = c.getExtractedText(new ExtractedTextRequest(), 0);
		if (t == null || t.selectionStart < 0 || t.selectionEnd < 0) return null;
		return new int[] {
			t.startOffset + Math.min(t.selectionStart, t.selectionEnd),
			t.startOffset + Math.max(t.selectionStart, t.selectionEnd),
		};
	}

	/** Selects every line the selection touches; a terminal that tells nothing of its text gets the keys of a computer. */
	private static boolean line(InputConnection c) {
		int[] s = selection(c);
		if (s == null) {
			Modifiers.strike(c, KeyEvent.KEYCODE_MOVE_HOME, 0);
			Modifiers.strike(c, KeyEvent.KEYCODE_MOVE_END, Modifiers.SHIFTED);
			return false;
		}
		return c.setSelection(
			s[0] - toLineStart(c.getTextBeforeCursor(LINE, 0)),
			s[1] + toLineEnd(c.getTextAfterCursor(LINE, 0))
		);
	}

	/** Puts parentheses around the line, then goes to its start, as the computers do. */
	private static void parentheses(InputConnection c) {
		if (selection(c) == null) {
			Modifiers.strike(c, KeyEvent.KEYCODE_MOVE_HOME, 0);
			c.commitText(PARENTHESES.left, 1);
			Modifiers.strike(c, KeyEvent.KEYCODE_MOVE_END, 0);
			c.commitText(PARENTHESES.right, 1);
			Modifiers.strike(c, KeyEvent.KEYCODE_MOVE_HOME, 0);
			return;
		}
		line(c);
		if (!PARENTHESES.around(c)) return;
		int start = selection(c)[0] - toLineStart(c.getTextBeforeCursor(LINE, 0));
		c.setSelection(start, start);
	}

	private static final Wrap PARENTHESES = Needs.wrap("(");

	/** Goes to the start of the paragraph, or of the one before when it is there already; or to the start of the next. */
	private static void paragraph(InputConnection c, boolean back) {
		int[] s = selection(c);
		if (s == null) {
			Modifiers.strike(c, back ? KeyEvent.KEYCODE_DPAD_UP : KeyEvent.KEYCODE_DPAD_DOWN, Modifiers.CONTROL);
			return;
		}
		CharSequence t = back ? c.getTextBeforeCursor(LINE, 0) : c.getTextAfterCursor(LINE, 0);
		int length = t == null ? 0 : t.length(),
			n = back ? toLineStart(t) : toLineEnd(t);
		if (back && n == 0 && length > 0) n = 1 + toLineStart(t.subSequence(0, length - 1));
		else if (!back && n < length && t.charAt(n) == '\n') n++;
		int at = back ? s[0] - n : s[1] + n;
		c.setSelection(at, at);
	}

	/** What a search reads: the selection, else the word before the cursor; null when there is none. */
	static String query(CharSequence selected, String word) {
		String s = selected == null ? "" : selected.toString().trim();
		if (s.isEmpty()) s = word == null ? "" : word.trim();
		return s.isEmpty() ? null : s;
	}

	/** Opens what the user gave to an action, an application or a link; whether it did. */
	static boolean open(Context k, String action) {
		String given = Needs.given(action);
		return open(
			k,
			Needs.id(action).equals(Needs.APP) ? Needs.opening(k, given) : new Intent(Intent.ACTION_VIEW, Needs.link(given))
		);
	}

	/** Runs one action of IDS but CapsWord and those of keys(), which the keyboard holds; `word` is the word before the cursor. */
	static void run(Context k, InputConnection c, String id, String word) {
		AudioManager audio = (AudioManager) k.getSystemService(Context.AUDIO_SERVICE);
		if (id.equals("deletestart")) {
			int n = toLineStart(c.getTextBeforeCursor(LINE, 0));
			if (n > 0) c.deleteSurroundingText(n, 0);
		} else if (id.equals("deleteend")) {
			int n = toLineEnd(c.getTextAfterCursor(LINE, 0));
			if (n > 0) c.deleteSurroundingText(0, n);
		} else if (id.equals("selectline")) line(c);
		else if (id.equals("parens")) parentheses(c);
		else if (id.equals("paraprev") || id.equals("paranext")) paragraph(c, id.equals("paraprev"));
		else if (id.equals("search")) {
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

	/** @param i What to open; null for an application that is gone. */
	private static boolean open(Context k, Intent i) {
		try {
			if (i == null) throw new android.content.ActivityNotFoundException();
			k.startActivity(i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
			return true;
		} catch (android.content.ActivityNotFoundException e) {
			android.widget.Toast.makeText(k, Shared.Texts.ACTIONS_NOBODY_CAN, android.widget.Toast.LENGTH_SHORT).show();
			return false;
		}
	}
}
