package keyboard;

import android.view.KeyEvent;
import ergopti.taphold.TapHoldData;
import java.util.Arrays;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/**
 * The keys of a physical keyboard: their name by the place Android tells (the scan code of Linux), the key event each one
 * is for an application, and what a shape of keyboard changes for the layout.
 */
final class Places {

	static final String ISO = "iso",
		ANSI = "ansi",
		APPLE = "apple",
		SPACE = "Space";
	static final String[] SHAPES = { ISO, ANSI, APPLE },
		SHAPE_NAMES = {
			"ISO : une touche entre Majuscule de gauche et Z",
			"ANSI : Majuscule de gauche touche Z",
			"Apple ISO : ces deux touches échangées",
		};
	/** The key left of 1, and the one between the left Shift and its letters. */
	private static final String CORNER = "Backquote",
		EXTRA = "IntlBackslash";
	/** Every evdev code of a keyboard key is below. */
	private static final int CODES = 256;
	private static final String[] NAMES = new String[CODES];
	/** The name of a letter, a digit or a function key ends with its number or its letter. */
	private static final String LETTER = "Key",
		DIGIT = "Digit";
	/** The other keys that write on every keyboard. */
	private static final List<String> SIGNS = Arrays.asList(
		CORNER,
		"Minus",
		"Equal",
		"BracketLeft",
		"BracketRight",
		"Backslash",
		"Semicolon",
		"Quote",
		EXTRA,
		"Comma",
		"Period",
		"Slash"
	);
	private static final Map<String, Integer> SENT = new HashMap<String, Integer>();
	/** The modifiers, with the state each puts on the keys struck under it. */
	private static final Map<String, Integer> STATES = new HashMap<String, Integer>();

	private static void put(String name, int key, int state) {
		SENT.put(name, key);
		STATES.put(name, state);
	}

	static {
		for (String s : TapHoldData.KEYS)
			NAMES[Integer.parseInt(s.substring(0, s.indexOf(' ')))] = s.substring(s.indexOf(' ') + 1);
		put("left_ctrl", KeyEvent.KEYCODE_CTRL_LEFT, KeyEvent.META_CTRL_ON | KeyEvent.META_CTRL_LEFT_ON);
		put("right_ctrl", KeyEvent.KEYCODE_CTRL_RIGHT, KeyEvent.META_CTRL_ON | KeyEvent.META_CTRL_RIGHT_ON);
		put("left_shift", KeyEvent.KEYCODE_SHIFT_LEFT, KeyEvent.META_SHIFT_ON | KeyEvent.META_SHIFT_LEFT_ON);
		put("right_shift", KeyEvent.KEYCODE_SHIFT_RIGHT, KeyEvent.META_SHIFT_ON | KeyEvent.META_SHIFT_RIGHT_ON);
		put("left_alt", KeyEvent.KEYCODE_ALT_LEFT, KeyEvent.META_ALT_ON | KeyEvent.META_ALT_LEFT_ON);
		put("alt_gr", KeyEvent.KEYCODE_ALT_RIGHT, KeyEvent.META_ALT_ON | KeyEvent.META_ALT_RIGHT_ON);
		put("win", KeyEvent.KEYCODE_META_LEFT, KeyEvent.META_META_ON | KeyEvent.META_META_LEFT_ON);
		put("MetaRight", KeyEvent.KEYCODE_META_RIGHT, KeyEvent.META_META_ON | KeyEvent.META_META_RIGHT_ON);
		Object[] others = {
			"escape",
			KeyEvent.KEYCODE_ESCAPE,
			"tab",
			KeyEvent.KEYCODE_TAB,
			"enter",
			KeyEvent.KEYCODE_ENTER,
			"space",
			KeyEvent.KEYCODE_SPACE,
			"backspace",
			KeyEvent.KEYCODE_DEL,
			"delete",
			KeyEvent.KEYCODE_FORWARD_DEL,
			"caps_lock",
			KeyEvent.KEYCODE_CAPS_LOCK,
			"context_menu",
			KeyEvent.KEYCODE_MENU,
			"ArrowLeft",
			KeyEvent.KEYCODE_DPAD_LEFT,
			"ArrowRight",
			KeyEvent.KEYCODE_DPAD_RIGHT,
			"ArrowUp",
			KeyEvent.KEYCODE_DPAD_UP,
			"ArrowDown",
			KeyEvent.KEYCODE_DPAD_DOWN,
			"Home",
			KeyEvent.KEYCODE_MOVE_HOME,
			"End",
			KeyEvent.KEYCODE_MOVE_END,
			"PageUp",
			KeyEvent.KEYCODE_PAGE_UP,
			"PageDown",
			KeyEvent.KEYCODE_PAGE_DOWN,
			"Insert",
			KeyEvent.KEYCODE_INSERT,
			// As the layer of navigation names them.
			"Escape",
			KeyEvent.KEYCODE_ESCAPE,
			"Enter",
			KeyEvent.KEYCODE_ENTER,
		};
		for (int i = 0; i < others.length; i += 2) SENT.put((String) others[i], (Integer) others[i + 1]);
		for (int i = 0; i < 12; i++) SENT.put("F" + (i + 1), KeyEvent.KEYCODE_F1 + i);
	}

