package keyboard;

import android.content.SharedPreferences;
import java.util.Arrays;

/** The gestures of several fingers on the keys, and what each one does: a key of Bottom, or an action without a key. */
final class Gestes {

	static final String NONE = "none",
		TAP = "tap",
		LEFT = "left",
		RIGHT = "right",
		UP = "up",
		DOWN = "down";
	static final String[] MOVES = Shared.Gestures.MOVES_ID,
		MOVE_NAMES = Shared.Gestures.MOVES_NAME;
	static final String[] IDS = Shared.Gestures.ACTIONS_ID,
		NAMES = Shared.Gestures.ACTIONS_NAME;
	/** One finger that slides from a letter, whose moves do nothing until the user chooses; several fingers together. */
	static final int ALONE = 1,
		FEWEST = 2,
		MOST = 3;

	private Gestes() {}

	static String key(int fingers, String move) {
		return "gesture_" + fingers + "_" + move;
	}

	/** The action of a gesture: an identity of IDS, or « text= » and the text. */
	static String action(SharedPreferences p, int fingers, String move) {
		return p.getString(
			key(fingers, move),
			fingers == FEWEST ? Shared.Gestures.MOVES_TWO[Arrays.asList(MOVES).indexOf(move)] : NONE
		);
	}

	static String name(String action) {
		return action.startsWith(Bottom.TEXT + "=")
			? "« " + action.substring(Bottom.TEXT.length() + 1) + " »"
			: NAMES[Math.max(0, Arrays.asList(IDS).indexOf(action))];
	}

	/** Where a finger went from here, when it went this far; or null. */
	static String move(float dx, float dy, float far) {
		if (Math.max(Math.abs(dx), Math.abs(dy)) < far) return null;
		if (Math.abs(dx) > Math.abs(dy)) return dx < 0 ? LEFT : RIGHT;
		return dy < 0 ? UP : DOWN;
	}

	/** Whether the keys must watch for several fingers at once. */
	static boolean any(SharedPreferences p) {
		for (int n = FEWEST; n <= MOST; n++) for (String m : MOVES) if (!action(p, n, m).equals(NONE)) return true;
		return false;
	}
}
