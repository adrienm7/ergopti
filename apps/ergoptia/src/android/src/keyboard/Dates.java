package keyboard;

import ergopti.hotstrings.Triggers;
import java.util.Calendar;

/**
 * The hotstrings that write today's date, those of the computers: td★, dt★ and date★ (dates.json). Their text changes
 * every day, so they are no line of a family's file: the key asks them after the shipped hotstrings found nothing.
 */
final class Dates {

	/** The setting that turns them on; off until the user chooses, as on the computers. */
	static final String ON = "dates";

	private Dates() {}

	/** What typing `key` after `before` replaces with the date of `day`, or null. */
	static Hotstrings.Edit match(String before, String key, Calendar day) {
		if (!Hotstrings.MAGIC.equals(key)) return null;
		String tail = Hotstrings.lower(before),
			best = null,
			format = null;
		for (int i = 0; i < Shared.Dates.RULES_TRIGGER.length; i++) {
			String t = Shared.Dates.RULES_TRIGGER[i];
			int at = before.length() - t.length();
			if (!tail.endsWith(t) || (best != null && best.length() >= t.length())) continue;
			// A trigger ends a word that it begins too: « update★ » writes no date.
			if (at > 0 && Triggers.isInWord(before.codePointBefore(at))) continue;
			best = t;
			format = Shared.Dates.RULES_FORMAT[i];
		}
		if (best == null) return null;
		Hotstrings.Edit e = new Hotstrings.Edit();
		e.remove = best.length();
		e.insert = format(format, day);
		e.restore = before.substring(before.length() - best.length());
		e.trigger = e.restore + Hotstrings.MAGIC;
		return e;
	}

	/** The day in a format of dates.json: YYYY, MM, DD, D, dddd and MMMM; every other character stays. */
	static String format(String format, Calendar day) {
		StringBuilder b = new StringBuilder();
		for (int i = 0; i < format.length(); ) {
			if (format.startsWith("dddd", i)) {
				b.append(Shared.Dates.WEEKDAYS[day.get(Calendar.DAY_OF_WEEK) - Calendar.SUNDAY]);
				i += 4;
			} else if (format.startsWith("MMMM", i)) {
				b.append(Shared.Dates.MONTHS[day.get(Calendar.MONTH) - Calendar.JANUARY]);
				i += 4;
			} else if (format.startsWith("YYYY", i)) {
				b.append(String.format(java.util.Locale.ROOT, "%04d", day.get(Calendar.YEAR)));
				i += 4;
			} else if (format.startsWith("MM", i)) {
				b.append(String.format(java.util.Locale.ROOT, "%02d", day.get(Calendar.MONTH) - Calendar.JANUARY + 1));
				i += 2;
			} else if (format.startsWith("DD", i)) {
				b.append(String.format(java.util.Locale.ROOT, "%02d", day.get(Calendar.DAY_OF_MONTH)));
				i += 2;
			} else if (format.startsWith("D", i)) {
				b.append(day.get(Calendar.DAY_OF_MONTH));
				i += 1;
			} else b.append(format.charAt(i++));
		}
		return b.toString();
	}
}
