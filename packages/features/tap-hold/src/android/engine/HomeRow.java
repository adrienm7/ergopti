// packages/features/tap-hold/src/android/engine/HomeRow.java
package ergopti.taphold;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;

/**
 * The home row modifiers: letters that hold Ctrl, Shift, Alt or the system key while they are held. The Java of
 * home_row.lua, which says why each decision is what it is; both replay the vectors of the home row. Every key goes in,
 * and leaves in the same order with the modifiers between.
 */
public final class HomeRow {
	/** What the machine is made of; keys are named as the caller names them. */
	public static final class Settings {
		/** What each key of the home row holds; the hand of each key, « left » or « right », none for both. */
		public Map<String, String> keys = new HashMap<>(), hands = new HashMap<>();
		/** The keys of a text, the modifiers, and the keys that are one-shot modifiers on a layer. */
		public Set<String> flow = new HashSet<>(), modifiers = new HashSet<>(), oneShot = new HashSet<>();
		public String escape;
		public boolean tapHold, oppositeHand;
		public int holdMs, priorIdleMs, quickTapMs, loneTapMs;
	}

	public interface Host {
		/** A key leaves, down or up. */
		void key(String key, boolean down);

		/** A modifier goes down, or up; unused when no key was struck under it. */
		void modifier(String modifier, boolean down, boolean unused);

		boolean layerActive();

		/** Asked only while this machine holds none. */
		boolean modifierHeld();

		/** Why a key became what it is. */
		void trace(String why);
	}

	private enum Role {
		HOLD,
		ONE_SHOT,
		SWALLOWED
	}

	private static final class Input {
		final String key;
		final boolean down;
		final long at;

		Input(String key, boolean down, long at) {
			this.key = key;
			this.down = down;
			this.at = at;
		}
	}

	private static final class Holding {
		final String key, modifier;
		final Role role;
		final long at;
		boolean used, cancels;

		Holding(String key, String modifier, Role role, long at) {
			this.key = key;
			this.modifier = modifier;
			this.role = role;
			this.at = at;
		}
	}

	private static final String LETTER = "letter",
		MODIFIER = "modifier";

	private final Settings set;
	private final Host host;
	private List<Input> queue = new ArrayList<>();
	private final Set<String> down = new HashSet<>();
	private final Map<String, Role> role = new HashMap<>();
	private List<Holding> holds = new ArrayList<>();
	private final Map<String, Integer> refs = new HashMap<>();
	private List<String> armed = new ArrayList<>(), wrapped;
	private String wrappedKey;
	private Long lastFlow;
	private final Map<String, Long> lastTap = new HashMap<>();
	private boolean flushing;
	/** Why the last decision was taken. */
	private String why;

	public HomeRow(Settings set, Host host) {
		this.set = set;
		this.host = host;
	}

	// ----- What leaves -----

	private void press(String modifier) {
		int n = refs.containsKey(modifier) ? refs.get(modifier) + 1 : 1;
		refs.put(modifier, n);
		if (n == 1) host.modifier(modifier, true, false);
	}

	private void release(String modifier, boolean unused) {
		int n = refs.containsKey(modifier) ? refs.get(modifier) - 1 : -1;
		if (n > 0) refs.put(modifier, n);
		else refs.remove(modifier);
		if (n == 0) host.modifier(modifier, false, unused);
	}

	private void unwrap() {
		if (wrapped == null) return;
		List<String> all = wrapped;
		wrapped = null;
		for (int i = all.size() - 1; i >= 0; i--) release(all.get(i), false);
	}

	/** Takes back the modifiers of a hand, or of both: those nothing used were letters after all. */
	private void retire(String hand, long at) {
		List<Holding> kept = new ArrayList<>(),
			unused = new ArrayList<>();
		for (Holding h : holds) {
			if (h.role != Role.HOLD || (hand != null && !hand.equals(set.hands.get(h.key)))) {
				kept.add(h);
				continue;
			}
			release(h.modifier, !h.used);
			role.put(h.key, Role.SWALLOWED);
			if (!h.used) unused.add(h);
		}
		holds = kept;
		for (Holding h : unused) {
			host.key(h.key, true);
			host.key(h.key, false);
			lastFlow = at;
		}
	}

