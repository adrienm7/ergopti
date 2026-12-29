// packages/features/tap-hold/src/android/engine/Dances.java
package ergopti.taphold;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;

/**
 * The keys of the engine that do something else tapped several times: one machine for each, whose decisions become the
 * engine's own presses, releases and taps. The Java of dance_keys.lua. A key without such a tap builds nothing here.
 */
final class Dances {
	private static final class Dance {
		final String id;
		final TapDance machine;
		final Map<Integer, String> taps;
		/** What each press holds: modifiers by the key each is, « @layer », or an action. */
		final Map<Integer, List<String>> holds;
		final boolean atOnce, eager, itselfUnderModifier;
		final List<String> needsUp, needsUpAtRelease;
		/** The modifiers it holds now, and whether it holds a layer; whether it took them before it was decided. */
		List<String> held = Collections.emptyList();
		boolean layer, early;

		Dance(String id, TapDance machine, Map<Integer, String> taps, Map<Integer, List<String>> holds, Bound b) {
			boolean typing = TapHoldData.ROLLOVER.contains(id);
			this.id = id;
			this.machine = machine;
			this.taps = taps;
			this.holds = holds;
			atOnce = TapHoldData.AT_ONCE.contains(id);
			eager = !typing;
			itselfUnderModifier = TapHold.THEMSELVES.contains(id);
			needsUp = id.equals("left_ctrl") ? Arrays.asList("caps_lock", "left_alt") : Collections.<String>emptyList();
			needsUpAtRelease = b == null ? Collections.<String>emptyList() : b.tapNeedsUpAtRelease;
		}
	}

	private static final String LAYER = "@";

	private final TapHold engine;
	private final Map<String, Dance> all = new HashMap<>();
	/** The one under way. */
	private Dance active;

	Dances(TapHold engine, Map<String, Binding> bindings, Map<String, Bound> bound, int loneTapMaxMs) {
		this.engine = engine;
		for (Map.Entry<String, Binding> e : bindings.entrySet()) {
			Dance d = of(e.getKey(), e.getValue(), bound.get(e.getKey()), loneTapMaxMs);
			if (d != null) all.put(d.id, d);
		}
	}

	private static List<String> hold(String id, String value) {
		if (TapHoldData.HOLD_LAYERS.contains(value)) return Collections.singletonList(LAYER + value);
		List<String> mods = new ArrayList<>();
		for (String part : value.split("\\+", -1)) mods.add(Bound.held(id, part));
		return mods;
	}

	/** What the key holds on its first press: what it was given, or the modifier it is. */
	private static List<String> ordinary(String id, Bound b) {
		if (b != null && b.layer != null) return Collections.singletonList(LAYER + b.layer);
		if (b != null && !b.mods.isEmpty()) return b.mods;
		return Output.modifier(id) ? Collections.singletonList(id) : null;
	}

	private static Dance of(String id, Binding b, Bound bound, int loneTapMaxMs) {
		if (b.taps.isEmpty() && b.holds.isEmpty()) return null;
		boolean typing = TapHoldData.ROLLOVER.contains(id);
		Map<Integer, String> taps = new HashMap<>(b.taps);
		Map<Integer, List<String>> holds = new HashMap<>();
		for (Map.Entry<Integer, String> h : b.holds.entrySet()) holds.put(h.getKey(), hold(id, h.getValue()));
		List<String> first = ordinary(id, bound);
		if (first != null) holds.put(1, first);
		TapDance.Shape shape = new TapDance.Shape();
		shape.taps = new HashSet<>(taps.keySet());
		shape.holds = new HashMap<>();
		for (Map.Entry<Integer, List<String>> h : holds.entrySet()) {
			List<String> same = new ArrayList<>(h.getValue());
			Collections.sort(same);
			shape.holds.put(h.getKey(), String.join("+", same));
		}
		taps.put(1, b.tap == null ? "" : b.tap);
		shape.early = early(taps, shape.holds);
		shape.termMs = b.thresholdMs;
		shape.most = TapHoldData.MOST_TAPS;
		shape.holdsUnder = !typing;
		shape.atOnce = TapHoldData.AT_ONCE.contains(id);
		shape.loneTapMs = bound != null && bound.loneModifier ? loneTapMaxMs : 0;
		shape.tapMinMs = !typing && first != null && !first.get(0).startsWith(LAYER) ? TapHoldData.TAP_MIN_MS : 0;
		TapDance machine = new TapDance(shape);
		return machine.dances() ? new Dance(id, machine, taps, holds, bound) : null;
	}

