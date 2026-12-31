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
import java.util.Arrays;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/**
 * The actions of the computers a phone keyboard can run too, beside those of its own keys: the media, a search of
 * the web, the settings of the system, and what acts on a line or a paragraph. Nothing leaves the phone but what the
 * user asks the browser to search.
 */
final class Actions {

	/** The identities a gesture or a key may hold beside those both phones share, in the order of their names. */
	static final String[] IDS = {
		"capsword",
		"search",
		"playpause",
		"nexttrack",
		"previoustrack",
		"systemsettings",
		"find",
		"parens",
		"pageup",
		"pagedown",
	};
	static final String[] NAMES = {
		Shared.Texts.ACTIONS_CAPS_WORD,
		Shared.Texts.ACTIONS_SEARCH_WEB,
		Shared.Texts.ACTIONS_PLAY_PAUSE,
		"Morceau suivant",
		"Morceau précédent",
		Shared.Texts.ACTIONS_SYSTEM_SETTINGS,
		Shared.Texts.ACTIONS_FIND,
		Shared.Texts.ACTIONS_WRAP_LINE,
		"Page précédente",
		"Page suivante",
	};
	/** Those of the layers of the computers, whose names both phones share. */
	private static final List<String> SOUNDS = Arrays.asList("volumeup", "volumedown", "mute");
	/** How much of the text on each side of the cursor is read at most, to find the end of its line. */
	private static final int LINE = 4000;

	/** The actions that every field does by a key, with its modifiers. */
	private static final Map<String, int[]> KEYS = new HashMap<String, int[]>();

	static {
		int control = Modifiers.CONTROL,
			shift = Modifiers.SHIFTED;
		KEYS.put("pageup", new int[] { KeyEvent.KEYCODE_PAGE_UP, 0 });
		KEYS.put("pagedown", new int[] { KeyEvent.KEYCODE_PAGE_DOWN, 0 });
		KEYS.put("find", new int[] { KeyEvent.KEYCODE_F, control });
		KEYS.put("escape", new int[] { KeyEvent.KEYCODE_ESCAPE, 0 });
		KEYS.put("backtab", new int[] { KeyEvent.KEYCODE_TAB, shift });
		KEYS.put("wordleft", new int[] { KeyEvent.KEYCODE_DPAD_LEFT, control });
		KEYS.put("wordright", new int[] { KeyEvent.KEYCODE_DPAD_RIGHT, control });
		KEYS.put("start", new int[] { KeyEvent.KEYCODE_MOVE_HOME, 0 });
		KEYS.put("end", new int[] { KeyEvent.KEYCODE_MOVE_END, 0 });
		KEYS.put("docstart", new int[] { KeyEvent.KEYCODE_MOVE_HOME, control });
		KEYS.put("docend", new int[] { KeyEvent.KEYCODE_MOVE_END, control });
		KEYS.put("selectleft", new int[] { KeyEvent.KEYCODE_DPAD_LEFT, shift });
		KEYS.put("selectright", new int[] { KeyEvent.KEYCODE_DPAD_RIGHT, shift });
		KEYS.put("selectup", new int[] { KeyEvent.KEYCODE_DPAD_UP, shift });
		KEYS.put("selectdown", new int[] { KeyEvent.KEYCODE_DPAD_DOWN, shift });
		KEYS.put("selectwordleft", new int[] { KeyEvent.KEYCODE_DPAD_LEFT, control | shift });
		KEYS.put("selectwordright", new int[] { KeyEvent.KEYCODE_DPAD_RIGHT, control | shift });
		KEYS.put("selectstart", new int[] { KeyEvent.KEYCODE_MOVE_HOME, shift });
		KEYS.put("selectend", new int[] { KeyEvent.KEYCODE_MOVE_END, shift });
		KEYS.put("selectdocstart", new int[] { KeyEvent.KEYCODE_MOVE_HOME, control | shift });
		KEYS.put("selectdocend", new int[] { KeyEvent.KEYCODE_MOVE_END, control | shift });
	}

	private Actions() {}

	/** Whether run() or keys() does it. */
	static boolean has(String id) {
		if (edits(id) || KEYS.containsKey(id) || reaches(id) || SOUNDS.contains(id)) return true;
		for (String a : IDS) if (a.equals(id)) return true;
		return false;
	}

	/** Whether the action goes to, or selects, a line or a paragraph that is found in the text around the cursor. */
	private static boolean reaches(String id) {
		return id.startsWith("para") || id.startsWith("selectpara") || id.equals("selectline");
	}

