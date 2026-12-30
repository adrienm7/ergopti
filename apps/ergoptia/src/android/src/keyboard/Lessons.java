package keyboard;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/** Training: the hotstring that would have written what was just typed in full. */
final class Lessons {

	static final String ON = "lessons";
	/** Fewer keys saved are not worth the look. */
	private static final int LEAST = Shared.Tuning.LESSONS_LEAST;

	/** The hotstrings by the last word of what they write. */
	private final Map<String, List<Hotstrings.Entry>> byEnd = new HashMap<String, List<Hotstrings.Entry>>();

	Lessons(Hotstrings h) {
		for (Hotstrings.Entry e : h.all) {
			String end = Learned.last(Hotstrings.lower(e.output));
			if (end.isEmpty() || saves(e) < LEAST) continue;
			List<Hotstrings.Entry> l = byEnd.get(end);
			if (l == null) byEnd.put(end, (l = new ArrayList<Hotstrings.Entry>(1)));
			l.add(e);
		}
	}

	static int saves(Hotstrings.Entry e) {
		return e.output.codePointCount(0, e.output.length()) - e.trigger.codePointCount(0, e.trigger.length());
	}

	/** What the bar shows of one: the abbreviation, what it writes on one line, and the keys it saves. */
	static String shown(Hotstrings.Entry e) {
		String out = e.output.replaceAll("\\s+", " ");
		int most = Shared.Tuning.LESSONS_SHOWN;
		return e.trigger + " → " + (out.length() > most ? out.substring(0, most).trim() + "…" : out) + "  −" + saves(e);
	}

	/** The hotstring that saves the most keys for the end of `text`, whatever its capitals; or null. */
	Hotstrings.Entry of(String text) {
		String low = Hotstrings.lower(text);
		List<Hotstrings.Entry> l = byEnd.get(Learned.last(low));
		Hotstrings.Entry best = null;
		if (l != null) for (Hotstrings.Entry e : l) {
			String out = Hotstrings.lower(e.output);
			int at = low.length() - out.length();
			if (!low.endsWith(out) || (at > 0 && Character.isLetterOrDigit(low.charAt(at - 1)))) continue;
			if (best == null || saves(e) > saves(best)) best = e;
		}
		return best;
	}
}
