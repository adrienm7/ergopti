package keyboard;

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
	private static final int SECOND = 1000;
	/** A key left as it is, and the one layer there is. */
	static final String ITSELF = "itself",
		NAV = "nav";
	/** The key of the system: Android keeps its shortcuts before the keyboard hears of them. */
	private static final String SYSTEM = "win";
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

	/** The actions of the gestures, without those a key above already does, nor the text to type in. */
	private static String[] taps(String[] first, String[] actions) {
		List<String> done = Arrays.asList(Gestes.NONE, "back", "delete", "enter", "tab", "lock", Bottom.TEXT);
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
		if (!p.getBoolean(ON, false)) return all;
		int time = p.getInt(TIME, TapHoldData.ACTIVATION_MS);
		for (String id : KEYS) {
			String tap = tap(p, id),
				hold = hold(p, id);
			all.put(
				id,
				new Binding(
					tap.equals(ITSELF) ? null : tap,
					hold.equals(ITSELF) || hold.equals(NAV) ? null : hold,
					hold.equals(NAV) ? NAV : null,
					time
				)
			);
		}
		return all;
	}

	static int once(SharedPreferences p) {
		return p.getInt(ONCE, TapHoldData.ONE_SHOT_TIMEOUT_MS / SECOND) * SECOND;
	}

	/** Whether a change of this setting makes the engine anew. */
	static boolean isKey(String key) {
		return key.startsWith(KEY) || key.startsWith(ON);
	}

	/** What the one-shot Shift writes in place of the capital of a sign, or null. */
	static String once(String sign) {
		if (sign.equals(Hotstrings.MAGIC)) return TapHoldData.ONE_SHOT_MAGIC;
		for (String s : TapHoldData.ONE_SHOT_RESULTS) if (s.startsWith(sign)) return s.substring(sign.length());
		return null;
	}

	/** What a key of the layer does, by its name: keys to send, « #n », or « - »; see TapHoldData.LAYERS. */
	private static final Map<String, String> LAYER = new HashMap<String, String>();

	static {
		for (String s : TapHoldData.LAYERS) {
			String[] f = s.split(" ");
			if (f[0].equals(NAV)) LAYER.put(f[1], f[2]);
		}
	}

	static String layer(String key) {
		return LAYER.get(key);
	}
}
