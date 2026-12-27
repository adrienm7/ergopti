// packages/features/tap-hold/src/android/engine/TapDance.java
package ergopti.taphold;

import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.Set;

/**
 * One key that does something else tapped several times, or held after some taps. The Java of tap_dance.lua, which says
 * why each decision is what it is; both replay the vectors of the tap dance.
 */
public final class TapDance {
	/** What to run: the tap of a count, the start of its hold, or the end of it. */
	public enum Kind {
		TAP,
		HOLD,
		RELEASE
	}

	public static final class Decision {
		public final Kind kind;
		public final int count;

		Decision(Kind kind, int count) {
			this.kind = kind;
			this.count = count;
		}
	}

	/** What a dance counts. */
	public static final class Shape {
		/** The counts past the first that have a tap; what each count holds, a same text for a same hold. */
		public Set<Integer> taps;
		public Map<Integer, String> holds;
		/** The counts whose tap runs at its release, for one that leaves no trace once a later one ran. */
		public Set<Integer> early;
		public int termMs, loneTapMs, tapMinMs, most;
		/** Whether another key struck under it takes its hold, or writes its tap; whether each tap runs as it is made. */
		public boolean holdsUnder, atOnce;

		private int last() {
			int last = 1;
			for (int n : taps) last = Math.max(last, n);
			for (int n : holds.keySet()) last = Math.max(last, n);
			return last;
		}
	}

	private enum Stage {
		IDLE,
		DOWN,
		FIRED,
		HOLDING,
		GAP,
		SPENT
	}

	private final Shape shape;
	private final int last;
	private Stage stage = Stage.IDLE;
	private int count, run;
	/** Down: its press; in the gap: the release that opened it. Then the last press, and the end of the last tap. */
	private long at, pressed, counted;
	private boolean alone;

	public TapDance(Shape shape) {
		this.shape = shape;
		last = shape.last();
	}

	/** Whether there is anything past one tap and one hold: else the key is an ordinary one. */
	public boolean dances() {
		return last > 1;
	}

	int count() {
		return count;
	}

	boolean undecided() {
		return stage == Stage.DOWN;
	}

	boolean alone() {
		return alone;
	}

	private boolean later() {
		for (int n = count + 1; n <= last; n++) if (shape.taps.contains(n) || shape.holds.containsKey(n)) return true;
		return false;
	}

	private void rest() {
		stage = Stage.IDLE;
		count = run = 0;
	}

	private void tap(List<Decision> out) {
		out.add(new Decision(Kind.TAP, count));
	}

	private void open(long now) {
		if (!later()) {
			rest();
			return;
		}
		stage = Stage.GAP;
		at = counted = now;
	}

	private void finish(List<Decision> out, boolean down) {
		tap(out);
		if (down) stage = Stage.SPENT;
		else rest();
	}

	private void end(List<Decision> out) {
		if (!shape.atOnce && !shape.early.contains(count)) finish(out, false);
		else rest();
	}

	private boolean ordinary() {
		String hold = shape.holds.get(count);
		return hold == null ? !shape.holds.containsKey(1) : hold.equals(shape.holds.get(1));
	}

	private void hold(List<Decision> out) {
		if (count > 1 && ordinary() && !shape.atOnce && !shape.early.contains(count - 1)) out.add(
			new Decision(Kind.TAP, count - 1)
		);
		out.add(new Decision(Kind.HOLD, count));
		stage = Stage.HOLDING;
	}

	public List<Decision> down(long now) {
		List<Decision> out = new ArrayList<>();
		if (stage == Stage.FIRED) {
			alone = false;
			tap(out);
			return out;
		}
		if (keyDown()) return out;
		if (stage == Stage.GAP && now - at > shape.termMs) end(out);
		run = run > 0 && now - counted <= Math.max(1, shape.termMs) && run < shape.most ? run + 1 : 1;
		count = run;
		counted = at = pressed = now;
		stage = Stage.DOWN;
		alone = true;
		if (shape.atOnce && !shape.holds.containsKey(count)) {
			stage = Stage.FIRED;
			tap(out);
		} else if (count >= last && !shape.holds.containsKey(count)) finish(out, true);
		return out;
	}

	public List<Decision> up(long now) {
		List<Decision> out = new ArrayList<>();
		if (stage == Stage.DOWN) {
			if (count == 1 && shape.holds.containsKey(1) && now - pressed < shape.tapMinMs) {
				rest();
				return out;
			}
			if (shape.atOnce || shape.early.contains(count)) tap(out);
			else if (!later()) {
				finish(out, false);
				return out;
			}
			open(now);
			return out;
		}
		if (stage == Stage.FIRED && alone) {
			open(now);
			return out;
		}
		if (stage == Stage.HOLDING) {
			out.add(new Decision(Kind.RELEASE, count));
			if (alone && ordinary() && now - pressed <= shape.loneTapMs) out.add(new Decision(Kind.TAP, 1));
		}
		if (keyDown()) rest();
		return out;
	}

	/** Another key goes down: what runs before it. */
	public List<Decision> other() {
		List<Decision> out = new ArrayList<>();
		alone = false;
		if (stage == Stage.GAP) end(out);
		else if (stage == Stage.DOWN) {
			if (shape.holds.containsKey(count) && shape.holdsUnder) hold(out);
			else finish(out, true);
		}
		return out;
	}

	/** When tick() decides something, or -1. */
	public long deadline() {
		boolean waits = stage == Stage.GAP || (stage == Stage.DOWN && shape.holds.containsKey(count));
		return waits ? at + shape.termMs + 1 : -1;
	}

	public List<Decision> tick(long now) {
		List<Decision> out = new ArrayList<>();
		long due = deadline();
		if (due < 0 || now < due) return out;
		if (stage == Stage.DOWN) hold(out);
		else end(out);
		return out;
	}

	boolean busy() {
		return stage != Stage.IDLE;
	}

	boolean keyDown() {
		return stage != Stage.IDLE && stage != Stage.GAP;
	}

	public List<Decision> cancel() {
		List<Decision> out = new ArrayList<>();
		if (stage == Stage.HOLDING) out.add(new Decision(Kind.RELEASE, count));
		rest();
		return out;
	}
}
