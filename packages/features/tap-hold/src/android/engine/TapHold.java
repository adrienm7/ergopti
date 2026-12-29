// packages/features/tap-hold/src/android/engine/TapHold.java
package ergopti.taphold;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;

/**
 * Whether a key was tapped or held, for the physical keyboard of a phone. The Java of the browser engine (engine.js and
 * events.js), which follows the Linux and Windows drivers: it replays the same decisions (decision_vectors.json,
 * thumb_backspace_vectors.json), and answers the browser engine's own random sequences event for event. Change a rule
 * there first, with its vector.
 *
 * Pure: the clock is the time of each event. A key of the catalog has its id, any other its KeyboardEvent.code.
 */
public final class TapHold {
	/** The keys that stay themselves under a held modifier: Ctrl+Tab, Shift+Tab. */
	static final List<String> THEMSELVES = Arrays.asList(
		"escape",
		"backspace",
		"tab",
		"enter",
		"space",
		"delete",
		"context_menu"
	);

	/** A key struck while another is undecided. */
	private static final class Struck {
		final String key;
		final long at;

		Struck(String key, long at) {
			this.key = key;
			this.at = at;
		}
	}

	/** A bound key under the finger. */
	private static final class Held {
		final long at;
		boolean cancelled, tapped, blocked, inLayer, pending;
		final List<String> emitted = new ArrayList<>();
		/** What was struck since, while the key is undecided; else null. */
		List<Struck> queue;

		Held(long at) {
			this.at = at;
		}
	}

	private final Host host;
	private final int loneTapMaxMs;
	private final int oneShotTimeoutMs;
	private final Map<String, Bound> bound;
	private long last = Long.MIN_VALUE;

	private Map<String, Held> held;
	private Map<String, String> layerKeys;
	private Set<String> natives, instants;
	Set<String> physical;
	private String layer, undecided;
	private int depth;
	Output output;
	private OneShot oneShot;
	Taps taps;
	private final Dances dances;

	/**
	 * @param bindings What the user wants, by the id of each key; a key without one is left alone.
	 * @param loneTapMaxMs How long a modifier pressed alone still taps; 0, its own threshold.
	 * @param oneShotTimeoutMs How long the one-shot Shift waits; 0, for ever.
	 */
	public TapHold(Host host, Map<String, Binding> bindings, int loneTapMaxMs, int oneShotTimeoutMs) {
		this.host = host;
		this.loneTapMaxMs = loneTapMaxMs;
		this.oneShotTimeoutMs = oneShotTimeoutMs;
		bound = Bound.all(bindings);
		dances = new Dances(this, bindings, bound, loneTapMaxMs);
		reset();
	}

	private void reset() {
		held = new LinkedHashMap<>();
		layerKeys = new LinkedHashMap<>();
		natives = new HashSet<>();
		instants = new HashSet<>();
		physical = new HashSet<>();
		layer = undecided = null;
		depth = 0;
		output = new Output();
		oneShot = new OneShot(host, output, oneShotTimeoutMs);
		taps = new Taps(bound, output, oneShot, physical);
		dances.forget();
	}

	/** Whether this key has another role than its own. */
	public boolean handles(String key) {
		return bound.containsKey(key) || dances.has(key);
	}

	/** Whether the finger is on this key, as far as the engine was told. */
	public boolean pressed(String key) {
		return physical.contains(key);
	}

	/** The layer held now, or null. */
	public String layer() {
		return depth > 0 ? layer : null;
	}

	/** Whether the next letter is a capital. */
	public boolean armed(long now) {
		return oneShot.until != OneShot.OFF && now <= oneShot.until;
	}

	/** When time alone decides something, or -1: the caller calls tick() then. */
	public long due() {
		long due = dances.due();
		for (Map.Entry<String, Held> e : held.entrySet()) {
			Held h = e.getValue();
			if (h.queue == null && !h.pending) continue;
			long at = h.at + bound.get(e.getKey()).thresholdMs + 1;
			if (due < 0 || at < due) due = at;
		}
		return due;
	}

	private void clock(long at) {
		if (at < last) throw new IllegalArgumentException("the clock went back from " + last + " to " + at);
		last = at;
	}

	/** One physical event. */
	public List<Event> process(Event.Type edge, String key, long at) {
		clock(at);
		List<Event> out = new ArrayList<>();
		if (dances.takes(key, edge)) dances.key(out, key, edge, at);
		else {
			if (edge == Event.Type.DOWN) dances.interrupt(out, at);
			key(out, key, edge, at);
		}
		return out;
	}

	/** A modifier that something else than a key holds: the letters of the home row. */
	public List<Event> modifier(String key, boolean down, long at) {
		clock(at);
		List<Event> out = new ArrayList<>();
		if (down) {
			dances.interrupt(out, at);
			cancel(null, false);
			output.press(out, key);
			output.modifiers.add(key);
		} else {
			output.modifiers.remove(key);
			output.release(out, key);
		}
		return out;
	}

