// packages/features/dictionary/src/android/engine/KeyNeighbours.java
package ergopti.dictionary;

import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;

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

		/** @param letter The lower-case letter it types without a modifier, or a space. */
		public Key(String letter, float left, float top, float width, float height) {
			this.letter = letter;
			this.left = left;
			this.top = top;
			this.width = width;
			this.height = height;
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
	private static final String SPACE = " ";

	private final Map<Character, Set<Character>> beside = new HashMap<Character, Set<Character>>();
	private final Set<Character> besideSpace = new HashSet<Character>();
	private final Map<Character, Key> keys = new HashMap<Character, Key>();

	public KeyNeighbours(List<Key> drawn) {
		for (Key a : drawn) {
			if (a.letter.length() != 1) continue;
			keys.put(a.letter.charAt(0), a);
			for (Key b : drawn) {
				if (a == b || b.letter.length() != 1 || !a.touches(b)) continue;
				if (a.letter.equals(SPACE)) besideSpace.add(b.letter.charAt(0));
				else if (!b.letter.equals(SPACE)) add(a.letter.charAt(0), b.letter.charAt(0));
			}
		}
	}

	private void add(char a, char b) {
		Set<Character> found = beside.get(a);
		if (found == null) {
			found = new HashSet<Character>();
			beside.put(a, found);
		}
		found.add(b);
	}

	/** Whether two lower-case letters are on keys that touch. */
	public boolean touching(char a, char b) {
		Set<Character> found = beside.get(a);
		return found != null && found.contains(b);
	}

	/** Whether a lower-case letter is on a key beside the space bar. */
	public boolean besideSpace(char letter) {
		return besideSpace.contains(letter);
	}

	/** The square of the distance from a point to the centre of a letter's key, or -1 without such a key. */
	float squareFrom(char letter, float x, float y) {
		Key key = keys.get(letter);
		if (key == null) return -1;
		float dx = x - key.left - key.width / 2;
		float dy = y - key.top - key.height / 2;
		return dx * dx + dy * dy;
	}
}
