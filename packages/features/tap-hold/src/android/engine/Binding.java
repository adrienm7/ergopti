// packages/features/tap-hold/src/android/engine/Binding.java
package ergopti.taphold;

import java.util.Collections;
import java.util.Map;

/** What the user wants of one key: what a tap does, what it holds, and the time between both. */
public final class Binding {
	/** A key of KEY_TAPS, one_shot_shift, none, or an action of the caller; null, the key itself. */
	public final String tap;
	/** The modifiers it holds, joined by « + », or null. */
	public final String hold;
	/** The layer it holds, or null. */
	public final String layer;
	public final int thresholdMs;
	/** What several taps do, by their number from 2; and what the key holds after taps, by the number of its press. */
	public final Map<Integer, String> taps, holds;

	public Binding(String tap, String hold, String layer, int thresholdMs) {
		this(tap, hold, layer, thresholdMs, Collections.<Integer, String>emptyMap(), Collections.<Integer, String>emptyMap());
	}

	public Binding(
		String tap,
		String hold,
		String layer,
		int thresholdMs,
		Map<Integer, String> taps,
		Map<Integer, String> holds
	) {
		this.taps = taps;
		this.holds = holds;
		this.tap = tap;
		this.hold = hold;
		this.layer = layer;
		this.thresholdMs = thresholdMs;
	}
}
