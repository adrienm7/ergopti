package keyboard;

import android.content.SharedPreferences;
import java.util.Arrays;
import java.util.List;

/** What the keys that write nothing do on the Shift and AltGr layers: Backspace becomes Delete, Copy becomes Cut. */
final class Layers {

	static final String SHIFT = "shift",
		ALT = "alt";
	/** The keys that may change, as the last row names them, and what each layer makes of them. */
	static final String[][] KEYS = {
		{ "back", "delete", Gestes.NONE },
		{ "word", "deleteword", Gestes.NONE },
		{ "delete", Gestes.NONE, Gestes.NONE },
		{ "deleteword", Gestes.NONE, Gestes.NONE },
		{ "enter", "newline", Gestes.NONE },
		{ "tab", "backtab", Gestes.NONE },
		{ "left", "selectleft", "wordleft" },
		{ "right", "selectright", "wordright" },
		{ "up", "selectup", Gestes.NONE },
		{ "down", "selectdown", Gestes.NONE },
		{ "undo", "redo", Gestes.NONE },
		{ "copy", "cut", Gestes.NONE },
		{ "paste", "clips", Gestes.NONE },
	};
	/** Whether a locked Shift changes the keys too; off, since a typo in capitals is still removed with Backspace. */
	static final String LOCKED = "layersLocked";
	/** What ends a one-shot layer, as a letter does; everything else leaves it open. */
	private static final List<String> WRITES = Arrays.asList("enter", "newline", "tab", "backtab", "lock");
	private static final List<String> REPEATS = Arrays.asList(
		"back",
		"word",
		"delete",
		"deleteword",
		"left",
		"right",
		"wordleft",
		"wordright",
		"selectleft",
		"selectright",
		"selectup",
		"selectdown"
	);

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
		return WRITES.contains(action) || action.startsWith(Bottom.TEXT + "=");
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

	/** The sign of an action no key has. */
	static String icon(String action) {
		if (action.equals("wordleft")) return Icons.WORD_LEFT;
		if (action.equals("wordright")) return Icons.WORD_RIGHT;
		if (action.equals("start") || action.equals("backtab")) return Icons.TO_START;
		if (action.equals("end")) return Icons.TO_END;
		if (action.equals("selectleft")) return Icons.SELECT_LEFT;
		if (action.equals("selectright")) return Icons.SELECT_RIGHT;
		if (action.equals("selectup")) return Icons.SELECT_UP;
		if (action.equals("selectdown")) return Icons.SELECT_DOWN;
		if (action.equals("lastlayout")) return Icons.GRID;
		return Icons.TYPE;
	}
}
