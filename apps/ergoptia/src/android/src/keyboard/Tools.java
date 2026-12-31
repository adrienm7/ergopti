package keyboard;

import android.content.SharedPreferences;
import java.util.ArrayList;
import java.util.List;

/** The order of the buttons of the bar: that of the shared list until the user moves one. */
final class Tools {

	static final String ORDER = "toolOrder";
	/** Emojis, GIF, one hand, then the others; the two signs of Android have places of their own at the ends. */
	private static final int[] USUAL = { 8, 9, 10, 0, 1, 2, 3, 4, 5, 6, 7 };
	private static String read = "";
	private static int[] order = USUAL;

	/** The panel this button opens, among those the keyboard may start with; null for none. */
	static String panel(int tool) {
		if (tool == KeyboardView.VOICE_TOOL) return Opens.DICTATION;
		if (tool == KeyboardView.EMOJI_TOOL) return Opens.EMOJIS;
		return tool == KeyboardView.CLIPS_TOOL ? Opens.CLIPS : null;
	}

	private Tools() {}

	/** The buttons from left to right. Asked at every drawing of the bar: the text is read again only when it changed. */
	static int[] order(SharedPreferences p) {
		String now = p.getString(ORDER, "");
		if (now.equals(read)) return order;
		List<Integer> l = new ArrayList<Integer>();
		for (String s : now.split(",")) {
			int i = s.matches("[0-9]{1,2}") ? Integer.parseInt(s) : -1;
			if (known(i) && !l.contains(i)) l.add(i);
		}
		// A button of a later version takes its usual place after those the user put in order.
		for (int i : USUAL) if (!l.contains(i)) l.add(i);
		int[] r = new int[l.size()];
		for (int i = 0; i < r.length; i++) r[i] = l.get(i);
		order = r;
		read = now;
		return r;
	}

	private static boolean known(int tool) {
		for (int i : USUAL) if (i == tool) return true;
		return false;
	}

	/** Moves a button from one place to another. */
	static void move(SharedPreferences p, int from, int to) {
		List<Integer> l = new ArrayList<Integer>();
		for (int i : order(p)) l.add(i);
		l.add(to, l.remove(from));
		p.edit().putString(ORDER, android.text.TextUtils.join(",", l)).apply();
	}
}
