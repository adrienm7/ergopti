package keyboard;

import java.util.Arrays;

/**
 * The number shown outside the keyboard while the user types, as the readouts of the computers have it: it changes once a
 * second at most and leaves a moment after the last key. It keeps no clock and wakes nothing: its owner says the time.
 */
final class Live {

	/** Nothing is shown. */
	static final int HIDDEN = KeyboardView.NO_SPEED;
	private static final int EVERY = Shared.Tuning.LIVE_EVERY,
		IDLE = Shared.Tuning.LIVE_IDLE;
	private int shown = HIDDEN;
	private long looked;
	/** Whether the last look changed something: the owner draws only then. */
	private boolean fresh;
	private final int[] past = new int[Shared.Tuning.LIVE_SAMPLES];
	private int size;

	/** What stands at `now`, given the speed of the moment and when the last key was. */
	int look(long now, int speed, long key) {
		if (speed <= 0 || now - key > IDLE) {
			fresh = shown != HIDDEN;
			size = 0;
			return (shown = HIDDEN);
		}
		if (shown != HIDDEN && now >= looked && now - looked < EVERY) {
			fresh = false;
			return shown;
		}
		fresh = true;
		looked = now;
		if (size == past.length) System.arraycopy(past, 1, past, 0, --size);
		past[size++] = speed;
		return (shown = speed);
	}

	boolean fresh() {
		return fresh;
	}

	/** The numbers shown since it appeared, the oldest first, for the graph. */
	int[] past() {
		return Arrays.copyOf(past, size);
	}
}
