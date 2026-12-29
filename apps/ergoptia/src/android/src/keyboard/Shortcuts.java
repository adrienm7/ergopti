package keyboard;

import android.content.SharedPreferences;
import android.view.KeyEvent;
import ergopti.taphold.TapHoldData;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.Map;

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
	private static final String[] HELD_NAMES = {
		"Ctrl",
		"Alt",
		"Ctrl + Maj",
		"Alt + Maj",
		"Ctrl + Alt",
		"Ctrl + Alt + Maj",
	};
	/** Two modifiers together, without another key. */
	static final String[] PAIRS = {
		CTRL + AND + SHIFT,
		CTRL + AND + ALT,
		ALT + AND + SHIFT,
		SHIFT + AND + SHIFT,
		CTRL + AND + CTRL,
	};
	private static final String[] PAIR_NAMES = {
		"Ctrl et Majuscule ensemble",
		"Ctrl et Alt ensemble",
		"Alt et Majuscule ensemble",
		"Les deux Majuscules ensemble",
		"Les deux Ctrl ensemble",
	};
	/** The keys that write nothing and may follow Ctrl or Alt; the letters, the digits and the signs come before. */
	private static final String[] OTHERS = {
		"space",
		"enter",
		"backspace",
		"delete",
		"tab",
		"escape",
		"ArrowLeft",
		"ArrowRight",
		"ArrowUp",
		"ArrowDown",
		"Home",
		"End",
		"PageUp",
		"PageDown",
	};
	private static final String[] OTHER_NAMES = {
		"Espace",
		"Entrée",
		"Retour arrière",
		"Suppr",
		"Tab",
		"Échap",
		"←",
		"→",
		"↑",
		"↓",
		"Début",
		"Fin",
		"Page préc.",
		"Page suiv.",
	};

	private Shortcuts() {}

	static boolean on(SharedPreferences p) {
		return p.getBoolean(ON, true);
	}

	// ----- What a keyboard strikes -----

	/** The action of a key struck with these modifiers, or null when it is the application's. */
	static String struck(SharedPreferences p, String name, int state) {
		String held = held(state);
		return held == null || !on(p) ? null : action(p, setting(held, name));
	}

	/** The action of two modifiers pressed and released together, or null. */
	static String together(SharedPreferences p, String one, String other) {
		if (!on(p)) return null;
		String a = plain(one),
			b = plain(other);
		String action = action(p, setting(a + AND + b, ""));
		return action != null ? action : action(p, setting(b + AND + a, ""));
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

	/** One line for each shortcut, and what makes another. */
	static void rows(final Ui ui, final Act again) {
		final SharedPreferences p = ui.prefs;
		Layout l = Store.layout(ui.a);
		for (final String setting : made(p)) {
			final String name = said(setting, l),
				action = p.getString(setting, Gestes.NONE);
			ui.link(
				name,
				"",
				Gestes.name(ui.a, action),
				new Act() {
					void run() {
						ActionPick.manage(
							ui,
							name,
							new String[] { "Changer l’action", "Retirer ce raccourci" },
							new Act[] {
								new Act() {
									void run() {
										action(ui, name, setting, again);
									}
								},
								new Act() {
									void run() {
										p.edit().remove(setting).apply();
										again.run();
									}
								},
							}
						);
					}
				}
			);
		}
		ui.button(
			"Ajouter un raccourci",
			false,
			new Act() {
				void run() {
					make(ui, again);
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
					String setting = setting(HELD[held], keys.get(i));
					action(ui, said(setting, l), setting, again);
				}
			}
		);
	}

	private static void action(final Ui ui, String title, final String setting, final Act again) {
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
