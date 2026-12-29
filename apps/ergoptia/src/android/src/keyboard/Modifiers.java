package keyboard;

import android.content.SharedPreferences;
import android.os.SystemClock;
import android.view.KeyCharacterMap;
import android.view.KeyEvent;
import android.view.inputmethod.InputConnection;

/**
 * The keys of a computer that a phone lacks: Ctrl and Alt, each kept for the next key, Escape, Tab and the arrows. They
 * reach the application as key events, not as text, which is what a terminal or a remote desktop waits for.
 */
final class Modifiers {

	/** Whether their row is shown, ended by the name of a mode, and how high it is, in percent of a letter. */
	static final String ROW = "terminal",
		HEIGHT = "terminalHeight";
	static final int HEIGHT_USUAL = 80,
		HEIGHT_LEAST = 60,
		HEIGHT_MOST = 120;
	private static final int[] KEYS = {
		Board.ESCAPE,
		Board.TAB,
		Board.CTRL,
		Board.META,
		Board.LEFT,
		Board.ARROW_UP,
		Board.ARROW_DOWN,
		Board.RIGHT,
	};
	/** The keys around the middle of a keyboard cut in two, and the least room between them, in keys, that is a cut. */
	private static final String BEFORE = "KeyT",
		AFTER = "KeyY";
	private static final float CUT = .3f;
	private static final int OPTION = KeyEvent.META_ALT_ON | KeyEvent.META_ALT_LEFT_ON;
	static final int CONTROL = KeyEvent.META_CTRL_ON | KeyEvent.META_CTRL_LEFT_ON,
		SHIFTED = KeyEvent.META_SHIFT_ON | KeyEvent.META_SHIFT_LEFT_ON;

	private boolean ctrl, alt;

	// ----- The row -----

	/** Off until the user wants it; a wide screen then follows the narrow one until it has its own choice. */
	static boolean shown(SharedPreferences p, Mode mode) {
		return p.getBoolean(ROW + mode.key, mode != Mode.NARROW && shown(p, Mode.NARROW));
	}

	/** Puts the row above the others, each half over its hand when the keyboard is cut in two. */
	static void row(Board b, SharedPreferences p, Mode mode) {
		if (!shown(p, mode)) return;
		float h = Math.max(HEIGHT_LEAST, Math.min(HEIGHT_MOST, p.getInt(HEIGHT, HEIGHT_USUAL))) / 100f,
			end = b.width / 2,
			start = end;
		Board.Key before = null,
			after = null;
		for (Board.Key k : b.keys) {
			k.y += h;
			if (BEFORE.equals(k.code)) before = k;
			if (AFTER.equals(k.code)) after = k;
		}
		if (before != null && after != null && after.x - before.x - before.w > CUT) {
			end = before.x + before.w;
			start = after.x;
		}
		b.deep = b.height() + h;
		int half = KEYS.length / 2;
		for (int i = 0; i < KEYS.length; i++) {
			boolean left = i < half;
			float w = (left ? end : b.width - start) / half;
			b.key(KEYS[i], null, (left ? 0 : start) + (i % half) * w, 0, w).h = h;
		}
	}

	/** What is written on a key that has no sign, or null. */
	static String label(int kind) {
		return kind == Board.CTRL ? "Ctrl" : kind == Board.META ? "Alt" : kind == Board.ESCAPE ? "Échap" : null;
	}

	/** What stays free at each side of a text, in dp. */
	static final int MARGIN = 4;

	/** The size of the texts, the same for the three: that of the longest one when it needs less than usual. */
	static float size(android.graphics.Paint p, float usual, float room) {
		float widest = 0;
		p.setTextSize(usual);
		for (int kind : KEYS) if (label(kind) != null) widest = Math.max(widest, p.measureText(label(kind)));
		return widest > room ? (usual * room) / widest : usual;
	}

	// ----- Ctrl and Alt, for one key -----

	boolean on(int kind) {
		return kind == Board.CTRL ? ctrl : kind == Board.META && alt;
	}

	/** A second tap gives up. */
	void tap(int kind) {
		if (kind == Board.CTRL) ctrl = !ctrl;
		else alt = !alt;
	}

	boolean armed() {
		return ctrl || alt;
	}

	/** One number per way the two keys can be, for what is drawn from them. */
	int state() {
		return (ctrl ? 1 : 0) + (alt ? 2 : 0);
	}

	void clear() {
		ctrl = alt = false;
	}

