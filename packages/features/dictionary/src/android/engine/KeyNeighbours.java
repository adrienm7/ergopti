// packages/features/dictionary/src/android/engine/KeyNeighbours.java
package ergopti.dictionary;

import java.util.HashMap;
import java.util.List;
import java.util.Map;

/**
 * Where the letters are on the keyboard in use, whatever its layout and shape:
 * which are beside each other, which are beside the space bar, and how far a
 * touch fell from each. Never changes: the app makes another when the layout
 * or its shape does.
 */
public final class KeyNeighbours {
	/** A key as drawn, in widths of a usual key. */
	public static final class Key {
		final String letter;
		final float left;
		final float top;
		final float width;
		final float height;
		/** Where the finger falls when it means this key: its middle, unless the habit of the user is known. */
		final float aimX;
		final float aimY;
		/** What it types besides with Shift, such as « ; » on the key of « , ». */
		final String others;

		/** @param letter The lower-case letter it types without a modifier, or a space. */
		public Key(String letter, float left, float top, float width, float height) {
			this(letter, left, top, width, height, 0, 0, "");
		}

		private Key(String letter, float left, float top, float width, float height, float right, float below, String others) {
			this.letter = letter;
			this.left = left;
			this.top = top;
			this.width = width;
			this.height = height;
			aimX = left + width / 2 + right;
			aimY = top + height / 2 + below;
			this.others = others;
		}

		/**
		 * The same key for a user whose fingers fall beside its middle, in the unit
		 * of the keys: a touch is then measured from there. The key itself, and so
		 * its neighbours, stay where they are.
		 */
		public Key aimed(float right, float below) {
			return new Key(letter, left, top, width, height, right, below, others);
		}

		/** The same key when it types other characters too: a finger that misses a letter for it writes one of them. */
		public Key typing(String shifted) {
			return new Key(letter, left, top, width, height, aimX - left - width / 2, aimY - top - height / 2, shifted);
		}

		/** Whether another key is close enough for a finger to miss one for the other. */
		boolean touches(Key other) {
			float slackX = Math.min(width, other.width) * SLACK;
			float slackY = Math.min(height, other.height) * SLACK;
			float overX = Math.min(left + width, other.left + other.width) - Math.max(left, other.left);
			float overY = Math.min(top + height, other.top + other.height) - Math.max(top, other.top);
			return overX > -slackX && overY > -slackY && (overX > slackX || overY > slackY);
		}
	}

	/** The share of a key its edge may be away from another, or must overlap it by. */
	private static final float SLACK = 0.25f;
	/** How far from the edge of the space bar a finger that misses it falls, in key widths. */
	private static final float NEAR = 0.4f;
	private static final String SPACE = " ";
	/** How many keys touch one, most of the time. */
	private static final int USUAL = 8;

	/** What the keys beside each one type alone. */
	private final Map<Character, StringBuilder> beside = new HashMap<Character, StringBuilder>();
	private final Map<Character, Key> keys = new HashMap<Character, Key>();
	/** The character a key types alone, for each one it types with Shift. */
	private final Map<Character, Character> alone = new HashMap<Character, Character>();

	public KeyNeighbours(List<Key> drawn) {
		for (Key a : drawn) {
			if (a.letter.length() != 1) continue;
			keys.put(a.letter.charAt(0), a);
			// The keyboard may write the typographic one for this key.
			if (a.letter.equals("'")) alone.put(Letters.APOSTROPHE, '\'');
			for (char other : a.others.toCharArray()) alone.put(other, a.letter.charAt(0));
			for (Key b : drawn) {
				if (a == b || b.letter.length() != 1 || !a.touches(b)) continue;
				if (!b.letter.equals(SPACE)) add(a.letter.charAt(0), b.letter.charAt(0));
			}
		}
	}

	private void add(char a, char b) {
		StringBuilder found = beside.get(a);
		if (found == null) {
			found = new StringBuilder(USUAL);
			beside.put(a, found);
		}
		found.append(b);
	}

	/** Whether two lower-case letters are on keys that touch. */
	public boolean touching(char a, char b) {
		StringBuilder found = beside.get(a);
		if (found == null) return false;
		for (int i = 0; i < found.length(); i++) if (found.charAt(i) == b) return true;
		return false;
	}

	/** What the key of a character types alone: « , » for « ; »; the character itself when no key types it with Shift. */
	char plain(char typed) {
		Character found = keys.containsKey(typed) ? null : alone.get(typed);
		return found == null ? typed : found;
	}

	/** What the keys beside the one of a character type alone. */
	String around(char typed) {
		StringBuilder found = beside.get(plain(typed));
		return found == null ? "" : found.toString();
	}

	/** Whether a lower-case letter is on a key beside the space bar. */
	public boolean besideSpace(char letter) {
		return touching(SPACE.charAt(0), letter);
	}

	/**
	 * Whether a finger that fell here may have missed the space bar, whose middle tells nothing: it is long. Above it, the
	 * letters answer.
	 */
	boolean isBesideSpaceBar(float x, float y) {
		Key bar = keys.get(SPACE.charAt(0));
		return bar != null && x > bar.left - NEAR && x < bar.left + bar.width + NEAR && y > bar.top && y < bar.top + bar.height + NEAR;
	}

	/** The square of the distance from a point to where a finger falls for a letter, or -1 without such a key. */
	public float squareFrom(char letter, float x, float y) {
		Key key = keys.get(letter);
		if (key == null) return -1;
		float dx = x - key.aimX;
		float dy = y - key.aimY;
		return dx * dx + dy * dy;
	}
}
