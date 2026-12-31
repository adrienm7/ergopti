package keyboard;

import android.content.SharedPreferences;
import java.util.Arrays;
import java.util.List;

/** What the keys that write nothing do on the Shift and AltGr layers: Backspace becomes Delete, Copy becomes Cut. */
final class Layers {

	static final String SHIFT = "shift",
		ALT = "alt";
	/** The keys that may change, as the last row names them, and what each layer makes of them. */
	static final String[][] KEYS = new String[Shared.Gestures.LAYERS_ID.length][];

	static {
		for (int i = 0; i < KEYS.length; i++) KEYS[i] = new String[] {
			Shared.Gestures.LAYERS_ID[i],
			Shared.Gestures.LAYERS_SHIFT[i],
			Shared.Gestures.LAYERS_ALT[i],
		};
	}

	/** Whether a locked Shift changes the keys too; off, since a typo in capitals is still removed with Backspace. */
	static final String LOCKED = "layersLocked";
	/** What ends a one-shot layer, as a letter does; everything else leaves it open. */
	private static final List<String> WRITES = Arrays.asList("enter", "newline", "tab", "backtab", "lock");
	private static final List<String> REPEATS = Arrays.asList(Shared.Gestures.REPEATS);

	private Layers() {}

	static String key(String layer, String id) {
		return "on_" + layer + "_" + id;
	}

	/** The action of a key on a layer, or NONE when the key does not change. */
	static String action(SharedPreferences p, String layer, String id) {
		for (String[] k : KEYS) if (k[0].equals(id)) return p.getString(key(layer, id), k[layer.equals(SHIFT) ? 1 : 2]);
		return Gestes.NONE;
	}

	static boolean ends(String action) {
		return WRITES.contains(action) || Needs.id(action).equals(Bottom.TEXT);
	}

	static boolean repeats(String action) {
		return REPEATS.contains(action);
	}

	/** The key that already does an action, whose sign is then shown, or -1. */
	static int kind(String action) {
		if (action.equals("newline")) return Board.ENTER;
		if (action.equals("lock")) return Board.CAPS;
		return Bottom.has(action) ? Bottom.kind(action) : -1;
	}

	private static final List<String> SIGNED = Arrays.asList(Shared.ActionIcons.ICONS_ID),
		SELECTS = Arrays.asList(Shared.ActionIcons.SELECTS),
		TWINS = Arrays.asList(Shared.Navigation.SELECTING_DOES);

	/** Whether an action selects some text: its key says so. */
	static boolean selects(String action) {
		return SELECTS.contains(action) || TWINS.contains(action);
	}

	/** The sign of an action that has its own. */
	static String sign(String action) {
		return Shared.ActionIcons.ICONS_PATH[SIGNED.indexOf(action)];
	}

	/** The sign of an action: one that selects while it moves takes that of its move, and one that asks for a text, that of a text. */
	static String icon(String action) {
		String id = Needs.id(action);
		int twin = TWINS.indexOf(id);
		if (twin >= 0) id = Shared.Navigation.SELECTING_ID[twin];
		return sign(SIGNED.contains(id) ? id : Bottom.TEXT);
	}
}