	private Places() {}

	/** The name of the key at this place, or null: a key of its own, as those of the sound. */
	static String name(int scan) {
		return scan > 0 && scan < CODES ? NAMES[scan] : null;
	}

	/** The key event of a key an engine names, or 0 when it is a letter or a sign, whose event the keyboard gave. */
	static int sent(String name) {
		Integer key = SENT.get(name);
		if (key != null) return key;
		if (name.length() == LETTER.length() + 1 && name.startsWith(LETTER)) return (
			KeyEvent.KEYCODE_A + name.charAt(LETTER.length()) - 'A'
		);
		return name.startsWith(DIGIT) ? KeyEvent.KEYCODE_0 + name.charAt(DIGIT.length()) - '0' : 0;
	}

	/** Whether a key only writes: without anything on it in the layout, it does nothing rather than write another sign. */
	static boolean writes(String name) {
		return name.startsWith(LETTER) || name.startsWith(DIGIT) || SIGNS.contains(name);
	}

	static java.util.Set<String> modifiers() {
		return STATES.keySet();
	}

	/** The state of a modifier, or 0 for another key. */
	static int state(String name) {
		Integer state = STATES.get(name);
		return state == null ? 0 : state;
	}

	/** The part of a state that says the side of the modifier. */
	static int side(String modifier) {
		return (
			state(modifier) & ~(KeyEvent.META_CTRL_ON | KeyEvent.META_SHIFT_ON | KeyEvent.META_ALT_ON | KeyEvent.META_META_ON)
		);
	}

	/** The number of the suggestion a row of ten keys chooses, from 0, or -1: « Digit1 » to « Digit0 », « F1 » to « F10 ». */
	static int number(String name, boolean functions) {
		String row = functions ? "F" : DIGIT;
		if (!name.startsWith(row) || !name.substring(row.length()).matches("[0-9]+")) return -1;
		int n = Integer.parseInt(name.substring(row.length()));
		return n > KeyboardView.NUMBERS ? -1 : n == 0 ? KeyboardView.NUMBERS - 1 : n - 1;
	}

	/**
	 * The key of the layout under a key of this shape. An ANSI keyboard has no key after its left Shift: what the layout has
	 * there, often a letter, takes the corner, as in the ANSI version of Ergopti.
	 */
	static String code(String name, String shape, Layout l) {
		if (name.equals("space")) return SPACE;
		if (shape.equals(ANSI) && name.equals(CORNER) && !l.ansi && l.rows.containsKey(EXTRA)) return EXTRA;
		if (shape.equals(APPLE)) return name.equals(CORNER) ? EXTRA : name.equals(EXTRA) ? CORNER : name;
		return name;
	}
}
