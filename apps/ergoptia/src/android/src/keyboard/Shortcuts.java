package keyboard;

import android.content.Context;
import android.content.SharedPreferences;
import android.view.KeyEvent;
import ergopti.shortcuts.ReleaseChord;
import ergopti.taphold.TapHoldData;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;

/**
 * The shortcuts of a physical keyboard that run an action of the keyboard instead of reaching the application: Ctrl or
 * Alt with a key, or two modifiers pressed and released together. None is there until the user makes one.
 */
final class Shortcuts {

	static final String ON = "shortcuts",
		KEY = "combo_";
	private static final String WITH = ":",
		CTRL = "ctrl",
		SHIFT = "shift",
		ALT = "alt",
		AND = "+";
	/** What is held while a key is struck, in the order a shortcut names it. */
	static final String[] HELD = {
		CTRL,
		ALT,
		CTRL + AND + SHIFT,
		ALT + AND + SHIFT,
		CTRL + AND + ALT,
		CTRL + AND + ALT + AND + SHIFT,
	};
	private static final String[] HELD_NAMES = Shared.Texts.SHORTCUTS_HELD;
	/** Two modifiers together, without another key: those of one side win over those of either. */
	static final String[] PAIRS = {
		CTRL + AND + SHIFT,
		CTRL + AND + ALT,
		ALT + AND + SHIFT,
		SHIFT + AND + SHIFT,
		CTRL + AND + CTRL,
		"left_" + CTRL + AND + "left_" + SHIFT,
		"left_" + CTRL + AND + "right_" + SHIFT,
	};
	private static final String[] PAIR_NAMES = Shared.Texts.SHORTCUTS_PAIRS;
	/** The keys that write nothing and may follow Ctrl or Alt; the letters, the digits and the signs come before. */
	private static final String[] OTHERS = Shared.Tuning.SHORTCUTS_KEYS;
	private static final String[] OTHER_NAMES = Shared.Texts.SHORTCUTS_KEYS;

	private Shortcuts() {}

	static boolean on(SharedPreferences p) {
		return p.getBoolean(ON, Shared.Defaults.SHORTCUTS);
	}

	// ----- What a keyboard strikes -----

	/** The action of a key struck with these modifiers, or null when it is the application's. */
	static String struck(SharedPreferences p, String name, int state) {
		String held = held(state);
		return held == null || !on(p) ? null : action(p, setting(held, name));
	}

	/** Every two modifiers that have an action when they are pressed and released together. */
	static ReleaseChord pairs(SharedPreferences p) {
		List<List<String>> pairs = new ArrayList<List<String>>();
		for (String a : Places.modifiers())
			for (String b : Places.modifiers())
				if (a.compareTo(b) < 0 && together(p, a, b) != null) pairs.add(Arrays.asList(a, b));
		return new ReleaseChord(pairs, TapHoldData.LONE_TAP_MAX_MS);
	}

	/** The action of two modifiers pressed and released together, or null. */
	static String together(SharedPreferences p, String one, String other) {
		if (!on(p)) return null;
		String a = plain(one),
			b = plain(other);
		for (String pair : new String[] { one + AND + other, other + AND + one, a + AND + b, b + AND + a }) {
			String action = action(p, setting(pair, ""));
			if (action != null) return action;
		}
		return null;
	}

	private static String action(SharedPreferences p, String setting) {
		String action = p.getString(setting, Gestes.NONE);
		return action.equals(Gestes.NONE) ? null : action;
	}

	/** A modifier without its side; AltGr and the key of the system keep their names, which no shortcut has. */
	private static String plain(String modifier) {
		return modifier.replace("left_", "").replace("right_", "");
	}

	/** The modifiers of a state, or null when they make no shortcut: AltGr writes, and Android keeps the system key. */
	private static String held(int state) {
		if ((state & (KeyEvent.META_ALT_RIGHT_ON | KeyEvent.META_META_ON)) != 0) return null;
		boolean ctrl = (state & KeyEvent.META_CTRL_ON) != 0,
			alt = (state & KeyEvent.META_ALT_ON) != 0;
		if (!ctrl && !alt) return null;
		String held = ctrl && alt ? CTRL + AND + ALT : ctrl ? CTRL : ALT;
		return (state & KeyEvent.META_SHIFT_ON) != 0 ? held + AND + SHIFT : held;
	}

	// ----- What the user made -----

	/** The setting of a shortcut; an empty key for two modifiers together. */
	static String setting(String held, String key) {
		return KEY + held + WITH + key;
	}

	/** The keys a shortcut may have, as they stand on a keyboard, then those that write nothing. */
	private static List<String> keys() {
		List<String> all = new ArrayList<String>();
		for (String k : TapHoldData.KEYS) {
			String name = k.substring(k.indexOf(' ') + 1);
			if (Places.writes(name)) all.add(name);
		}
		all.addAll(Arrays.asList(OTHERS));
		for (String k : TapHoldData.KEYS) if (k.matches("[0-9]+ F[0-9]+")) all.add(k.substring(k.indexOf(' ') + 1));
		return all;
	}

	/** Whether this is the setting of a shortcut the page can show. */
	static boolean isKey(String setting) {
		int at = setting.indexOf(WITH);
		if (!setting.startsWith(KEY) || at < 0) return false;
		String held = setting.substring(KEY.length(), at),
			key = setting.substring(at + 1);
		return key.isEmpty()
			? Arrays.asList(PAIRS).contains(held)
			: Arrays.asList(HELD).contains(held) && keys().contains(key);
	}

