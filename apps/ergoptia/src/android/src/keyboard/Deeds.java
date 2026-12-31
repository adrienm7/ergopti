package keyboard;

/** Plays what the keys of a layer say, with the count that multiplies the next one: the same under the thumb and on a physical keyboard. */
final class Deeds {

	interface Doer {
		void act(String action);

		/** Sends keys, « modifier+modifier+Key », as a computer would. */
		void chord(String keys);
	}

	private final Doer doer;
	private int times = 1;

	Deeds(Doer doer) {
		this.doer = doer;
	}

	/** How many times the next one that repeats runs; 1 is once, as usual. */
	int times() {
		return times;
	}

	/** Forgets the count: a layer opens. */
	void fresh() {
		times = 1;
	}

	/** Plays it; `again` for a key that is held and comes once more. A key without anything to do is left alone. */
	void play(HeldLayer.Deed d, boolean again) {
		if (d == null || HeldLayer.why(d) != null || Gestes.NONE.equals(d.action)) return;
		if (d.count > 0) {
			times = d.count;
			return;
		}
		if (again && !d.repeats) return;
		int n = d.repeats ? times : 1;
		times = 1;
		for (; n > 0; n--) {
			if (!d.isSent()) doer.act(d.action);
			else for (String chord : d.chords) doer.chord(chord);
		}
	}
}
