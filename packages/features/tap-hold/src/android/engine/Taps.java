// packages/features/tap-hold/src/android/engine/Taps.java
package ergopti.taphold;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;

/**
 * What a tap does: a key, the one-shot Shift, an action, or what Backspace and Tab under the thumb write with the keys
 * held then (thumb_backspace_vectors.json). The Java of taps.js.
 */
final class Taps {
	private static final List<String> SHORTCUTS = Arrays.asList(
		"left_ctrl",
		"right_ctrl",
		"left_alt",
		"win",
		"MetaRight"
	);
	private static final String RIGHT = "ArrowRight";

	/** One key with its own modifiers. */
	private static final class Chord {
		final boolean ctrl, shift;
		final String key;

		Chord(boolean ctrl, boolean shift, String key) {
			this.ctrl = ctrl;
			this.shift = shift;
			this.key = key;
		}
	}

	private final Map<String, Bound> bound;
	private final Output output;
	private final OneShot oneShot;
	/** The keys under the fingers. */
	private final Set<String> physical;

	Taps(Map<String, Bound> bound, Output output, OneShot oneShot, Set<String> physical) {
		this.bound = bound;
		this.output = output;
		this.oneShot = oneShot;
		this.physical = physical;
	}

	private boolean taps(String key, String tap) {
		Bound b = bound.get(key);
		return b != null && b.tap.equals(tap);
	}

	/** Whether the right Ctrl, whose tap is the one-shot Shift, is down. */
	boolean rightOneShot() {
		return physical.contains("right_ctrl") && taps("right_ctrl", Bound.ONE_SHOT);
	}

	/** The modifiers down now, without those `out` already lifts. */
	private List<String> held(List<Event> out) {
		Set<String> keys = new LinkedHashSet<>(oneShot.levels());
		for (String key : SHORTCUTS) if (output.down(key)) keys.add(key);
		Map<String, Event.Type> last = new HashMap<>();
		for (Event e : out) if (e.type.ordinal() <= Event.Type.REPEAT.ordinal()) last.put(e.what, e.type);
		List<String> kept = new ArrayList<>();
		for (String key : keys) if (last.get(key) != Event.Type.UP) kept.add(key);
		return kept;
	}

	private void write(List<Event> out, Chord... chords) {
		boolean all = true,
			kept = false;
		for (Chord c : chords) all &= c.ctrl;
		List<String> lifted = new ArrayList<>();
		for (String key : held(out)) {
			if (all && key.endsWith("_ctrl")) kept = true;
			else lifted.add(key);
		}
		for (String key : lifted) out.add(Event.key(Event.Type.UP, key));
		for (Chord c : chords) {
			boolean ctrl = c.ctrl && !kept;
			if (ctrl) out.add(Event.key(Event.Type.DOWN, "left_ctrl"));
			if (c.shift) out.add(Event.key(Event.Type.DOWN, "left_shift"));
			output.tap(out, c.key);
			if (c.shift) out.add(Event.key(Event.Type.UP, "left_shift"));
			if (ctrl) out.add(Event.key(Event.Type.UP, "left_ctrl"));
		}
		for (int i = lifted.size() - 1; i >= 0; i--) out.add(Event.key(Event.Type.DOWN, lifted.get(i)));
	}

	private Chord[] leftAltBackspace() {
		boolean left = physical.contains("left_ctrl"),
			right = physical.contains("right_ctrl"),
			shift = physical.contains("left_shift") || physical.contains("right_shift"),
			once = taps("right_ctrl", Bound.ONE_SHOT),
			ctrl = left || (right && !once);
		if (ctrl && shift) return new Chord[] { new Chord(true, false, "delete") };
		if (right && once) return new Chord[] { new Chord(left, false, RIGHT), new Chord(left, false, "backspace") };
		if (shift) return new Chord[] { new Chord(false, false, "delete") };
		return ctrl ? new Chord[] { new Chord(true, false, "backspace") } : null;
	}

	private Chord[] rightCtrlBackspace() {
		if (physical.contains("left_shift")) return new Chord[] { new Chord(false, false, "delete") };
		return physical.contains("left_alt") && taps("left_alt", Bound.ONE_SHOT)
			? new Chord[] { new Chord(false, false, RIGHT), new Chord(false, false, "backspace") }
			: null;
	}

	/** What the thumb writes in place of its key, or null for the key. */
	private Chord[] thumb(String id, String typed) {
		if (id.equals("left_alt") && typed.equals("tab")) return rightOneShot()
			? new Chord[] { new Chord(false, true, "tab") }
			: null;
		if (!typed.equals("backspace")) return null;
		return id.equals("left_alt") ? leftAltBackspace() : id.equals("right_ctrl") ? rightCtrlBackspace() : null;
	}

	void run(List<Event> out, Bound b, long now) {
		run(out, b.id, b.tap, now);
	}

	/** One tap of a key: an action, a key, or nothing named for the key itself. */
	void run(List<Event> out, String id, String tap, long now) {
		if (tap.equals(Bound.NONE)) return;
		if (tap.equals(Bound.ONE_SHOT)) {
			oneShot.arm(out, now);
			return;
		}
		if (!tap.isEmpty() && !Bound.KEY_TAPS.contains(tap)) {
			out.add(Event.action(tap));
			return;
		}
		String typed = tap.isEmpty() ? id : tap;
		Chord[] chords = thumb(id, typed);
		if (chords == null) {
			oneShot.tap(out, typed, now);
			return;
		}
		oneShot.until = OneShot.OFF;
		write(out, chords);
	}
}