	/** How a key reads: what it writes in the layout of the screen, or its name. */
	private static String name(String key, Layout l) {
		int other = Arrays.asList(OTHERS).indexOf(key);
		if (other >= 0) return OTHER_NAMES[other];
		String v = Places.writes(key) ? l.at(key, 0) : null;
		return v == null ? key : Hotstrings.upper(l.show(v));
	}

	private static String said(String setting, Layout l) {
		String held = setting.substring(KEY.length(), setting.indexOf(WITH)),
			key = setting.substring(setting.indexOf(WITH) + 1);
		if (key.isEmpty()) return PAIR_NAMES[Arrays.asList(PAIRS).indexOf(held)];
		return HELD_NAMES[Arrays.asList(HELD).indexOf(held)] + " + " + name(key, l);
	}

	/** Every shortcut made, those of a key first, in the order of the lists. */
	private static List<String> made(SharedPreferences p) {
		Map<String, ?> all = p.getAll();
		List<String> made = new ArrayList<String>(),
			keys = keys();
		for (String held : HELD)
			for (String key : keys) if (all.containsKey(setting(held, key))) made.add(setting(held, key));
		for (String pair : PAIRS) if (all.containsKey(setting(pair, ""))) made.add(setting(pair, ""));
		return made;
	}

	/** What every shortcut of a key counts as in one struck several times or in a row: the step it begins with. */
	static Set<String> steps(Context c) {
		SharedPreferences p = Store.prefs(c);
		Set<String> all = new HashSet<String>();
		for (String setting : made(p)) {
			String step = step(c, setting);
			if (step != null && !p.getString(setting, Gestes.NONE).equals(Gestes.NONE)) all.add(step);
		}
		return all;
	}

	/** The step of the key of a shortcut, or null when none can name it. */
	private static String step(Context c, String setting) {
		String held = setting.substring(KEY.length(), setting.indexOf(WITH)),
			key = setting.substring(setting.indexOf(WITH) + 1);
		int code = key.isEmpty() ? 0 : Places.sent(key);
		// Escape ends one: it never begins any.
		if (code == 0 || code == KeyEvent.KEYCODE_ESCAPE) return null;
		int[] letter = Places.writes(key) ? Physical.letter(Store.prefs(c), Store.layout(c), key) : null;
		int state = 0;
		for (String m : held.split("\\" + AND))
			state |= m.equals(CTRL) ? KeyEvent.META_CTRL_ON : m.equals(ALT) ? KeyEvent.META_ALT_ON : KeyEvent.META_SHIFT_ON;
		return Strikes.step(letter == null ? code : letter[0], state);
	}

	/** One line for each shortcut, and what makes another. */
	static void rows(final Ui ui, final Act again) {
		Layout l = Store.layout(ui.a);
		for (String setting : made(ui.prefs)) line(ui, said(setting, l), setting, again);
		ui.button(
			Shared.Texts.SHORTCUTS_ADD,
			false,
			new Act() {
				void run() {
					make(ui, again);
				}
			}
		);
	}

	/** The line of a shortcut, whose action changes and which goes. */
	static void line(final Ui ui, final String name, final String setting, final Act again) {
		ui.link(
			name,
			"",
			Gestes.name(ui.a, ui.prefs.getString(setting, Gestes.NONE)),
			new Act() {
				void run() {
					ActionPick.manage(
						ui,
						name,
						new String[] { "Changer l’action", Shared.Texts.SHORTCUTS_REMOVE },
						new Act[] {
							new Act() {
								void run() {
									action(ui, name, setting, again);
								}
							},
							new Act() {
								void run() {
									ui.prefs.edit().remove(setting).apply();
									again.run();
								}
							},
						}
					);
				}
			}
		);
	}

	private static void make(final Ui ui, final Act again) {
		String[] names = new String[HELD.length + PAIRS.length];
		for (int i = 0; i < HELD.length; i++) names[i] = HELD_NAMES[i] + " + une touche";
		System.arraycopy(PAIR_NAMES, 0, names, HELD.length, PAIRS.length);
		ActionPick.list(
			ui,
			"Touches maintenues",
			names,
			new ActionPick.Item() {
				void chosen(int i) {
					if (i < HELD.length) key(ui, i, again);
					else action(ui, PAIR_NAMES[i - HELD.length], setting(PAIRS[i - HELD.length], ""), again);
				}
			}
		);
	}

	private static void key(final Ui ui, final int held, final Act again) {
		final List<String> keys = keys();
		final Layout l = Store.layout(ui.a);
		String[] names = new String[keys.size()];
		for (int i = 0; i < names.length; i++) names[i] = name(keys.get(i), l);
		ActionPick.list(
			ui,
			HELD_NAMES[held] + " +",
			names,
			new ActionPick.Item() {
				void chosen(int i) {
					String setting = setting(HELD[held], keys.get(i)),
						refused = ui.prefs.contains(setting) ? null : Strikes.refusedOnce(ui.a, step(ui.a, setting));
					if (refused != null) ui.say(refused);
					else action(ui, said(setting, l), setting, again);
				}
			}
		);
	}

	/** Asks for what a shortcut does, then keeps it. */
	static void action(final Ui ui, String title, final String setting, final Act again) {
		ActionPick.open(
			ui,
			title,
			Gestes.IDS,
			Gestes.NAMES,
			ui.prefs.getString(setting, Gestes.NONE),
			new ActionPick.Chosen() {
				void chosen(String action) {
					ui.prefs.edit().putString(setting, action).apply();
					again.run();
				}
			}
		);
	}
}
