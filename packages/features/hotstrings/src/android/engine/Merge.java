// packages/features/hotstrings/src/android/engine/Merge.java
package ergopti.hotstrings;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;

/** What a computer brings beside the hotstrings of a phone: nothing changes before each question has its answer. */
public final class Merge {

	/** What becomes of an abbreviation that both have. */
	public enum Choice {
		/** The one of the phone stays. */
		KEEP,
		/** The one of the computer takes its place. */
		REPLACE,
		/** Both go. */
		NEITHER
	}

	/** The same abbreviation on both sides, not alike. */
	public static final class Clash {

		public final Exchange.Entry mine, theirs;

		Clash(Exchange.Entry mine, Exchange.Entry theirs) {
			this.mine = mine;
			this.theirs = theirs;
		}
	}

	private final List<Exchange.Entry> mine;
	public final List<Exchange.Entry> added = new ArrayList<Exchange.Entry>();
	public final List<Clash> asked = new ArrayList<Clash>();
	/** How many the phone already has as they are. */
	public final int same;

	public Merge(List<Exchange.Entry> mine, List<Exchange.Entry> theirs) {
		this.mine = mine;
		Map<String, Exchange.Entry> first = new HashMap<String, Exchange.Entry>();
		for (Exchange.Entry e : mine) if (!first.containsKey(e.trigger)) first.put(e.trigger, e);
		int alike = 0;
		for (Exchange.Entry e : theirs) {
			Exchange.Entry now = first.get(e.trigger);
			if (now == null) added.add(e);
			else if (now.output.equals(e.output) && now.flags == e.flags) alike++;
			else asked.add(new Clash(now, e));
		}
		same = alike;
	}

	/**
	 * What the phone has then.
	 * @param answers One for each question, in the same order.
	 */
	public List<Exchange.Entry> result(List<Choice> answers) {
		Map<String, Exchange.Entry> taken = new HashMap<String, Exchange.Entry>();
		Set<String> gone = new HashSet<String>();
		for (int i = 0; i < asked.size(); i++) {
			Clash clash = asked.get(i);
			if (answers.get(i) == Choice.KEEP) continue;
			gone.add(clash.mine.trigger);
			if (answers.get(i) == Choice.REPLACE) taken.put(clash.mine.trigger, clash.theirs);
		}
		List<Exchange.Entry> all = new ArrayList<Exchange.Entry>();
		for (Exchange.Entry e : mine) {
			Exchange.Entry in = gone.contains(e.trigger) ? taken.remove(e.trigger) : e;
			if (in != null) all.add(in);
		}
		all.addAll(added);
		return all;
	}
}