	/** Whether the action changes the text, so that the history must keep what was there. */
	static boolean edits(String id) {
		return id.equals("deletestart") || id.equals("deleteend") || id.equals("parens") || LineEdit.has(id);
	}

	/** The key and the modifiers of an action that is only a shortcut of the applications, or null. */
	static int[] keys(String id) {
		return KEYS.get(id);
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

	/** Moves the free end of the selection by a paragraph; the end where the selection began stays. */
	private static void extend(InputConnection c, boolean back) {
		ExtractedText t = c.getExtractedText(new ExtractedTextRequest(), 0);
		if (t == null || t.text == null || t.selectionStart < 0 || t.selectionEnd < 0) {
			Modifiers.strike(
				c,
				back ? KeyEvent.KEYCODE_DPAD_UP : KeyEvent.KEYCODE_DPAD_DOWN,
				Modifiers.CONTROL | Modifiers.SHIFTED
			);
			return;
		}
		int at = Math.min(t.selectionEnd, t.text.length()),
			to;
		if (back) {
			to = at - toLineStart(t.text.subSequence(0, at));
			if (to == at && at > 0) to = at - 1 - toLineStart(t.text.subSequence(0, at - 1));
		} else {
			to = at + toLineEnd(t.text.subSequence(at, t.text.length()));
			if (to < t.text.length()) to++;
		}
		c.setSelection(t.startOffset + t.selectionStart, t.startOffset + to);
	}

	/** Selects the lines around the cursor up to an empty one on each side. */
	private static void block(InputConnection c) {
		int[] s = selection(c);
		if (s == null) {
			line(c);
			return;
		}
		String before = around(c.getTextBeforeCursor(LINE, 0)),
			after = around(c.getTextAfterCursor(LINE, 0));
		int start = toLineStart(before),
			end = toLineEnd(after);
		for (int n; start < before.length(); start += 1 + n) {
			n = toLineStart(before.substring(0, before.length() - start - 1));
			if (n == 0) break;
		}
		for (int n; end < after.length(); end += 1 + n) {
			n = toLineEnd(after.substring(end + 1));
			if (n == 0) break;
		}
		c.setSelection(s[0] - start, s[1] + end);
	}

	private static String around(CharSequence text) {
		return text == null ? "" : text.toString();
	}

	/** Moves, copies or opens the line; an application that tells nothing of its text gets the keys of a computer. */
	private static void lines(InputConnection c, String id) {
		int[] s = selection(c);
		if (s == null) {
			if (id.equals(LineEdit.BELOW)) {
				Modifiers.strike(c, KeyEvent.KEYCODE_MOVE_END, 0);
				Modifiers.strike(c, KeyEvent.KEYCODE_ENTER, 0);
				return;
			}
			boolean copies = id.equals(LineEdit.COPY_UP) || id.equals(LineEdit.COPY_DOWN),
				up = id.equals(LineEdit.UP) || id.equals(LineEdit.COPY_UP);
			int alt = KeyEvent.META_ALT_ON | KeyEvent.META_ALT_LEFT_ON;
			Modifiers.strike(
				c,
				up ? KeyEvent.KEYCODE_DPAD_UP : KeyEvent.KEYCODE_DPAD_DOWN,
				copies ? alt | Modifiers.SHIFTED : alt
			);
			return;
		}
		if (s[0] != s[1]) c.setSelection(s[1], s[1]);
		LineEdit edit = LineEdit.of(id, around(c.getTextBeforeCursor(LINE, 0)), around(c.getTextAfterCursor(LINE, 0)));
		if (edit != null) edit.run(c, s[1]);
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

	/** Runs one action that has() knows but CapsWord and those of keys(), which the keyboard holds; `word` is the word before the cursor. */
	static void run(Context k, InputConnection c, String id, String word) {
		AudioManager audio = (AudioManager) k.getSystemService(Context.AUDIO_SERVICE);
		if (id.equals("deletestart")) {
			int n = toLineStart(c.getTextBeforeCursor(LINE, 0));
			if (n > 0) c.deleteSurroundingText(n, 0);
		} else if (id.equals("deleteend")) {
			int n = toLineEnd(c.getTextAfterCursor(LINE, 0));
			if (n > 0) c.deleteSurroundingText(0, n);
		} else if (id.equals("selectline")) line(c);
		else if (id.equals("selectpara")) block(c);
		else if (id.equals("selectparaprev") || id.equals("selectparanext")) extend(c, id.equals("selectparaprev"));
		else if (LineEdit.has(id)) lines(c, id);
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
