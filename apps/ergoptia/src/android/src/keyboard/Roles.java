package keyboard;

import android.content.Context;
import android.content.SharedPreferences;
import ergopti.taphold.Binding;
import ergopti.taphold.TapHoldData;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/** What the user wants of the keys with two roles of a physical keyboard, and of the layer of navigation they may hold. */
final class Roles {

	/** Whether the keys have two roles; how long a press is still a tap; how long the capital of one letter waits. */
	static final String ON = "roles",
		TIME = "rolesTime",
		ONCE = "rolesOnce";
	private static final String KEY = "role_",
		TAP = "_tap",
		HOLD = "_hold";
	/** The number of the second and of the third press, and the row of settings of each: tapped, or held after taps. */
	private static final int SECOND_PRESS = 2,
		THIRD_PRESS = 3;
	static final int[] PRESSES = { SECOND_PRESS, THIRD_PRESS };
	/** What a hold after taps is without a choice: nothing of its own. */
	static final String NOTHING = "";
	private static final int SECOND = 1000;
	/** A key left as it is, and the one layer there is. */
	static final String ITSELF = "itself",
		NAV = "nav";
	/** The key of the system: Android keeps its shortcuts before the keyboard hears of them. */
	private static final String SYSTEM = "win";
	/** The one action the gestures do not have. */
	static final String PLAIN = "paste_plain";
	/** The keys, as the settings name them. */
	static final String[] KEYS = keys();
	static final String[] KEY_NAMES = {
		"Échap",
		"Tab",
		"Verr. Maj",
		"Majuscule de gauche",
		"Ctrl de gauche",
		"Alt de gauche",
		"Espace",
		"AltGr",
		"Ctrl de droite",
		"Menu",
		"Majuscule de droite",
		"Entrée",
		"Retour arrière",
		"Suppr",
	};
	/** What a tap may be before the actions of the keyboard: a key, or the capital of one letter. */
	private static final String[] FIRST = {
		ITSELF,
		"none",
		"one_shot_shift",
		"escape",
		"enter",
		"tab",
		"backspace",
		"delete",
		"space",
		"caps_lock",
		PLAIN,
	};
	private static final String[] FIRST_NAMES = {
		"La touche elle-même",
		"Rien",
		"Majuscule pour une lettre",
		"Échap",
		"Entrée",
		"Tabulation",
		"Retour arrière",
		"Suppr",
		"Espace",
		"Verrouiller les majuscules",
		"Coller sans mise en forme",
	};
	static final String[] TAPS = taps(FIRST, Gestes.IDS),
		TAP_NAMES = taps(FIRST_NAMES, Gestes.NAMES);
	static final String[] HOLDS = { ITSELF, "ctrl", "shift", "alt", "alt_gr", "ctrl+shift", "ctrl+alt", NAV },
		HOLD_NAMES = {
			"Rien de plus",
			"Ctrl",
			"Majuscule",
			"Alt",
			"AltGr",
			"Ctrl et Majuscule",
			"Ctrl et Alt",
			"Couche de navigation",
		};

	private Roles() {}

	private static String[] keys() {
		List<String> l = new ArrayList<String>(TapHoldData.IDS);
		l.remove(SYSTEM);
		return l.toArray(new String[0]);
	}

	/** The actions of the gestures, without those a key above already does. */
	private static String[] taps(String[] first, String[] actions) {
		List<String> done = Arrays.asList(Gestes.NONE, "back", "delete", "enter", "tab", "lock", "escape", PLAIN);
		List<String> l = new ArrayList<String>(Arrays.asList(first));
		for (int i = 0; i < Gestes.IDS.length; i++) if (!done.contains(Gestes.IDS[i])) l.add(actions[i]);
		return l.toArray(new String[0]);
	}

	static String tapKey(String id) {
		return KEY + id + TAP;
	}

	static String holdKey(String id) {
		return KEY + id + HOLD;
	}

	/** The setting of what several taps do, or of what the key holds after some. */
	static String againKey(String id, int press, boolean hold) {
		return KEY + id + (hold ? HOLD : TAP) + press;
	}

	/** What the computers advise for several taps, or nothing. */
	static String advisedAgain(String id, int press, boolean hold) {
		String start = id + (hold ? " hold " : " tap ") + press + " ";
		for (String s : TapHoldData.PRESET_DANCES) if (s.startsWith(start)) return s.substring(start.length());
		return NOTHING;
	}

