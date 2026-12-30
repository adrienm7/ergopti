package keyboard;

import android.content.Context;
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
	/** The actions of the phone keyboards, those shared with the computers before their last one, a text of the user. */
	static final String[] IDS = joined(Shared.Gestures.ACTIONS_ID, Actions.IDS),
		NAMES = joined(Shared.Gestures.ACTIONS_NAME, Actions.NAMES);
	/** One finger that slides from a letter, whose moves do nothing until the user chooses; several fingers together. */
	static final int ALONE = 1,
		FEWEST = 2,
		MOST = 3;

	private Gestes() {}

	/** The phone's own actions, then the shared ones, then the phone's last one, the text of the user. */
	private static String[] joined(String[] own, String[] shared) {
		String[] all = Arrays.copyOf(own, own.length + shared.length);
		System.arraycopy(shared, 0, all, own.length - 1, shared.length);
		all[all.length - 1] = own[own.length - 1];
		return all;
	}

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

	static String name(Context c, String action) {
		if (Workflows.is(action)) return Workflows.name(c, action);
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
