// packages/features/shortcuts/src/android/engine/MultiTap.java
package ergopti.shortcuts;

/**
 * How many times the same step was tapped in a row, each tap within a window of the one before. The Java of multi_tap.lua,
 * which says why each rule is what it is; both replay multi_tap_vectors.json.
 */
public final class MultiTap {

	/** A run that a further tap can still extend. */
	public static final class Pending {

		public final String id;
		public final int count;
		public final long deadline;

		Pending(String id, int count, long deadline) {
			this.id = id;
			this.count = count;
			this.deadline = deadline;
		}
	}

	final int windowMs;
	private final int most;
	private String id;
	private int count;
	private long last;

	public MultiTap(int windowMs, int most) {
		if (windowMs < 1 || most < 1) throw new IllegalArgumentException(
			"multi-tap: " + windowMs + " ms, " + most + " taps"
		);
		this.windowMs = windowMs;
		this.most = most;
	}

	/** Records one tap: 1 for a first one, up to the most, after which the run starts again. */
	public int tap(String step, long now) {
		count = step.equals(id) && now - last <= windowMs && count < most ? count + 1 : 1;
		id = step;
		last = now;
		return count;
	}

	/** The key came up: the time to the next tap runs from there. */
	public void released(long now) {
		if (id != null) last = now;
	}

	/** Another key went down in between: the next tap is a first one. */
	public void interrupt() {
		id = null;
		count = 0;
	}

	/** A key that repeats is held: its run ends. */
	public void repeated(String step) {
		if (step.equals(id)) interrupt();
	}

	/** Whether a run is under way, whatever the time. */
	boolean counts() {
		return id != null;
	}

	/** The run a further tap can extend, or null. */
	public Pending pending(long now) {
		if (id == null || count >= most || now > last + windowMs) return null;
		return new Pending(id, count, last + windowMs);
	}
}
