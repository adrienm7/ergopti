package keyboard;

import java.util.ArrayList;
import java.util.Calendar;
import java.util.Collections;
import java.util.Comparator;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.TreeSet;

/** What the user looks for among the copied texts: words, days, an hour of one day and an application. */
final class ClipFilter {

	/** The hours of a day are asked one by one; this one means all of them. */
	static final int ALL = -1;
	private String[] words = new String[0];
	/** The days asked, from the first midnight to the one after the last; 0 for every day. */
	long from, to;
	int hour = ALL;
	/** The package asked, or null for all. */
	String app;
	/** The group asked, or null for all. */
	String group;

	void typed(String s) {
		words = Emoji.split(s);
	}

	/** Asks the days from `ago` days before today, `count` of them. */
	void days(int ago, int count) {
		from = midnight(System.currentTimeMillis(), -ago);
		to = midnight(from, count);
		hour = ALL;
	}

	/** Asks the day that holds this moment. */
	void day(long at) {
		from = midnight(at, 0);
		to = midnight(at, 1);
		hour = ALL;
	}

	void everyDay() {
		from = to = 0;
		hour = ALL;
	}

	/** Whether these are the days asked. */
	boolean asks(int ago, int count) {
		long first = midnight(System.currentTimeMillis(), -ago);
		return to != 0 && from == first && to == midnight(first, count);
	}

	/** Whether only one day is asked, so that its hours can be chosen. */
	boolean oneDay() {
		return to != 0 && to == midnight(from, 1);
	}

	boolean empty() {
		return words.length == 0 && to == 0 && app == null && group == null;
	}

	/** The start of the day of a moment, some days later; a day may last 23 or 25 hours. */
	static long midnight(long at, int later) {
		Calendar c = Calendar.getInstance();
		c.setTimeInMillis(at);
		c.set(Calendar.HOUR_OF_DAY, 0);
		c.set(Calendar.MINUTE, 0);
		c.set(Calendar.SECOND, 0);
		c.set(Calendar.MILLISECOND, 0);
		c.add(Calendar.DATE, later);
		return c.getTimeInMillis();
	}

	static int hour(long at) {
		Calendar c = Calendar.getInstance();
		c.setTimeInMillis(at);
		return c.get(Calendar.HOUR_OF_DAY);
	}

	private boolean inDays(Clips.Clip k) {
		return to == 0 || (k.at >= from && k.at < to);
	}

	boolean keeps(Clips.Clip k) {
		if (!inDays(k) || (hour != ALL && hour(k.at) != hour) || (app != null && !app.equals(k.app))) return false;
		if (group != null && !group.equals(k.group)) return false;
		for (String w : words) if (!k.words().contains(" " + w)) return false;
		return true;
	}

	private static final Comparator<Clips.Clip> RANKED = new Comparator<Clips.Clip>() {
		public int compare(Clips.Clip a, Clips.Clip b) {
			return a.rank - b.rank;
		}
	};

	/** Those asked, the pinned ones first, in the order the user gave them. */
	List<Clips.Clip> of(List<Clips.Clip> all) {
		List<Clips.Clip> l = new ArrayList<Clips.Clip>();
		for (Clips.Clip k : all) if (k.pinned && keeps(k)) l.add(k);
		Collections.sort(l, RANKED);
		for (Clips.Clip k : all) if (!k.pinned && keeps(k)) l.add(k);
		return l;
	}

	/** The hours of the days asked when something was copied. */
	List<Integer> hours(List<Clips.Clip> all) {
		TreeSet<Integer> h = new TreeSet<Integer>();
		for (Clips.Clip k : all) if (inDays(k)) h.add(hour(k.at));
		return new ArrayList<Integer>(h);
	}

	/** One copied text of each application, the ones used the most first. */
	static List<Clips.Clip> apps(List<Clips.Clip> all) {
		final Map<String, Integer> count = new LinkedHashMap<String, Integer>();
		List<Clips.Clip> l = new ArrayList<Clips.Clip>();
		for (Clips.Clip k : all) {
			if (k.app.isEmpty()) continue;
			Integer n = count.get(k.app);
			if (n == null) l.add(k);
			count.put(k.app, n == null ? 1 : n + 1);
		}
		Collections.sort(
			l,
			new Comparator<Clips.Clip>() {
				public int compare(Clips.Clip a, Clips.Clip b) {
					return count.get(b.app) - count.get(a.app);
				}
			}
		);
		return l;
	}

	/** Each day when something was copied, the last one first, with how many texts it has. */
	static Map<Long, Integer> days(List<Clips.Clip> all) {
		Map<Long, Integer> days = new LinkedHashMap<Long, Integer>();
		long d = 0,
			next = 0;
		for (Clips.Clip k : all) {
			if (k.at < d || k.at >= next) {
				d = midnight(k.at, 0);
				next = midnight(k.at, 1);
			}
			Integer n = days.get(d);
			days.put(d, n == null ? 1 : n + 1);
		}
		return days;
	}
}
