package keyboard;

import android.graphics.Bitmap;

/** Something the bar offers in one tap. */
abstract class Tip implements Runnable {

	final String hint, label;
	final Bitmap picture;
	/** The drawing that says where it comes from; null for none. */
	String icon;
	/** Whether Space will write it. */
	boolean sure;
	/** What is left to type for a hotstring to write it, « ★ » most often; null when this is no hotstring. */
	String left;
	/** Whether it changes what is selected, beside others that do: these are all offered, each shorter when room is missing. */
	boolean change;
	/** Whether it stands after the words, which leave it its room: the emoji of the word. */
	boolean behind;
	/** Whether it is never cut: half a code is no use. */
	boolean whole;
	/** The key the user chose to end a word, « ★ » or a space, when it writes this one; else null. */
	String taker;
	/** How much of the label is typed already: that key adds the rest, shown in gray. */
	int stands;
	/** What the detailed logs call it, and its text; null for what they never hold. */
	String kind, said;

	void told(String kind, String said) {
		this.kind = kind;
		this.said = said;
	}

	/** What a long press on it does; null when it does nothing. Such a suggestion is written when the finger leaves. */
	Runnable held;

	/** Whether the star key writes it right now. */
	boolean starred() {
		return Hotstrings.MAGIC.equals(left);
	}

	/** Whether the star key writes it, as a hotstring or as the word it ends. */
	boolean byStar() {
		return starred() || Hotstrings.MAGIC.equals(taker);
	}

	/** Whether Space writes it, as a correction or as the word it ends. */
	boolean bySpace() {
		return sure || " ".equals(taker);
	}

	/** How much of a word stands once this is typed, whatever its case and its accents; all of it when it begins otherwise. */
	static int stands(String word, String typed) {
		String begun = Words.fold(typed);
		StringBuilder read = new StringBuilder();
		int end = 0;
		while (read.length() < begun.length() && end < word.length()) {
			int next = word.offsetByCodePoints(end, 1);
			read.append(Words.fold(word.substring(end, next)));
			end = next;
		}
		return !begun.isEmpty() && begun.contentEquals(read) ? end : word.length();
	}

	/**
	 * The widths of the offers seen, the first one the likeliest: the last ones are left out before that one is cut, or
	 * before one gets too narrow to be read. A first one too long for the whole bar is cut whatever the others do.
	 *
	 * @param natural What each would take.
	 * @param whole Which are never cut, as a code: half of one is no use.
	 * @param count How many there are.
	 * @param room The width of the bar.
	 * @param gap What stands between two of them.
	 * @param least The narrowest an offer may get, unless it is alone.
	 * @param seen Receives the width of each one seen.
	 * @return How many are seen.
	 */
	static int share(float[] natural, boolean[] whole, int count, float room, float gap, float least, float[] seen) {
		for (; count > 1; count--) {
			float most = most(natural, whole, count, room - gap * (count - 1));
			if (most < least || (!whole[0] && natural[0] > most && natural[0] <= room)) continue;
			for (int i = 0; i < count; i++) seen[i] = whole[i] ? natural[i] : Math.min(natural[i], most);
			return count;
		}
		if (count > 0) seen[0] = Math.min(natural[0], room);
		return count;
	}

	/** The most each may take: the short ones keep their width, and the long ones share what these and the whole ones leave. */
	private static float most(float[] natural, boolean[] whole, int count, float room) {
		for (float most = 0; ; ) {
			float left = room;
			int cut = 0;
			for (int i = 0; i < count; i++) if (whole[i] || natural[i] <= most) left -= natural[i];
			else cut++;
			if (cut == 0) return left < 0 ? 0 : Float.MAX_VALUE;
			if (left / cut == most) return most;
			most = left / cut;
		}
	}

	/** Whether a name this wide at its usual size, made smaller to fit its key, can still be read. */
	static boolean reads(float width, float room) {
		return room >= width * Shared.Tuning.KEYBOARD_NAME_LEAST;
	}

	Tip(String hint, String label, Bitmap picture) {
		this.hint = hint;
		this.label = label;
		this.picture = picture;
		icon = hint.equals(Icons.CLIPS) ? hint : null;
		stands = label.length();
	}
}