	/** The counts whose tap need not wait: every later one makes it as if it had not run (tap_dance_fields.lua). */
	private static Set<Integer> early(Map<Integer, String> taps, Map<Integer, String> holds) {
		Set<Integer> early = new HashSet<>();
		int last = 1;
		for (Map.Entry<Integer, String> h : holds.entrySet()) {
			if (!h.getValue().equals(holds.get(1))) return early;
			last = Math.max(last, h.getKey());
		}
		for (int n : taps.keySet()) last = Math.max(last, n);
		for (Map.Entry<Integer, String> t : taps.entrySet()) {
			boolean superseded = t.getKey() < last;
			for (int n = t.getKey() + 1; n <= last; n++) superseded &= supersedes(t.getValue(), taps.get(n));
			if (superseded) early.add(t.getKey());
		}
		return early;
	}

	private static boolean supersedes(String action, String later) {
		for (String s : TapHoldData.SUPERSEDED) {
			List<String> f = Arrays.asList(s.split(" "));
			if (f.get(0).equals(action)) return f.subList(1, f.size()).contains(later);
		}
		return false;
	}

	// ----- What the engine asks -----

	boolean has(String key) {
		return all.containsKey(key);
	}

	boolean holds() {
		return active != null && !active.held.isEmpty();
	}

	boolean takes(String key, Event.Type edge) {
		Dance d = all.get(key);
		if (d == null) return false;
		if (d.machine.keyDown()) return true;
		return (
			edge == Event.Type.DOWN && engine.layer() == null && !(d.itselfUnderModifier && engine.modifierHeld())
		);
	}

	long due() {
		return active == null ? -1 : active.machine.deadline();
	}

	void tick(List<Event> out, long now) {
		if (active != null) run(out, active, active.machine.tick(now), now);
	}

	void interrupt(List<Event> out, long now) {
		if (active != null) run(out, active, active.machine.other(), now);
	}

	void forget() {
		for (Dance d : all.values()) {
			d.machine.cancel();
			d.held = Collections.emptyList();
			d.layer = d.early = false;
		}
		active = null;
	}

	void key(List<Event> out, String key, Event.Type edge, long now) {
		Dance d = all.get(key);
		if (edge == Event.Type.DOWN) down(out, d, now);
		else if (edge == Event.Type.UP) up(out, d, now);
		// Only a key whose taps run at once repeats them while it is held.
		else if (d.atOnce) run(out, d, d.machine.down(now), now);
	}

	// ----- One dance -----

	private void down(List<Event> out, Dance d, long now) {
		if (d.machine.keyDown()) return;
		if (active != d) interrupt(out, now);
		engine.cancel(d.id, false);
		boolean blocked = engine.anyDown(d.needsUp);
		engine.physical.add(d.id);
		active = d;
		List<TapDance.Decision> decisions = d.machine.down(now);
		List<String> hold = d.holds.get(d.machine.count());
		if (d.eager && d.machine.undecided() && hold != null && !hold.get(0).startsWith(LAYER)) {
			hold(out, d, hold);
			d.early = true;
		}
		run(out, d, decisions, now);
		if (blocked) interrupt(out, now);
	}

	private void up(List<Event> out, Dance d, long now) {
		if (engine.anyDown(d.needsUpAtRelease)) interrupt(out, now);
		engine.physical.remove(d.id);
		List<TapDance.Decision> decisions = d.machine.up(now);
		if (decisions.isEmpty()) letGoEarly(out, d);
		run(out, d, decisions, now);
	}

	private void hold(List<Event> out, Dance d, List<String> what) {
		if (what.get(0).startsWith(LAYER)) {
			d.layer = true;
			engine.enter(out, what.get(0).substring(LAYER.length()));
			return;
		}
		d.held = what;
		for (String mod : what) engine.output.press(out, mod);
	}

	private void letGo(List<Event> out, Dance d) {
		List<String> held = d.held;
		d.held = Collections.emptyList();
		for (int i = held.size() - 1; i >= 0; i--) engine.output.release(out, held.get(i));
		if (d.layer) engine.leave(out);
		d.layer = false;
	}

	/** The press was a tap: the modifier taken with it goes up. */
	private void letGoEarly(List<Event> out, Dance d) {
		if (!d.early) return;
		d.early = false;
		engine.output.mask(out, d.held);
		letGo(out, d);
	}

	private void run(List<Event> out, Dance d, List<TapDance.Decision> decisions, long now) {
		for (TapDance.Decision one : decisions)
			switch (one.kind) {
				case TAP:
					letGoEarly(out, d);
					boolean own = one.count > 1 && d.taps.containsKey(one.count);
					for (int n = own || d.atOnce ? 1 : one.count; n > 0; n--) engine.taps.run(
						out,
						d.id,
						d.taps.get(own ? one.count : 1),
						now
					);
					break;
				case HOLD:
					if (d.early) d.early = false;
					else hold(out, d, d.holds.get(one.count));
					break;
				default:
					if (d.machine.alone()) engine.output.mask(out, d.held);
					letGo(out, d);
					break;
			}
		if (!d.machine.busy() && active == d) active = null;
	}
}