	private void strike(Input e) {
		if (set.modifiers.contains(e.key)) {
			host.key(e.key, true);
			return;
		}
		if (e.key.equals(set.escape) && !armed.isEmpty()) {
			armed = new ArrayList<>();
			role.put(e.key, Role.SWALLOWED);
			return;
		}
		String hand = set.hands.get(e.key);
		if (set.oppositeHand && hand != null && !holds.isEmpty()) retire(hand, e.at);
		unwrap();
		for (Holding h : holds) h.used = true;
		if (!armed.isEmpty()) {
			wrapped = armed;
			wrappedKey = e.key;
			armed = new ArrayList<>();
			for (String m : wrapped) press(m);
		}
		if (set.flow.contains(e.key) && refs.isEmpty() && !host.layerActive()) lastFlow = e.at;
		host.key(e.key, true);
	}

	// ----- Decisions -----

	private static boolean within(long at, Long since, int term) {
		return since != null && at - since < term;
	}

	private boolean otherHandHolds(String key) {
		if (!set.oppositeHand) return false;
		String hand = set.hands.get(key);
		for (Holding h : holds) {
			String its = set.hands.get(h.key);
			if (h.role == Role.HOLD && !(its == null ? hand == null : its.equals(hand))) return true;
		}
		return false;
	}

	/** Why a key of the row is a letter at once, or null when it waits. */
	private String atOnce(Input e) {
		if (refs.isEmpty() && host.modifierHeld()) return "modifier_held";
		if (otherHandHolds(e.key)) return "shortcut";
		if (!armed.isEmpty()) return "one_shot";
		if (within(e.at, lastTap.get(e.key), set.quickTapMs)) return "quick_tap";
		return within(e.at, lastFlow, set.priorIdleMs) ? "typing" : null;
	}

	private String decideBy(Input head, Input e, Set<String> struck) {
		String hand = set.hands.get(e.key);
		boolean same = set.oppositeHand && hand != null && hand.equals(set.hands.get(head.key));
		if (!e.down) {
			if (e.key.equals(head.key)) return because("released_first", LETTER);
			if (!struck.contains(e.key)) return null;
			return same ? because("same_hand", LETTER) : because("nested", MODIFIER);
		}
		if (set.modifiers.contains(e.key)) return null;
		if (same && !set.keys.containsKey(e.key)) return because("same_hand", LETTER);
		struck.add(e.key);
		return null;
	}

	private String because(String reason, String became) {
		why = reason;
		return became;
	}

	private String decide(long now) {
		Input head = queue.get(0);
		Set<String> struck = new HashSet<>();
		for (int i = 1; i < queue.size(); i++) {
			String became = decideBy(head, queue.get(i), struck);
			if (became != null) return became;
		}
		return now - head.at >= set.holdMs ? because("delay", MODIFIER) : null;
	}

	private void oneShot(Input e) {
		String modifier = set.keys.get(e.key);
		Holding h = new Holding(e.key, modifier, Role.ONE_SHOT, e.at);
		h.cancels = armed.remove(modifier);
		role.put(e.key, Role.ONE_SHOT);
		holds.add(h);
		press(modifier);
		host.trace(h.cancels ? "one_shot_cancel" : "one_shot");
	}

	private void goDown(Input e) {
		if (set.keys.containsKey(e.key) && !flushing) {
			if (host.layerActive()) {
				if (set.oneShot.contains(e.key)) {
					oneShot(e);
					return;
				}
			} else if (set.tapHold) {
				String reason = atOnce(e);
				if (reason == null) {
					queue.add(e);
					return;
				}
				host.trace(reason);
			}
		}
		strike(e);
	}

