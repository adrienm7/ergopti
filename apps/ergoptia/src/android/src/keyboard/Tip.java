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
	/** What a long press on it does; null when it does nothing. Such a suggestion is written when the finger leaves. */
	Runnable held;

	/** Whether the star key writes it right now. */
	boolean starred() {
		return Hotstrings.MAGIC.equals(left);
	}

	Tip(String hint, String label, Bitmap picture) {
		this.hint = hint;
		this.label = label;
		this.picture = picture;
		icon = hint.equals(Icons.CLIPS) ? hint : null;
	}
}
