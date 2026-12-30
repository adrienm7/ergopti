package keyboard;

import android.content.DialogInterface;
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
	private final Reglages page;
	private final Ui ui;

	StrikesPage(Reglages page, Ui ui) {
		this.page = page;
		this.ui = ui;
	}

	/** The actions, whose first one takes the shortcut away. */
	private static String[] actions() {
		String[] names = Gestes.NAMES.clone();
		names[Arrays.asList(Gestes.IDS).indexOf(Gestes.NONE)] = Shared.Strikes.REMOVE;
		return names;
	}

	void rows() {
		List<String> all = Strikes.triggers(ui.prefs);
		List<String> once = Strikes.once(ui.prefs);
		if (all.isEmpty() && once.isEmpty()) ui.note(Shared.Sequences.EMPTY);
		for (String s : once) line(Strikes.step(s), Strikes.ONCE + s);
		for (String t : all) line(Strikes.named(t), Strikes.KEY + t);
		ui.button(
			Shared.Sequences.ADD,
			false,
			new Act() {
				void run() {
					kind();
				}
			}
		);
	}

	private void line(String name, String key) {
		String now = ui.prefs.getString(key, Gestes.NONE);
		page.action(name, Gestes.name(ui.a, now), actions(), now, key);
	}

	/** What to do with the line that was chosen. */
	private abstract static class Chosen implements DialogInterface.OnClickListener {

		abstract void at(int i);

		@Override
		public final void onClick(DialogInterface d, int i) {
			d.dismiss();
			at(i);
		}
	}

	private void ask(String title, List<String> names, Chosen then) {
		ui.pick(title, names.toArray(new String[0]), -1, then);
	}

	private void kind() {
		final int most = SequenceData.MOST_TAPS;
		List<String> names = new ArrayList<String>();
		names.add(taps(1));
		for (int n = 2; n <= most; n++) names.add(taps(n));
		names.add(Shared.Sequences.KIND_SEQUENCE);
		names.add(Shared.Sequences.KIND_RELEASE);
		ask(
			Shared.Sequences.ADD,
			names,
			new Chosen() {
				void at(int i) {
					if (i > most) together();
					else step(i < most ? i + 1 : 0, new ArrayList<String>());
				}
			}
		);
	}

	private void together() {
		final List<List<String>> pairs = new ArrayList<List<String>>();
		List<String> names = new ArrayList<String>();
		List<String> keys = SequenceData.RELEASED;
		for (int a = 0; a < keys.size(); a++) for (int b = a + 1; b < keys.size(); b++) {
			pairs.add(Arrays.asList(keys.get(a), keys.get(b)));
			names.add(Strikes.released(pairs.get(pairs.size() - 1)));
		}
		ask(
			Shared.Sequences.KIND_RELEASE,
			names,
			new Chosen() {
				void at(int i) {
					made(Trigger.name(Trigger.Kind.RELEASE, 0, pairs.get(i)));
				}
			}
		);
	}

	/**
	 * One step: a modifier alone, only first, or a key, alone or under modifiers.
	 *
	 * @param count How many taps, once only for a key under modifiers, or 0 for keys one after the other.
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
		if (count != 1) {
			ids.addAll(Arrays.asList(first ? Shared.Sequences.ALONE_ID : Shared.Sequences.KEYS_ID));
			names.addAll(Arrays.asList(first ? Shared.Sequences.ALONE_NAME : Shared.Sequences.KEYS_NAME));
		}
		final int under = ids.size();
		ids.addAll(Arrays.asList(Shared.Sequences.UNDER_ID));
		for (String n : Shared.Sequences.UNDER_NAME) names.add(n + PLUS);
		ask(
			asked(count, steps),
			names,
			new Chosen() {
				void at(int i) {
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
		return count == 1 ? Shared.Strikes.ONCE : Shared.Sequences.KIND_TAPS.replace("{n}", String.valueOf(count));
	}

	private void key(final int count, final List<String> steps, final String under, String name) {
		ask(
			asked(count, steps) + "\n" + name + PLUS,
			Arrays.asList(Shared.Sequences.KEYS_NAME),
			new Chosen() {
				void at(int i) {
					added(count, steps, under + "_" + Shared.Sequences.KEYS_ID[i]);
				}
			}
		);
	}

	private void added(int count, List<String> steps, String step) {
		List<String> all = new ArrayList<String>(steps);
		all.add(step);
		if (count == 1) made(Strikes.step(step), Strikes.ONCE + step, Strikes.refusedOnce(ui.prefs, step));
		else if (count > 0) made(Trigger.name(Trigger.Kind.TAPS, count, all));
		else if (all.size() == SequenceData.MOST_STEPS) made(Trigger.name(Trigger.Kind.SEQUENCE, 0, all));
		else step(0, all);
	}

	private void made(String trigger) {
		made(Strikes.named(trigger), Strikes.KEY + trigger, Strikes.refused(ui.prefs, trigger));
	}

	/** The keys are known: what they do is the last question, unless something forbids them. */
	private void made(String name, String key, String refused) {
		if (refused != null) ui.say(refused);
		else page.chooseAction(name + "\n" + Shared.Strikes.ACTION, Gestes.NAMES, Gestes.NONE, key);
	}
}