	private void endHold(Input e) {
		for (int i = 0; i < holds.size(); i++) {
			Holding h = holds.get(i);
			if (!h.key.equals(e.key)) continue;
			if (h.role == Role.HOLD && !h.used && e.at - h.at <= set.loneTapMs) {
				retire(set.oppositeHand ? set.hands.get(h.key) : null, e.at);
				role.remove(h.key);
				return;
			}
			holds.remove(i);
			release(h.modifier, !h.used);
			if (h.role == Role.ONE_SHOT && !h.used && !h.cancels) armed.add(h.modifier);
			return;
		}
	}

	private void goUp(Input e) {
		Role was = role.remove(e.key);
		if (was == Role.SWALLOWED) return;
		if (was != null) {
			endHold(e);
			return;
		}
		if (set.keys.containsKey(e.key)) lastTap.put(e.key, e.at);
		host.key(e.key, false);
		if (wrapped != null && wrappedKey.equals(e.key)) unwrap();
	}

	private void admit(Input e) {
		if (!queue.isEmpty()) queue.add(e);
		else if (e.down) goDown(e);
		else goUp(e);
	}

	private void settle(long now) {
		while (!queue.isEmpty()) {
			String became = decide(now);
			if (became == null && flushing) became = because("stopped", LETTER);
			if (became == null) return;
			List<Input> waited = queue;
			Input head = waited.get(0);
			queue = new ArrayList<>();
			host.trace(why);
			if (became.equals(MODIFIER)) {
				String modifier = set.keys.get(head.key);
				role.put(head.key, Role.HOLD);
				holds.add(new Holding(head.key, modifier, Role.HOLD, head.at));
				press(modifier);
			} else strike(head);
			for (Input e : waited.subList(1, waited.size())) admit(e);
		}
	}

	// ----- The caller's side -----

	private boolean untouched(String key) {
		return (
			queue.isEmpty() &&
			!set.keys.containsKey(key) &&
			!role.containsKey(key) &&
			holds.isEmpty() &&
			armed.isEmpty() &&
			wrapped == null
		);
	}

	/** One event; false when the caller passes it on itself, unchanged. */
	public boolean event(Event.Type edge, String key, long at) {
		boolean known = down.contains(key);
		// Several systems tell a repeat as another press.
		if (edge == Event.Type.REPEAT || (edge == Event.Type.DOWN && known)) return !queue.isEmpty() || role.containsKey(key);
		boolean pressed = edge == Event.Type.DOWN;
		if (pressed) down.add(key);
		else down.remove(key);
		if (untouched(key)) {
			if (pressed && set.flow.contains(key) && !host.layerActive()) lastFlow = at;
			return false;
		}
		if (!queue.isEmpty()) settle(at);
		if (!pressed && !known && !role.containsKey(key) && queue.isEmpty()) return false;
		admit(new Input(key, pressed, at));
		settle(at);
		return true;
	}

	/** When tick() decides something, or -1. */
	public long deadline() {
		return queue.isEmpty() ? -1 : queue.get(0).at + set.holdMs;
	}

	public void tick(long now) {
		if (!queue.isEmpty()) settle(now);
	}

	/** A click: the modifiers down were used. */
	public void pointer() {
		for (Holding h : holds) h.used = true;
	}

	/** Writes what waits, whatever the delay. */
	public void typeWaiting(long now) {
		boolean before = flushing;
		flushing = true;
		settle(now);
		flushing = before;
	}

	/** Lets go of everything. */
	public void releaseAll(long now) {
		typeWaiting(now);
		unwrap();
		for (int i = holds.size() - 1; i >= 0; i--) {
			Holding h = holds.get(i);
			role.put(h.key, Role.SWALLOWED);
			release(h.modifier, !h.used);
		}
		holds = new ArrayList<>();
		armed = new ArrayList<>();
		lastFlow = null;
		lastTap.clear();
	}

	/** Ends the keys whose release never came: the hand holds none. */
	public void reconcile(long now) {
		for (String key : new ArrayList<>(down)) if (!event(Event.Type.UP, key, now)) host.key(key, false);
	}

	/** The keys under the fingers. */
	public Set<String> down() {
		return new HashSet<>(down);
	}

	/** The one-shot modifiers that wait for a key. */
	public String armed() {
		return String.join(" ", armed);
	}
}