	/** What several taps do until the user chooses: a key whose tap or hold was changed keeps nothing of what was advised. */
	static String shownAgain(SharedPreferences p, String id, int press, boolean hold) {
		return p.contains(tapKey(id)) || p.contains(holdKey(id)) ? NOTHING : advisedAgain(id, press, hold);
	}

	private static Map<Integer, String> again(SharedPreferences p, String id, boolean hold) {
		Map<Integer, String> all = new HashMap<Integer, String>();
		for (int press : PRESSES) {
			String what = p.getString(againKey(id, press, hold), shownAgain(p, id, press, hold));
			if (!what.equals(NOTHING)) all.put(press, what);
		}
		return all;
	}

	/** The choices for several taps and for a hold after some: the same, with nothing first and without the key itself. */
	static final String[] TAPS_AGAIN = after(TAPS, NOTHING),
		TAP_AGAIN_NAMES = after(TAP_NAMES, "Rien de plus"),
		HOLDS_AGAIN = after(HOLDS, NOTHING),
		HOLD_AGAIN_NAMES = after(HOLD_NAMES, "Rien de plus");

	private static String[] after(String[] all, String first) {
		String[] r = all.clone();
		r[0] = first;
		return r;
	}

	/** What the computers advise for a key, as far as a phone has it: Android alone changes of window. */
	static String advised(String id, boolean hold) {
		for (String s : TapHoldData.PRESET) {
			String[] f = s.split(" ", -1);
			if (!f[0].equals(id) || !Arrays.asList(TAPS).contains(f[1])) continue;
			return !hold ? f[1] : f[2].isEmpty() ? f[3] : f[2];
		}
		return ITSELF;
	}

	static String tap(SharedPreferences p, String id) {
		return p.getString(tapKey(id), advised(id, false));
	}

	static String hold(SharedPreferences p, String id) {
		return p.getString(holdKey(id), advised(id, true));
	}

	/** Every key with a second role, ready for the engine; none while they are off. */
	static Map<String, Binding> bindings(SharedPreferences p) {
		Map<String, Binding> all = new HashMap<String, Binding>();
		if (!p.getBoolean(ON, Shared.Defaults.ROLES)) return all;
		int time = p.getInt(TIME, Shared.Defaults.ROLES_TIME);
		for (String id : KEYS) {
			String tap = tap(p, id),
				hold = hold(p, id);
			all.put(
				id,
				new Binding(
					tap.equals(ITSELF) ? null : tap,
					hold.equals(ITSELF) || hold.equals(NAV) ? null : hold,
					hold.equals(NAV) ? NAV : null,
					time,
					again(p, id, false),
					again(p, id, true)
				)
			);
		}
		return all;
	}

	private static String name(Context c, String[] ids, String[] names, String id) {
		return Needs.given(id) != null ? Needs.name(c, id) : names[Math.max(0, Arrays.asList(ids).indexOf(id))];
	}

	/** What a key does, in one line. */
	static String said(Context c, String id) {
		SharedPreferences p = Store.prefs(c);
		String tap = tap(p, id),
			hold = hold(p, id);
		StringBuilder b = new StringBuilder(name(c, TAPS, TAP_NAMES, tap));
		if (!hold.equals(ITSELF)) b.append(" ; maintenue : ").append(name(c, HOLDS, HOLD_NAMES, hold));
		String twice = p.getString(againKey(id, SECOND_PRESS, false), shownAgain(p, id, SECOND_PRESS, false));
		if (!twice.equals(NOTHING)) b.append(" ; deux fois : ").append(name(c, TAPS_AGAIN, TAP_AGAIN_NAMES, twice));
		return b.toString();
	}

	static int once(SharedPreferences p) {
		return p.getInt(ONCE, Shared.Defaults.ROLES_ONCE) * SECOND;
	}

	/** Whether a change of this setting makes the engine anew. */
	static boolean isKey(String key) {
		return key.startsWith(KEY) || key.startsWith(ON) || key.startsWith(HomeKeys.ON);
	}

	/** What the one-shot Shift writes in place of the capital of a sign, or null. */
	static String once(String sign) {
		if (sign.equals(Hotstrings.MAGIC)) return TapHoldData.ONE_SHOT_MAGIC;
		for (String s : TapHoldData.ONE_SHOT_RESULTS) if (s.startsWith(sign)) return s.substring(sign.length());
		return null;
	}
}
