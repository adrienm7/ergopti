// packages/features/dictionary/tests/android/integration/Typist.java
package ergopti.dictionary;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Random;

/**
 * Someone who types on a phone: a finger falls around the middle of the key it
 * aims at, and the nearest key answers. Makes the mistakes of MeasureMistakes,
 * each letter with the place the finger touched.
 */
final class Typist {
	/** Letters typed, and where the finger fell for each, x then y. */
	static final class Typed {
		final StringBuilder text = new StringBuilder();
		final List<float[]> touches = new ArrayList<>();

		void add(char letter, float[] touch) {
			insert(text.length(), letter, touch);
		}

		void insert(int at, char letter, float[] touch) {
			text.insert(at, letter);
			touches.add(at, touch);
		}

		void remove(int at) {
			text.deleteCharAt(at);
			touches.remove(at);
		}

		void swap(int at) {
			char letter = text.charAt(at);
			float[] touch = touches.get(at);
			remove(at);
			insert(at + 1, letter, touch);
		}

		float[] places() {
			float[] out = new float[2 * touches.size()];
			for (int i = 0; i < touches.size(); i++) System.arraycopy(touches.get(i), 0, out, 2 * i, 2);
			return out;
		}
	}

	/** How far from the middle of a key a finger that misses it falls, in key widths. */
	private static final double STRAY_LEAST = 0.5;
	private static final double STRAY_MOST = 0.8;
	/** How many times a finger tries again until it makes the mistake asked for. */
	private static final int TRIES = 400;

	private final Letters letters;
	private final KeyNeighbours near;
	private final List<KeyNeighbours.Key> keys = new ArrayList<>();
	private final Map<Character, KeyNeighbours.Key> byLetter = new HashMap<>();
	private final float spread;
	private KeyNeighbours.Key bar;

	/** @param spread How far a finger falls from the middle of a key, in key widths. */
	Typist(Letters letters, List<KeyNeighbours.Key> drawn, float spread) {
		this.letters = letters;
		this.spread = spread;
		near = new KeyNeighbours(drawn);
		for (KeyNeighbours.Key key : drawn) {
			if (key.letter.equals(" ")) {
				bar = key;
				continue;
			}
			keys.add(key);
			byLetter.put(key.letter.charAt(0), key);
		}
	}

	/** The key of a letter: an accented one without its own key is held on the plain one. */
	private KeyNeighbours.Key keyOf(char letter) {
		KeyNeighbours.Key own = byLetter.get(letter);
		if (own != null) return own;
		String plain = letters.fold(String.valueOf(letter));
		return plain.isEmpty() ? null : byLetter.get(plain.charAt(0));
	}

	/** Whether a letter is on a key beside the space bar. */
	boolean isBesideSpace(char letter) {
		return near.besideSpace(letter);
	}

	/** Whether every letter of a word has a key. */
	boolean canType(String word) {
		for (int i = 0; i < word.length(); i++) if (keyOf(word.charAt(i)) == null) return false;
		return true;
	}

	private float[] fall(KeyNeighbours.Key key, Random random) {
		return new float[] { key.aimX + (float) random.nextGaussian() * spread, key.aimY + (float) random.nextGaussian() * spread };
	}

	private KeyNeighbours.Key nearest(float[] touch) {
		KeyNeighbours.Key best = null;
		float least = Float.MAX_VALUE;
		for (KeyNeighbours.Key key : keys) {
			float dx = touch[0] - key.aimX;
			float dy = touch[1] - key.aimY;
			if (dx * dx + dy * dy >= least) continue;
			least = dx * dx + dy * dy;
			best = key;
		}
		return best;
	}

	/** A touch meant for a letter that its own key answers. */
	private float[] hit(char letter, Random random) {
		KeyNeighbours.Key key = keyOf(letter);
		for (int i = 0; i < TRIES; i++) {
			float[] touch = fall(key, random);
			if (nearest(touch) == key) return touch;
		}
		return new float[] { key.aimX, key.aimY };
	}

	/** A word typed without a slip. */
	Typed right(String word, Random random) {
		Typed out = new Typed();
		for (int i = 0; i < word.length(); i++) out.add(word.charAt(i), hit(word.charAt(i), random));
		return out;
	}

	/** Makes the finger fall on another key than the one it aims at; false when it never does. */
	boolean slip(Typed typed, int at, Random random) {
		KeyNeighbours.Key key = keyOf(typed.text.charAt(at));
		for (int i = 0; i < TRIES; i++) {
			float[] touch = fall(key, random);
			KeyNeighbours.Key answers = nearest(touch);
			if (answers == key) continue;
			typed.remove(at);
			typed.insert(at, answers.letter.charAt(0), touch);
			return true;
		}
		return false;
	}

	/** Where a finger falls that misses the key of a letter for one that writes nothing, just beyond its edge. */
	Stray astray(char letter, int at, Random random) {
		KeyNeighbours.Key key = keyOf(letter);
		double angle = random.nextDouble() * 2 * Math.PI;
		double far = STRAY_LEAST + (STRAY_MOST - STRAY_LEAST) * random.nextDouble();
		return new Stray(at, key.aimX + (float) (Math.cos(angle) * far), key.aimY + (float) (Math.sin(angle) * far), "");
	}

	/** Where a finger falls that misses the space bar at one of its ends. */
	Stray besideBar(int at, Random random) {
		float far = 0.1f + 0.25f * random.nextFloat();
		return new Stray(at, random.nextBoolean() ? bar.left - far : bar.left + bar.width + far, bar.top + bar.height * random.nextFloat(), "");
	}

	/** The finger touches a key beside too, before or after the one it aims at. */
	boolean brush(Typed typed, int at, Random random) {
		char aimed = typed.text.charAt(at);
		KeyNeighbours.Key key = keyOf(aimed);
		for (int i = 0; i < TRIES; i++) {
			float[] touch = fall(key, random);
			KeyNeighbours.Key answers = nearest(touch);
			if (answers == key || !near.touching(answers.letter.charAt(0), key.letter.charAt(0))) continue;
			typed.insert(at + random.nextInt(2), answers.letter.charAt(0), touch);
			return true;
		}
		return false;
	}

	/** A letter answers more times than it was meant. */
	void repeat(Typed typed, int at, int times, Random random) {
		char letter = typed.text.charAt(at);
		for (int i = 0; i < times; i++) typed.insert(at, letter, hit(letter, random));
	}
}
