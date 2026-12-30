// packages/features/shortcuts/src/android/engine/Sequences.java
package ergopti.shortcuts;

import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.TreeMap;

/**
 * The shortcuts struck several times or one after the other, decided from the steps and their times alone. The Java of
 * engine.lua, which says why each decision is what it is; both replay sequence_vectors.json. A step nothing starts with costs
 * one question: starts().
 */
public final class Sequences {

	/** What one step changes. */
	public static final class Decision {

		/** Whether the application must not get the key; whether the next step is waited for. */
		public boolean consume, waiting;
		/** The shortcut to run, or null. */
		public Shortcut fire;
		/** The step kept from the application that must now reach it, and how many times. */
		public String replay;
		public int replays;
		/** Why the wait ended, or null; the steps struck when none goes on that way. */
		public End ended;
		public List<String> unknown;
	}

	public enum End {
		ESCAPE,
		TIMEOUT,
		UNKNOWN,
	}

	/** One step of what may follow: the shortcut it runs, or the name of the group it opens. */
	public static final class Hint {

		public final String step, group;
		public final Shortcut runs;

		Hint(String step, Shortcut runs, String group) {
			this.step = step;
			this.runs = runs;
			this.group = group;
		}
	}

	/** A step that must be heard, and why. */
	public static final class First {

		public final String step;
		public boolean taps, sequence, swallow;

		First(String step) {
			this.step = step;
		}
	}

	private static final class Node {

		final Map<String, Node> children = new TreeMap<>();
		/** Those that end here, and those that go through here. */
		final List<Shortcut> ends = new ArrayList<>(),
			through = new ArrayList<>();
		final List<String> shown;

		Node(List<String> shown) {
			this.shown = shown;
		}
	}

	/** A count reached that a longer one could still replace, or presses kept from the application. */
	private static final class Held {

		final String step;
		final Shortcut due;
		final int times;
		final long deadline;

		Held(String step, Shortcut due, int times, long deadline) {
			this.step = step;
			this.due = due;
			this.times = times;
			this.deadline = deadline;
		}
	}

	private final int waitMs;
	/** Whether a step that continues nothing is told and kept, not left to the application. */
	private final boolean reports;
	private final MultiTap counter;
	private final Map<String, List<Shortcut>> taps = new TreeMap<>();
	private final Map<String, List<Shortcut>> released = new TreeMap<>();
	private final Map<String, First> first = new TreeMap<>();
	private final Node root = new Node(Collections.<String>emptyList());
	private final List<Shortcut.Problem> problems = new ArrayList<>();
	private Held held;
	private Node node;
	private long deadline;

	public Sequences(List<Shortcut> all, String leader, Set<String> taken, int windowMs, int waitMs, boolean reports) {
		if (waitMs < 1) throw new IllegalArgumentException("sequences: " + waitMs + " ms");
		this.waitMs = waitMs;
		this.reports = reports;
		counter = new MultiTap(windowMs, SequenceData.MOST_TAPS);
		for (Shortcut s : Shortcut.check(all, leader, taken, problems)) add(s);
	}

	private static void put(Map<String, List<Shortcut>> to, String key, Shortcut s) {
		List<Shortcut> l = to.get(key);
		if (l == null) to.put(key, (l = new ArrayList<>()));
		l.add(s);
	}

	private void add(Shortcut s) {
		String start = s.steps.get(0);
		if (s.parsed.kind == Trigger.Kind.RELEASE) {
			put(released, String.join(SequenceData.SEPARATOR, s.steps), s);
			return;
		}
		First f = first.get(start);
		if (f == null) first.put(start, (f = new First(start)));
		if (s.parsed.kind == Trigger.Kind.TAPS) {
			put(taps, start, s);
			f.taps = true;
			f.swallow |= s.swallow;
			return;
		}
		f.sequence = f.swallow = true;
		Node n = root;
		for (int i = 0; i < s.steps.size(); i++) {
			Node next = n.children.get(s.steps.get(i));
			if (next == null) n.children.put(s.steps.get(i), (next = new Node(s.parsed.steps.subList(0, i + 1))));
			next.through.add(s);
			n = next;
		}
		n.ends.add(s);
	}

	// ----- What the keyboard asks -----

	/** The shortcuts left out. */
	public List<Shortcut.Problem> problems() {
		return problems;
	}

	public List<First> firsts() {
		return new ArrayList<>(first.values());
	}

	/** The two keys of each release, in their order. */
	public List<List<String>> releases() {
		List<List<String>> all = new ArrayList<>();
		for (List<Shortcut> l : released.values()) all.add(l.get(0).steps);
		return all;
	}

	/** Whether this step may change something: no other needs to be told. */
	public boolean starts(String step) {
		return node != null || held != null || first.containsKey(step);
	}

	/** Whether another key may end something. */
	boolean idle() {
		return node == null && held == null && !counter.counts();
	}

	public boolean waits() {
		return node != null;
	}

	/** When time alone decides something, or -1. */
	public long due() {
		if (node == null) return held == null ? -1 : held.deadline;
		return held == null ? deadline : Math.min(deadline, held.deadline);
	}

