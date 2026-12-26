package keyboard;

import android.graphics.Bitmap;

/** Something the bar offers in one tap. */
abstract class Tip implements Runnable {

	final String hint, label;
	final Bitmap picture;
	/** Whether Space will write it. */
	boolean sure;
	/** What is left to type for a hotstring to write it, « ★ » most often; null when this is no hotstring. */
	String left;

	/** Whether the star key writes it right now. */
	boolean starred() {
		return Hotstrings.MAGIC.equals(left);
	}

	Tip(String hint, String label, Bitmap picture) {
		this.hint = hint;
		this.label = label;
		this.picture = picture;
	}
}
