// packages/features/shortcuts/src/android/engine/Shortcut.java
package ergopti.shortcuts;

import java.util.ArrayList;
import java.util.Collections;
import java.util.HashSet;
import java.util.List;
import java.util.Locale;
import java.util.Set;

/** A trigger and its action, where it applies, and what makes it impossible beside others: the Java of check.lua. */
public final class Shortcut {

	/** Where a shortcut applies: everywhere, in some applications only, or everywhere but in some. */
	public static final class Scope {

		public static final Scope ALL = new Scope(0, Collections.<String>emptySet());
		private final int mode;
		private final Set<String> apps;

		private Scope(int mode, Set<String> apps) {
			this.mode = mode;
			this.apps = apps;
		}

		/** The scope of this mode, one of SequenceData.SCOPES, or null when it is none or names no application. */
		public static Scope of(String mode, List<String> apps) {
			int at = SequenceData.SCOPES.indexOf(mode);
			if (at == 0) return ALL;
			if (at < 0 || apps.isEmpty() || apps.contains("")) return null;
			Set<String> all = new HashSet<>();
			for (String a : apps) all.add(a.toLowerCase(Locale.ROOT));
			return new Scope(at, all);
		}

		boolean holds(String app) {
			return mode == 0 || (mode == 1) == (app != null && apps.contains(app.toLowerCase(Locale.ROOT)));
		}

		/** Whether both may apply in one application. */
		boolean meets(Scope b) {
			if (mode == 0 || b.mode == 0 || (mode == 2 && b.mode == 2)) return true;
			if (mode == 1 && b.mode == 1) return !Collections.disjoint(apps, b.apps);
			return mode == 1 ? !b.apps.containsAll(apps) : !apps.containsAll(b.apps);
		}
	}

	/** Why a shortcut is left out. */
	public enum Refusal {
		INVALID,
		NO_LEADER,
		DUPLICATE,
		PREFIX,
		TOO_MANY_TAPS,
		DOUBLE_VS_SEQUENCE,
		SLOT_TAKEN,
		INVALID_SCOPE,
	}

	public static final class Problem {

		public final String trigger, other;
		public final Refusal why;

		Problem(String trigger, Refusal why, String other) {
			this.trigger = trigger;
			this.why = why;
			this.other = other;
		}
	}

	public final String trigger, action;
	/** Whether the first presses are kept from the application until the count is known. */
	final boolean swallow;
	final Scope scope;
	Trigger parsed;
	/** Its steps with the leader key in its place. */
	List<String> steps;

	/** @param scope Null when what the user wrote is no scope: check() says so. */
	public Shortcut(String trigger, String action, boolean swallow, Scope scope) {
		this.trigger = trigger;
		this.action = action;
		this.swallow = swallow;
		this.scope = scope;
	}

	/**
	 * The shortcuts that can live together, in their order.
	 *
	 * @param taken The shortcuts that already do something, which start nothing here.
	 * @param problems Receives those left out.
	 */
	public static List<Shortcut> check(List<Shortcut> all, String leader, Set<String> taken, List<Problem> problems) {
		if (!leader.isEmpty() && !Trigger.leads(leader)) throw new IllegalArgumentException("leader " + leader);
		List<Shortcut> kept = new ArrayList<>();
		for (Shortcut s : all) {
			Problem p = s.own(leader, taken);
			for (int i = 0; p == null && i < kept.size(); i++) p = s.beside(kept.get(i));
			if (p == null) kept.add(s);
			else problems.add(p);
		}
		return kept;
	}

	private Problem own(String leader, Set<String> taken) {
		if (Trigger.tooManyTaps(trigger)) return new Problem(
			trigger,
			Refusal.TOO_MANY_TAPS,
			String.valueOf(SequenceData.MOST_TAPS)
		);
		parsed = Trigger.parse(trigger);
		if (parsed == null || action.isEmpty()) return new Problem(trigger, Refusal.INVALID, null);
		if (scope == null) return new Problem(trigger, Refusal.INVALID_SCOPE, null);
		steps = parsed.with(leader);
		if (steps == null) return new Problem(trigger, Refusal.NO_LEADER, null);
		return taken.contains(steps.get(0)) ? new Problem(trigger, Refusal.SLOT_TAKEN, steps.get(0)) : null;
	}

	private Problem beside(Shortcut o) {
		if (!scope.meets(o.scope)) return null;
		if (parsed.kind != o.parsed.kind) return steps.get(0).equals(o.steps.get(0))
			? new Problem(trigger, Refusal.DOUBLE_VS_SEQUENCE, o.trigger)
			: null;
		if (parsed.count == o.parsed.count && steps.equals(o.steps)) return new Problem(
			trigger,
			Refusal.DUPLICATE,
			o.trigger
		);
		int least = Math.min(steps.size(), o.steps.size());
		return parsed.kind == Trigger.Kind.SEQUENCE &&
			steps.size() != o.steps.size() &&
			steps.subList(0, least).equals(o.steps.subList(0, least))
			? new Problem(trigger, Refusal.PREFIX, o.trigger)
			: null;
	}
}