	/** The steps struck so far, the leader by its name. */
	public List<String> path() {
		return node == null ? Collections.<String>emptyList() : node.shown;
	}

	/** What may follow. */
	public List<Hint> hints(String app) {
		List<Hint> all = new ArrayList<>();
		if (node != null) for (Map.Entry<String, Node> c : node.children.entrySet()) {
			Node n = c.getValue();
			if (pick(n.through, app) == null) continue;
			Shortcut runs = goesOn(n, app) ? null : pick(n.ends, app);
			all.add(new Hint(c.getKey(), runs, runs == null ? Trigger.name(Trigger.Kind.SEQUENCE, 0, n.shown) : null));
		}
		return all;
	}

	Shortcut released(List<String> pair, String app) {
		return pick(released.get(String.join(SequenceData.SEPARATOR, pair)), app);
	}

	private static Shortcut pick(List<Shortcut> all, String app) {
		if (all != null) for (Shortcut s : all) if (s.scope.holds(app)) return s;
		return null;
	}

	/** Whether a longer sequence applies: one of another application must keep none waiting here. */
	private static boolean goesOn(Node n, String app) {
		for (Node c : n.children.values()) if (pick(c.through, app) != null) return true;
		return false;
	}

	// ----- What happens -----

	/** A key nothing starts with went down. */
	public Decision interrupt() {
		counter.interrupt();
		return end(new Decision());
	}

	/** Everything stops: another field, a setting changed. */
	public Decision cancel() {
		counter.interrupt();
		Decision d = new Decision();
		d.ended = End.ESCAPE;
		d.consume = node != null;
		held = null;
		node = null;
		return d;
	}

	/** Time passed; null when it decided nothing. */
	public Decision tick(long now) {
		Decision d = null;
		if (node != null && now > deadline) {
			node = null;
			d = new Decision();
			d.ended = End.TIMEOUT;
		}
		return held == null || now <= held.deadline ? d : end(d == null ? new Decision() : d);
	}

	/** @param again Whether the key repeats because it is held. */
	public Decision press(String step, long now, String app, boolean again) {
		Decision d = tick(now);
		if (d == null) d = new Decision();
		d.ended = null;
		if (node != null) return next(step, now, app, again, d);
		if (again) return repeats(step, d);
		List<Shortcut> mine = new ArrayList<>();
		if (taps.containsKey(step)) for (Shortcut s : taps.get(step)) if (s.scope.holds(app)) mine.add(s);
		if (!mine.isEmpty()) return tap(mine, step, now, d);
		end(d);
		counter.interrupt();
		Node n = root.children.get(step);
		if (n != null && pick(n.through, app) != null) wait(n, now, d);
		return d;
	}

	private void wait(Node n, long now, Decision d) {
		node = n;
		deadline = now + waitMs;
		d.consume = d.waiting = true;
	}

	/** The run of taps ends with what it reached. */
	private Decision end(Decision d) {
		if (held == null) return d;
		if (held.due == null) {
			d.replay = held.step;
			d.replays = held.times;
		} else {
			counter.interrupt();
			d.fire = held.due;
		}
		held = null;
		return d;
	}

	/** The longest count runs at its press; a shorter one waits, since the run may still grow. */
	private Decision tap(List<Shortcut> mine, String step, long now, Decision d) {
		if (held != null && !held.step.equals(step)) {
			end(d);
			counter.interrupt();
		}
		int count = counter.tap(step, now),
			most = 0;
		Shortcut here = null;
		boolean swallow = false;
		for (Shortcut s : mine) {
			most = Math.max(most, s.parsed.count);
			swallow |= s.swallow;
			if (s.parsed.count == count && here == null) here = s;
		}
		held = null;
		if (here == null) {
			if (swallow) held = new Held(step, null, count, now + counter.windowMs);
			d.consume = swallow;
			return d;
		}
		d.consume = true;
		if (count < most) held = new Held(step, here, 0, now + counter.windowMs);
		else {
			counter.interrupt();
			d.fire = here;
		}
		return d;
	}

	private Decision next(String step, long now, String app, boolean again, Decision d) {
		d.consume = true;
		if (again) return d;
		if (step.equals(SequenceData.CANCEL)) {
			node = null;
			d.ended = End.ESCAPE;
			return d;
		}
		Node n = node.children.get(step);
		if (n != null && pick(n.through, app) != null) {
			Shortcut done = goesOn(n, app) ? null : pick(n.ends, app);
			if (done == null) wait(n, now, d);
			else {
				node = null;
				d.fire = done;
			}
			return d;
		}
		d.unknown = new ArrayList<>(node.shown);
		d.unknown.add(step);
		d.ended = End.UNKNOWN;
		d.consume = reports;
		node = null;
		return d;
	}

	/** A key held is no further tap: its run ends with what it reached. */
	private Decision repeats(String step, Decision d) {
		counter.repeated(step);
		if (held != null && held.step.equals(step)) end(d);
		First f = first.get(step);
		d.consume = f != null && f.sequence;
		return d;
	}
}
