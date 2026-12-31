package keyboard;

import java.time.DayOfWeek;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.time.temporal.ChronoUnit;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/**
 * Which notifications come, when, and what they say: a sum of what was counted and of what the user turned on, which asks
 * nothing of the phone. The iPhone has the same one, and both replay notice_vectors.json.
 */
final class Notices {

	/** When the user wants one kind. */
	static final class Choice {

		final int hour;
		final String days;

		Choice(int hour, String days) {
			this.hour = hour;
			this.days = days;
		}
	}

	/** One that will come. */
	static final class Due {

		final int kind;
		final LocalDateTime at;
		final String title, text;

		Due(int kind, LocalDateTime at, Map<String, Object> facts) {
			this.kind = kind;
			this.at = at;
			title = said(Shared.Notices.KINDS_TITLE[kind], facts);
			text = said(Shared.Notices.KINDS_TEXT[kind], facts);
		}

		String id() {
			return Shared.Notices.KINDS_ID[kind];
		}
	}

	/** What the settings add to the name of a kind, for its hour and its days. */
	static final String HOUR = "Hour",
		DAYS = "Days";
	private static final String ALL = "all",
		WORK = "work",
		END = "end";

	private Notices() {}

	/**
	 * What comes in the next days, the first one first.
	 *
	 * @param facts What is known of today, then of each day after it if nothing more is typed; the last one stands for the rest.
	 * @param on The kinds turned on, by their name.
	 * @param sent The day each kind last came.
	 * @param most How many the user accepts in a day.
	 */
	static List<Due> plan(
		List<Map<String, Object>> facts,
		Map<String, Choice> on,
		Map<String, LocalDate> sent,
		int most,
		LocalDateTime now
	) {
		List<Due> all = new ArrayList<Due>();
		Map<String, LocalDate> last = new HashMap<String, LocalDate>(sent);
		for (int i = 0; i < Shared.Notices.RULES_DAYS; i++) {
			LocalDate day = now.toLocalDate().plusDays(i);
			int room = most - Collections.frequency(last.values(), day);
			Map<String, Object> known = facts.get(Math.min(i, facts.size() - 1));
			// The kinds stand in the order of their importance.
			for (int k = 0; k < Shared.Notices.KINDS_ID.length && room > 0; k++) {
				String id = Shared.Notices.KINDS_ID[k];
				Choice c = on.get(id);
				if (c == null || !falls(c.days, day.getDayOfWeek())) continue;
				LocalDate before = last.get(id);
				if (before != null && day.isBefore(before.plusDays(Shared.Notices.KINDS_REST[k]))) continue;
				if (value(known, Shared.Notices.KINDS_FACT[k]) < Shared.Notices.KINDS_LEAST[k]) continue;
				LocalDateTime at = moment(k, day.atTime(c.hour, 0), now);
				if (at == null) continue;
				all.add(new Due(k, at, known));
				last.put(id, day);
				room--;
			}
		}
		Collections.sort(
			all,
			new Comparator<Due>() {
				public int compare(Due a, Due b) {
					return a.at.compareTo(b.at);
				}
			}
		);
		return all;
	}

	/** The next hour at which one of the kinds turned on may come, whatever is known then; null when none is on. */
	static LocalDateTime next(Map<String, Choice> on, LocalDateTime now) {
		LocalDateTime first = null;
		for (Choice c : on.values())
			// Its days come back within a week, today's hour being gone.
			for (int i = 0; i <= DayOfWeek.values().length; i++) {
				LocalDateTime at = now.toLocalDate().plusDays(i).atTime(c.hour, 0);
				if (!at.isAfter(now) || !falls(c.days, at.getDayOfWeek())) continue;
				if (first == null || at.isBefore(first)) first = at;
				break;
			}
		return first;
	}

	/** Which of so many the day has: each day another one, the same on both phones. */
	static int pick(LocalDate day, int count) {
		return (int) Math.floorMod(day.toEpochDay() * Shared.Notices.RULES_STRIDE, (long) count);
	}

	/** When one whose hour is `at` comes; null when it is too late for it. */
	private static LocalDateTime moment(int kind, LocalDateTime at, LocalDateTime now) {
		if (!at.isBefore(now)) return at;
		boolean waits = Shared.Notices.KINDS_AT[kind].equals("after");
		boolean late = waits
			? now.getHour() >= Shared.Notices.RULES_LATEST
			: ChronoUnit.MINUTES.between(at, now) >= Shared.Notices.RULES_GRACE;
		return late ? null : now;
	}

	/** Whether a day is one of those chosen: all, those of work, those of the end of the week, or one by its number. */
	private static boolean falls(String days, DayOfWeek day) {
		boolean end = day == DayOfWeek.SATURDAY || day == DayOfWeek.SUNDAY;
		if (days.equals(ALL)) return true;
		if (days.equals(WORK)) return !end;
		if (days.equals(END)) return end;
		return Integer.parseInt(days) == day.getValue();
	}

	private static int value(Map<String, Object> facts, String name) {
		Object v = facts.get(name);
		return v == null ? 0 : (Integer) v;
	}

	/** A text with its facts, each in the place of its name in braces, the digits of a number in groups of three. */
	private static String said(String text, Map<String, Object> facts) {
		StringBuilder all = new StringBuilder();
		int from = 0;
		for (int at = text.indexOf('{'); at >= 0; at = text.indexOf('{', from)) {
			int end = text.indexOf('}', at);
			String name = text.substring(at + 1, end);
			Object v = facts.get(name);
			all.append(text, from, at).append(v instanceof String ? (String) v : grouped(value(facts, name)));
			from = end + 1;
		}
		return all.append(text, from, text.length()).toString();
	}

	static String grouped(int n) {
		return String.valueOf(n).replaceAll("(?<=\\d)(?=(\\d{3})+$)", "\u202f");
	}
}