	/** Sends a key, held down with Ctrl or Alt when they wait for one, which ends them. */
	void send(InputConnection c, int key, int meta) {
		boolean control = ctrl,
			option = alt;
		clear();
		if (control) emit(c, KeyEvent.ACTION_DOWN, KeyEvent.KEYCODE_CTRL_LEFT, CONTROL);
		int held = control ? CONTROL : 0;
		if (option) emit(c, KeyEvent.ACTION_DOWN, KeyEvent.KEYCODE_ALT_LEFT, held | OPTION);
		if (option) held |= OPTION;
		emit(c, KeyEvent.ACTION_DOWN, key, held | meta);
		emit(c, KeyEvent.ACTION_UP, key, held | meta);
		if (option) emit(c, KeyEvent.ACTION_UP, KeyEvent.KEYCODE_ALT_LEFT, held & ~OPTION);
		if (control) emit(c, KeyEvent.ACTION_UP, KeyEvent.KEYCODE_CTRL_LEFT, 0);
	}

	/** Sends what a key of the layout writes; a letter that no key of a computer has, « é », is not sent. */
	void send(InputConnection c, String text, boolean shift) {
		int[] key = key(text);
		if (key == null) clear();
		else send(c, key[0], key[1] | (shift ? SHIFTED : 0));
	}

	/** A key pressed and released, whatever modifiers of the screen are armed. */
	static void strike(InputConnection c, int key, int meta) {
		emit(c, KeyEvent.ACTION_DOWN, key, meta);
		emit(c, KeyEvent.ACTION_UP, key, meta);
	}

	private static void emit(InputConnection c, int action, int key, int meta) {
		long t = SystemClock.uptimeMillis();
		c.sendKeyEvent(
			new KeyEvent(
				t,
				t,
				action,
				key,
				0,
				meta,
				KeyCharacterMap.VIRTUAL_KEYBOARD,
				0,
				KeyEvent.FLAG_SOFT_KEYBOARD | KeyEvent.FLAG_KEEP_TOUCH_MODE
			)
		);
	}

	/** The key that writes a text on the keyboard Android draws from, with its Shift, or null. */
	static int[] key(String text) {
		// The sign of « ⍽? » is the last one: the space before it is only typography.
		String s = text.replace("\u00a0", "").replace("\u202f", "");
		if (s.length() != 1) return null;
		char x = Hotstrings.lower(s).charAt(0);
		if (x >= 'a' && x <= 'z') return new int[] { KeyEvent.KEYCODE_A + x - 'a', 0 };
		if (x >= '0' && x <= '9') return new int[] { KeyEvent.KEYCODE_0 + x - '0', 0 };
		if (x == ' ') return new int[] { KeyEvent.KEYCODE_SPACE, 0 };
		KeyEvent[] all = KeyCharacterMap.load(KeyCharacterMap.VIRTUAL_KEYBOARD).getEvents(new char[] { x });
		int[] found = null;
		if (all != null) for (KeyEvent e : all) {
			if (e.getAction() != KeyEvent.ACTION_DOWN || KeyEvent.isModifierKey(e.getKeyCode())) continue;
			// Two keys for one sign: a dead key and its letter.
			if (found != null || e.getKeyCode() == KeyEvent.KEYCODE_UNKNOWN) return null;
			found = new int[] { e.getKeyCode(), e.getMetaState() };
		}
		return found;
	}

	/** The key event of an action that has one, or 0. */
	static int key(int kind) {
		switch (kind) {
			case Board.ESCAPE:
				return KeyEvent.KEYCODE_ESCAPE;
			case Board.TAB:
				return KeyEvent.KEYCODE_TAB;
			case Board.LEFT:
				return KeyEvent.KEYCODE_DPAD_LEFT;
			case Board.RIGHT:
				return KeyEvent.KEYCODE_DPAD_RIGHT;
			case Board.ARROW_UP:
				return KeyEvent.KEYCODE_DPAD_UP;
			case Board.ARROW_DOWN:
				return KeyEvent.KEYCODE_DPAD_DOWN;
			case Board.BACK:
				return KeyEvent.KEYCODE_DEL;
			case Board.DELETE:
				return KeyEvent.KEYCODE_FORWARD_DEL;
			case Board.ENTER:
				return KeyEvent.KEYCODE_ENTER;
			default:
				return 0;
		}
	}

	// ----- In the settings -----

	static void settings(Ui ui, Mode mode, Act again) {
		ui.card(
			"Touches d’ordinateur",
			"Pour un terminal ou un ordinateur à distance. Ctrl et Alt valent pour la touche suivante ; un second appui y renonce."
		);
		ui.toggle(
			"Rangée Échap, Tab, Ctrl, Alt et flèches",
			"Au-dessus des autres rangées",
			ROW + mode.key,
			shown(ui.prefs, mode),
			again
		);
		if (shown(ui.prefs, mode)) ui.slider(
			"Hauteur de cette rangée",
			" %",
			HEIGHT,
			HEIGHT_USUAL,
			HEIGHT_LEAST,
			HEIGHT_MOST,
			5
		);
	}
}
