package keyboard;

import ergopti.shortcuts.SequenceData;
import ergopti.shortcuts.Trigger;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;

/**
 * The shortcuts struck several times or in a row, in the settings: one line each, and a new one made from short lists, one
 * question at a time, so that it can be made without the keyboard and by a screen reader.
 */
final class StrikesPage {

	private static final String PLUS = " + …";
	private final Ui ui;
	private final Act again;

	StrikesPage(Ui ui, Act again) {
		this.ui = ui;
		this.again = again;
	}

	void rows() {
		for (String t : Strikes.triggers(ui.prefs)) Shortcuts.line(ui, Strikes.named(t), Strikes.KEY + t, again);
		ui.button(
			Shared.Strikes.ADD,
			false,
			new Act() {
				void run() {
					kind();
				}
			}
		);
	}

	private void ask(String title, List<String> names, ActionPick.Item then) {
		ActionPick.list(ui, title, names.toArray(new String[0]), then);
	}

	private void kind() {
		final int most = SequenceData.MOST_TAPS;
		List<String> names = new ArrayList<String>();
		for (int n = 2; n <= most; n++) names.add(taps(n));
		names.add(Shared.Sequences.KIND_SEQUENCE);
		ask(
			Shared.Strikes.ADD,
			names,
			new ActionPick.Item() {
				void chosen(int i) {
					step(i < most - 1 ? i + 2 : 0, new ArrayList<String>());
				}
			}
		);
	}

	/**
	 * One step: a modifier alone, only first, or a key, alone or under modifiers.
	 *
	 * @param count How many taps, or 0 for keys one after the other.
	 */
	private void step(final int count, final List<String> steps) {
		final List<String> ids = new ArrayList<String>();
		List<String> names = new ArrayList<String>();
		final boolean first = steps.isEmpty(),
			ends = steps.size() > 1;
		if (ends) {
			ids.add("");
			names.add(Shared.Strikes.FINISHED);
		}
		ids.addAll(Arrays.asList(first ? Shared.Sequences.ALONE_ID : Shared.Sequences.KEYS_ID));
		names.addAll(Arrays.asList(first ? Shared.Sequences.ALONE_NAME : Shared.Sequences.KEYS_NAME));
		final int under = ids.size();
		ids.addAll(Arrays.asList(Shared.Sequences.UNDER_ID));
		for (String n : Shared.Sequences.UNDER_NAME) names.add(n + PLUS);
		ask(
			asked(count, steps),
			names,
			new ActionPick.Item() {
				void chosen(int i) {
					if (i >= under) key(count, steps, ids.get(i), Shared.Sequences.UNDER_NAME[i - under]);
					else if (ends && i == 0) made(Trigger.name(Trigger.Kind.SEQUENCE, 0, steps));
					else {
						if (first && Strikes.claimed(ui.prefs, ids.get(i))) ui.say(Shared.Sequences.CLAIMED);
						added(count, steps, ids.get(i));
					}
				}
			}
		);
	}

	/** What is asked, under what is known so far: the lists look alike. */
	private static String asked(int count, List<String> steps) {
		String known = count > 0 ? taps(count) : steps.isEmpty() ? Shared.Sequences.KIND_SEQUENCE : Strikes.path(steps);
		return known + "\n" + Shared.Sequences.STEP.replace("{n}", String.valueOf(steps.size() + 1));
	}

	private static String taps(int count) {
		return Shared.Sequences.KIND_TAPS.replace("{n}", String.valueOf(count));
	}

	private void key(final int count, final List<String> steps, final String under, String name) {
		ask(
			asked(count, steps) + "\n" + name + PLUS,
			Arrays.asList(Shared.Sequences.KEYS_NAME),
			new ActionPick.Item() {
				void chosen(int i) {
					added(count, steps, under + "_" + Shared.Sequences.KEYS_ID[i]);
				}
			}
		);
	}

	private void added(int count, List<String> steps, String step) {
		List<String> all = new ArrayList<String>(steps);
		all.add(step);
		if (count > 0) made(Trigger.name(Trigger.Kind.TAPS, count, all));
		else if (all.size() == SequenceData.MOST_STEPS) made(Trigger.name(Trigger.Kind.SEQUENCE, 0, all));
		else step(0, all);
	}

	/** The keys are known: what they do is the last question, unless something forbids them. */
	private void made(String trigger) {
		String refused = Strikes.refused(ui.a, trigger);
		if (refused != null) ui.say(refused);
		else Shortcuts.action(ui, Strikes.named(trigger), Strikes.KEY + trigger, again);
	}
}
