package keyboard;

import android.content.SharedPreferences;

/** Which touches count for a hand that shakes: not the second one of a key that comes too soon, nor one too short. */
final class Steady {

	/** How long a key ignores the next touch, and how long a finger must stay, in milliseconds; 0 for neither. */
	static final String GAP = "touchGap",
		LEAST = "touchLeast";

	private final int gap, least;
	private String last;
	private long at;

	Steady(int gap, int least) {
		this.gap = gap;
		this.least = least;
	}

	/** These settings, with the touch this one remembers: the keys are drawn again between two touches. */
	Steady of(SharedPreferences s) {
		Steady next = new Steady(s.getInt(GAP, Shared.Defaults.TOUCH_GAP), s.getInt(LEAST, Shared.Defaults.TOUCH_LEAST));
		next.last = last;
		next.at = at;
		return next;
	}

	/** Whether a finger that lands on this key counts. One that does not starts the wait again: a tremor is many touches. */
	boolean lands(String key, long now) {
		if (gap == 0 || !key.equals(last) || now - at >= gap) return true;
		at = now;
		return false;
	}

	/** The finger left this key, having stayed so long. @return Whether it stayed long enough to write. */
	boolean lifts(String key, long now, long stayed) {
		last = key;
		at = now;
		return stayed >= least;
	}

	/** Whether every touch counts. */
	boolean idle() {
		return gap == 0 && least == 0;
	}

	/** Whether each touch is judged by how long it stays: none is then taken for another's. */
	boolean slow() {
		return least > 0;
	}
}
