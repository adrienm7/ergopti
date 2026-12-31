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

	Tip(String hint, String label, Bitmap picture) {
		this.hint = hint;
		this.label = label;
		this.picture = picture;
		icon = hint.equals(Icons.CLIPS) ? hint : null;
		stands = label.length();
	}
}
