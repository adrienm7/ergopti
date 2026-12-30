// packages/features/shortcuts/src/android/engine/Trigger.java
package ergopti.shortcuts;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.List;

/**
 * What the user must strike, read from its name: « double-primary_c », « seq-primary_k-s », « release-left_ctrl-left_shift ».
 * The Java of grammar.lua over the same data; an unknown or misplaced step is refused, never guessed.
 */
public final class Trigger {

	public enum Kind {
		TAPS,
		SEQUENCE,
		RELEASE,
	}

	private enum Part {
		SLOT,
		MODIFIER,
		KEY,
		LEADER,
	}

	public final Kind kind;
	/** How many taps, or 0 when it counts none. */
	public final int count;
	public final List<String> steps;

	private Trigger(Kind kind, int count, List<String> steps) {
		this.kind = kind;
		this.count = count;
		this.steps = Collections.unmodifiableList(steps);
	}

	private static List<String> split(String text) {
		return new ArrayList<>(Arrays.asList(text.split(SequenceData.SEPARATOR, -1)));
	}

	/** What a step is, or null when it is none. */
	private static Part part(String step) {
		if (step.equals(SequenceData.LEADER)) return Part.LEADER;
		if (SequenceData.ROLES.contains(step)) return Part.MODIFIER;
		if (SequenceData.KEYS.contains(step)) return Part.KEY;
		return slot(step) ? Part.SLOT : null;
	}

	/** Whether this is modifiers in their order, each once, then a key. */
	private static boolean slot(String step) {
		String[] all = step.split("_", -1);
		int last = -1;
		for (int i = 0; i < all.length - 1; i++) {
			int rank = SequenceData.ROLES.indexOf(all[i]);
			if (rank <= last) return false;
			last = rank;
		}
		return all.length > 1 && SequenceData.KEYS.contains(all[all.length - 1]);
	}

	/** The key a step ends with: « c » of « primary_c », the step itself when it is a key or a modifier. */
	static String key(String step) {
		return step.substring(step.lastIndexOf('_') + 1);
	}

	/** Whether it asks for more taps than any key counts. */
	static boolean tooManyTaps(String trigger) {
		String head = split(trigger).get(0);
		if (!head.startsWith(SequenceData.TAPS_PREFIX)) return false;
		String digits = head.substring(SequenceData.TAPS_PREFIX.length());
		if (digits.isEmpty() || digits.charAt(0) == '0') return false;
		for (int i = 0; i < digits.length(); i++) if (digits.charAt(i) < '0' || digits.charAt(i) > '9') return false;
		return (
			digits.length() > String.valueOf(SequenceData.MOST_TAPS).length() ||
			Integer.parseInt(digits) > SequenceData.MOST_TAPS
		);
	}

	/** The trigger of this name, or null when it is none. */
	public static Trigger parse(String trigger) {
		List<String> steps = split(trigger);
		String head = steps.remove(0);
		if (head.equals(SequenceData.RELEASE)) return release(steps);
		int taps = SequenceData.TAPS.indexOf(head);
		boolean sequence = head.equals(SequenceData.SEQUENCE);
		if (taps < 0 && !sequence) return null;
		if (sequence ? steps.size() < 2 || steps.size() > SequenceData.MOST_STEPS : steps.size() != 1) return null;
		for (int i = 0; i < steps.size(); i++) if (misplaced(part(steps.get(i)), sequence, i == 0)) return null;
		return new Trigger(sequence ? Kind.SEQUENCE : Kind.TAPS, sequence ? 0 : taps + 2, steps);
	}

	private static boolean misplaced(Part part, boolean sequence, boolean first) {
		if (part == null) return true;
		switch (part) {
			case LEADER:
				return !sequence || !first;
			case KEY:
				// Alone at the start, it would run while typing.
				return first;
			case MODIFIER:
				return !first;
			default:
				return false;
		}
	}

	private static Trigger release(List<String> keys) {
		if (keys.size() != 2) return null;
		int one = SequenceData.RELEASED.indexOf(keys.get(0)),
			two = SequenceData.RELEASED.indexOf(keys.get(1));
		return one < 0 || two <= one ? null : new Trigger(Kind.RELEASE, 0, keys);
	}

	/** The name of a trigger. */
	public static String name(Kind kind, int count, List<String> steps) {
		String head =
			kind == Kind.TAPS
				? SequenceData.TAPS.get(count - 2)
				: kind == Kind.SEQUENCE
					? SequenceData.SEQUENCE
					: SequenceData.RELEASE;
		return head + SequenceData.SEPARATOR + String.join(SequenceData.SEPARATOR, steps);
	}

	/** Whether this step may be the leader key: a shortcut, or a modifier alone. */
	public static boolean leads(String step) {
		Part p = part(step);
		return p == Part.SLOT || p == Part.MODIFIER;
	}

	/** The steps with the leader key in place of its name, or null when there is none to put. */
	List<String> with(String leader) {
		if (!steps.contains(SequenceData.LEADER)) return steps;
		if (leader.isEmpty()) return null;
		List<String> all = new ArrayList<>(steps);
		Collections.replaceAll(all, SequenceData.LEADER, leader);
		return all;
	}
}