	/** Lets time pass, before each event and when due() says. */
	public List<Event> tick(long at) {
		clock(at);
		List<Event> out = new ArrayList<>();
		if (undecided != null && at - held.get(undecided).at > bound.get(undecided).thresholdMs)
			resolve(out, undecided, true, at, false);
		for (Map.Entry<String, Held> e : held.entrySet()) {
			Bound b = bound.get(e.getKey());
			Held h = e.getValue();
			if (h.pending && at - h.at > b.thresholdMs) {
				h.pending = false;
				modifiers(out, b, h);
			}
		}
		dances.tick(out, at);
		return out;
	}

	/** A click or the wheel: every held key was used with it. */
	public void activity() {
		cancel(null, true);
	}

	/** Lets go of everything the engine holds, and forgets the rest. */
	public List<Event> releaseAll() {
		List<Event> out = new ArrayList<>();
		for (int i = output.order.size() - 1; i >= 0; i--)
			if (!output.passed.contains(output.order.get(i))) out.add(Event.key(Event.Type.UP, output.order.get(i)));
		for (Map.Entry<String, String> e : layerKeys.entrySet())
			out.add(Event.layerKey(e.getValue(), e.getKey(), Event.Type.UP));
		if (depth > 0) out.add(Event.layer(layer, false));
		reset();
		return out;
	}

	// ----- Holds -----

	void cancel(String except, boolean pointer) {
		for (Map.Entry<String, Held> e : held.entrySet())
			if (!e.getKey().equals(except) && (pointer || e.getValue().queue == null)) e.getValue().cancelled = true;
	}

	private void modifiers(List<Event> out, Bound b, Held h) {
		for (String mod : b.mods) {
			output.press(out, mod);
			h.emitted.add(mod);
		}
	}

	private void enter(List<Event> out, Bound b, Held h) {
		if (b.layer == null) return;
		h.inLayer = true;
		enter(out, b.layer);
	}

	void enter(List<Event> out, String name) {
		if (++depth > 1) return;
		layer = name;
		out.add(Event.layer(layer, true));
	}

	void leave(List<Event> out) {
		if (--depth > 0) return;
		out.add(Event.layer(layer, false));
		layer = null;
	}

	boolean modifierHeld() {
		if (!output.modifiers.isEmpty() || dances.holds()) return true;
		for (Held h : held.values()) if (!h.emitted.isEmpty()) return true;
		return false;
	}

	private boolean mapped(String key) {
		return depth > 0 && host.layerMaps(layer, key);
	}

	private void pressLayerKey(List<Event> out, String key) {
		layerKeys.put(key, layer);
		out.add(Event.layerKey(layer, key, Event.Type.DOWN));
	}

	boolean anyDown(List<String> keys) {
		for (String key : keys) if (physical.contains(key)) return true;
		return false;
	}

	// ----- A typing key, decided by the order of the releases -----

	private void resolve(List<Event> out, String key, boolean hold, long now, boolean released) {
		Bound b = bound.get(key);
		Held h = held.get(key);
		List<Struck> queue = h.queue;
		h.queue = null;
		undecided = null;
		if (released) held.remove(key);
		if (hold) {
			modifiers(out, b, h);
			enter(out, b, h);
			if (!queue.isEmpty()) h.cancelled = true;
		} else {
			h.tapped = true;
			if (!h.cancelled) taps.run(out, b, now);
		}
		for (Struck s : queue) key(out, s.key, Event.Type.DOWN, s.at);
	}

	/** Another key while one is undecided; false for a key that was down before it. */
	private boolean meanwhile(List<Event> out, String key, Event.Type edge, long now) {
		Held h = held.get(undecided);
		if (edge == Event.Type.DOWN) {
			h.queue.add(new Struck(key, now));
			if (h.queue.size() >= 2) resolve(out, undecided, false, now, false);
			return true;
		}
		boolean struck = false;
		for (Struck s : h.queue) struck |= s.key.equals(key);
		if (!struck) return false;
		if (edge == Event.Type.REPEAT) return true;
		resolve(out, undecided, true, now, false);
		key(out, key, Event.Type.UP, now);
		return true;
	}

	// ----- A bound key -----

	private void swallow(String key, long now) {
		Held h = new Held(now);
		h.cancelled = h.tapped = true;
		held.put(key, h);
	}

	private void pressNative(List<Event> out, String key) {
		natives.add(key);
		output.pass(out, key, Event.Type.DOWN);
	}

	private void pressInstant(List<Event> out, Bound b, long now) {
		cancel(null, false);
		instants.add(b.id);
		taps.run(out, b, now);
	}

	private void take(List<Event> out, Bound b, long now) {
		Held h = new Held(now);
		h.blocked = anyDown(b.tapNeedsUp);
		held.put(b.id, h);
		enter(out, b, h);
		if (b.holdPastThreshold) {
			h.pending = true;
			return;
		}
		modifiers(out, b, h);
		if (b.tapAtDown) {
			h.tapped = true;
			taps.run(out, b, now);
		}
	}

