// packages/features/dictionary/src/android/engine/Stray.java
package ergopti.dictionary;

/**
 * A touch that wrote no letter while a word was typed: on Shift, Enter, Backspace or another key beside the letters.
 * The word may lack the letter beside that key.
 */
public final class Stray {
	/** How many characters of the word stood before it. */
	final int at;
	/** Where the finger fell, in the unit of the keys. */
	final float x;
	final float y;
	/** What the key erased there, or an empty text. */
	final String erased;

	/**
	 * @param at How many characters of the word stood before the letter that is missing, those erased left out.
	 * @param erased The characters Backspace took away, or an empty text for another key.
	 */
	public Stray(int at, float x, float y, String erased) {
		if (at < 0) throw new IllegalArgumentException("a touch before the word: " + at);
		this.at = at;
		this.x = x;
		this.y = y;
		this.erased = erased;
	}
}
