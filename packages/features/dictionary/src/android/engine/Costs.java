// packages/features/dictionary/src/android/engine/Costs.java
package ergopti.dictionary;

import java.util.Arrays;

/**
 * The least cost of each word found, by its place in a vocabulary. One question
 * finds hundreds of spellings: a map of objects would make as many of them.
 */
final class Costs {
	private static final int FREE = -1;
	private int[] places;
	private int[] costs;
	private int count;

	Costs() {
		this(1 << 7);
	}

	/** @param slots A power of two: how many words are expected, twice. */
	Costs(int slots) {
		places = new int[slots];
		costs = new int[slots];
		Arrays.fill(places, FREE);
	}

	private int slotOf(int place) {
		// Spreads neighbours, which one start often finds together.
		int slot = (place * 0x9E3779B1) >>> 7 & (places.length - 1);
		while (places[slot] != FREE && places[slot] != place) slot = (slot + 1) & (places.length - 1);
		return slot;
	}

	/** Keeps the lower of this cost and the one already known. */
	void keep(int place, int cost) {
		int slot = slotOf(place);
		if (places[slot] == place) {
			costs[slot] = Math.min(costs[slot], cost);
			return;
		}
		places[slot] = place;
		costs[slot] = cost;
		if (2 * ++count > places.length) grow();
	}

	private void grow() {
		int[] oldPlaces = places;
		int[] oldCosts = costs;
		places = new int[2 * oldPlaces.length];
		costs = new int[places.length];
		Arrays.fill(places, FREE);
		for (int i = 0; i < oldPlaces.length; i++) {
			if (oldPlaces[i] == FREE) continue;
			int slot = slotOf(oldPlaces[i]);
			places[slot] = oldPlaces[i];
			costs[slot] = oldCosts[i];
		}
	}

	/** How many slots to read; those without a word answer -1. */
	int slots() {
		return places.length;
	}

	int placeAt(int slot) {
		return places[slot];
	}

	int costAt(int slot) {
		return costs[slot];
	}
}