	private void press(List<Event> out, Bound b, long now) {
		if (held.containsKey(b.id)) return;
		if (depth > 0) {
			cancel(null, false);
			if (b.swallowedOnLayer) swallow(b.id, now);
			else if (mapped(b.id)) pressLayerKey(out, b.id);
			else pressNative(out, b.id);
			return;
		}
		if (b.id.equals("left_alt") && b.tap.equals("tab") && !b.holdsModifier && taps.rightOneShot()) {
			pressInstant(out, b, now);
			return;
		}
		if ((THEMSELVES.contains(b.id) || b.nativeUnderModifier) && modifierHeld()) {
			cancel(null, false);
			pressNative(out, b.id);
			return;
		}
		if (anyDown(b.skipWhileDown)) {
			cancel(b.id, false);
			swallow(b.id, now);
			return;
		}
		oneShot.spend(out);
		if (b.instant) {
			pressInstant(out, b, now);
			return;
		}
		cancel(b.id, false);
		if (b.roll) {
			Held h = new Held(now);
			h.queue = new ArrayList<>();
			held.put(b.id, h);
			undecided = b.id;
		} else take(out, b, now);
	}

	private boolean tapped(Bound b, Held h, long now) {
		long lasted = now - h.at,
			most = b.loneModifier ? Math.max(loneTapMaxMs, b.thresholdMs) : b.thresholdMs;
		return (
			!h.tapped &&
			!h.cancelled &&
			!h.blocked &&
			lasted <= most &&
			lasted >= TapHoldData.TAP_MIN_MS &&
			!anyDown(b.tapNeedsUpAtRelease)
		);
	}

	private void release(List<Event> out, Bound b, long now) {
		Held h = held.get(b.id);
		if (h == null) {
			out.add(Event.key(Event.Type.UP, b.id));
			return;
		}
		if (h.queue != null) {
			resolve(out, b.id, false, now, true);
			return;
		}
		held.remove(b.id);
		if (!h.cancelled) output.mask(out, h.emitted);
		for (int i = h.emitted.size() - 1; i >= 0; i--) output.release(out, h.emitted.get(i));
		if (h.inLayer) leave(out);
		if (tapped(b, h, now)) taps.run(out, b, now);
	}

	private void own(List<Event> out, Bound b, Event.Type edge, long now) {
		if (instants.contains(b.id)) {
			if (edge == Event.Type.UP) instants.remove(b.id);
			if (edge == Event.Type.REPEAT) taps.run(out, b, now);
			return;
		}
		if (edge == Event.Type.DOWN) press(out, b, now);
		if (edge == Event.Type.UP) release(out, b, now);
	}

	// ----- Any other key -----

	private void struck(List<Event> out, String key, long now) {
		boolean rolled = !Output.modifier(key) && oneShot.spend(out);
		OneShot.Verdict v = oneShot.take(key, now);
		if (v != null && !v.shift) {
			oneShot.swallowed.add(key);
			oneShot.write(out, v.text);
			return;
		}
		if (v == null && !rolled) {
			output.pass(out, key, Event.Type.DOWN);
			return;
		}
		oneShot.keys.put(key, v == null ? OneShot.Wrap.SPENT : OneShot.Wrap.SHIFT);
		if (v != null) output.press(out, "left_shift");
		output.press(out, key);
	}

	private void other(List<Event> out, String key, Event.Type edge, long now) {
		if (oneShot.swallowed.contains(key)) {
			if (edge == Event.Type.UP) oneShot.swallowed.remove(key);
			return;
		}
		boolean wrapped = oneShot.keys.containsKey(key);
		if (edge == Event.Type.DOWN) {
			cancel(null, false);
			if (mapped(key)) pressLayerKey(out, key);
			else if (wrapped) output.pass(out, key, edge);
			else struck(out, key, now);
			return;
		}
		if (!wrapped || edge == Event.Type.REPEAT) {
			output.pass(out, key, edge);
			return;
		}
		OneShot.Wrap wrap = oneShot.keys.remove(key);
		output.release(out, key);
		if (wrap == OneShot.Wrap.SHIFT) output.release(out, "left_shift");
	}

	private void key(List<Event> out, String key, Event.Type edge, long now) {
		if (edge == Event.Type.DOWN) physical.add(key);
		else if (edge == Event.Type.UP) physical.remove(key);
		if (undecided != null && !key.equals(undecided) && meanwhile(out, key, edge, now)) return;
		if (edge != Event.Type.DOWN) cancel(key, false);
		if (layerKeys.containsKey(key)) {
			String on = layerKeys.get(key);
			if (edge == Event.Type.DOWN) return;
			if (edge == Event.Type.UP) layerKeys.remove(key);
			out.add(Event.layerKey(on, key, edge));
			return;
		}
		if (natives.contains(key)) {
			if (edge == Event.Type.UP) natives.remove(key);
			output.pass(out, key, edge);
			return;
		}
		Bound b = bound.get(key);
		if (b == null) other(out, key, edge, now);
		else own(out, b, edge, now);
	}
}
