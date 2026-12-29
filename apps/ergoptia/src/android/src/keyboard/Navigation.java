package keyboard;

import android.content.SharedPreferences;
import ergopti.taphold.TapHoldData;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/** The layer of navigation of a physical keyboard: what the computers put on each key, and what the user changed. */
final class Navigation {

	static final String KEY = "nav_";
	/** The choices for a key before the actions of the keyboard: the one advised, nothing, or the letter it writes. */
	static final String ADVISED = "",
		NONE = "none",
		LETTER = "letter";
	/** What begins an action of the keyboard among the values of `on`. */
	static final String ACTION = "!";
	private static final Map<String, String> LAYER = new HashMap<String, String>();
	/** How the keys of the layer read, in the order they are looked for. */
	private static final String[][] SAID = {
		{ "ctrl", "Ctrl" },
		{ "shift", "Maj" },
		{ "alt", "Alt" },
		{ "ArrowLeft", "←" },
		{ "ArrowRight", "→" },
		{ "ArrowUp", "↑" },
		{ "ArrowDown", "↓" },
		{ "Home", "Début" },
		{ "End", "Fin" },
		{ "Enter", "Entrée" },
		{ "Escape", "Échap" },
	};

	static {
		for (String s : TapHoldData.LAYERS) {
			String[] f = s.split(" ");
			if (f[0].equals(Roles.NAV)) LAYER.put(f[1], f[2]);
		}
	}

	private Navigation() {}

	static final String[] VALUES = values(new String[] { NONE, LETTER }, Gestes.IDS);
	private static final String[] NAMES = values(new String[] { "Rien", "La lettre de la touche" }, Gestes.NAMES);

	/** The actions of the gestures, without « nothing », which is there already, nor the text to type in. */
	private static String[] values(String[] first, String[] actions) {
		List<String> l = new ArrayList<String>(Arrays.asList(first));
		for (int i = 0; i < Gestes.IDS.length; i++) if (
			!Gestes.IDS[i].equals(Gestes.NONE) && !Gestes.IDS[i].equals(Bottom.TEXT)
		) l.add(actions[i]);
		return l.toArray(new String[0]);
	}

	/** The keys of the layer, row by row as they stand on a keyboard. */
	static List<String> keys() {
		List<String> all = new ArrayList<String>();
		for (String k : TapHoldData.KEYS)
			if (LAYER.containsKey(k.substring(k.indexOf(' ') + 1))) all.add(k.substring(k.indexOf(' ') + 1));
		return all;
	}

	/** What a key does on the layer: keys to send, « #n », « - » for nothing, « !action », or null for its letter. */
	static String on(SharedPreferences p, String key) {
		String advised = LAYER.get(key);
		if (advised == null) return null;
		String own = p.getString(KEY + key, ADVISED);
		if (own.equals(ADVISED)) return advised;
		return own.equals(NONE) ? "-" : own.equals(LETTER) ? null : ACTION + own;
	}

	/** What the computers put on a key, as the settings say it. */
	static String said(String key) {
		String what = LAYER.get(key);
		if (what.equals("-")) return "Rien ici";
		if (what.startsWith("#")) return what.substring(1) + " fois la suivante";
		StringBuilder b = new StringBuilder();
		for (String chord : what.replace("*", "").split(",")) {
			if (b.length() > 0) b.append(", ");
			String[] f = chord.split("\\+");
			for (int i = 0; i < f.length; i++) b.append(i > 0 ? " + " : "").append(said(f[i], SAID));
		}
		return b.toString();
	}

	private static String said(String key, String[][] names) {
		for (String[] n : names) if (n[0].equals(key)) return n[1];
		return key;
	}

	/** One line for each key, by what it writes in the layout of the screen. */
	static void settings(Ui ui) {
		Layout l = Store.layout(ui.a);
		String[] ids = after(ADVISED, VALUES);
		for (String key : keys()) {
			String letter = key.equals("alt_gr") ? "AltGr" : l.show(l.at(key, 0));
			ui.choice(letter, "", KEY + key, ids, after("Conseillé : " + said(key), NAMES), ADVISED, null);
		}
	}

	private static String[] after(String first, String[] others) {
		String[] r = new String[others.length + 1];
		r[0] = first;
		System.arraycopy(others, 0, r, 1, others.length);
		return r;
	}
}
