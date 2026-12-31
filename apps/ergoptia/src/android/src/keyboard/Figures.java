package keyboard;

import android.content.Context;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.Comparator;
import java.util.GregorianCalendar;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/**
 * What a widget of the home screen shows for what the phone has stored, by the rules of widgets.md: the cases of
 * widget_vectors.json hold it to the other phone. A number that is not known is JSON’s null, never a zero.
 */
final class Figures {

	static final String STATE = "state",
		READY = "ready",
		EMPTY = "empty",
		OFF = "off",
		LOCKED = "locked";
	/** The calendar numbers its days from 1, and Saturday is the last; its months from 0. */
	static final int WEEK = GregorianCalendar.SATURDAY,
		HOURS = (int) java.util.concurrent.TimeUnit.DAYS.toHours(1);
	private static final int YEAR = Shared.Widgets.OPTIONS_PERIOD[Shared.Widgets.OPTIONS_PERIOD.length - 1],
		MONTHS = GregorianCalendar.DECEMBER + 1;
	private static final long MINUTE_MS = java.util.concurrent.TimeUnit.MINUTES.toMillis(1);
	private static final Stats.Day NOTHING = new Stats.Day();
	private static final String[] FINGERS = Shared.Widgets.FINGERS;

	/** Whether the statistics are counted. */
	boolean on = true;
	/** Today, in days since 1970, and the first day of the week of the country, 1 for Monday. */
	int today,
		weekStart = 1;
	/** The last days, today first; null where nothing was typed. */
	final Stats.Day[] days = new Stats.Day[YEAR];
	/** The hours of the last days, today first. */
	final Stats.Day[][] hours = new Stats.Day[Shared.Widgets.LIMITS_HOURS_DAYS][];
	Map<String, Integer> keys = new HashMap<String, Integer>(),
		languages = new HashMap<String, Integer>(),
		apps = new HashMap<String, Integer>();

	/** What this phone has stored. */
	static Figures of(Context c, long now) {
		Figures f = new Figures();
		f.on = Store.prefs(c).getBoolean(Stats.ON, Shared.Defaults.STATS);
		GregorianCalendar d = Stats.midnight(now);
		f.today = number(
			d.get(GregorianCalendar.YEAR),
			d.get(GregorianCalendar.MONTH) + 1,
			d.get(GregorianCalendar.DAY_OF_MONTH)
		);
		// Calendar counts from Sunday, 1.
		f.weekStart = ((new GregorianCalendar(Say.of(c).locale).getFirstDayOfWeek() + WEEK - 2) % WEEK) + 1;
		for (Map.Entry<String, Stats.Day> e : Stats.days(c, now).entrySet()) f.day(e.getKey(), e.getValue());
		for (Map.Entry<String, Stats.Day[]> e : Stats.hours(c, now).entrySet()) f.hours(e.getKey(), e.getValue());
		f.keys = Tally.read(c, Tally.KEYS, Store.layout(c).id);
		f.languages = Tally.read(c, Tally.LANGUAGES, "");
		f.apps = Tally.read(c, Tally.APPS, "");
		return f;
	}

	void day(String date, Stats.Day d) {
		int i = today - number(date);
		if (i >= 0 && i < days.length) days[i] = d;
	}

	void hours(String date, Stats.Day[] of) {
		int i = today - number(date);
		if (i >= 0 && i < hours.length) hours[i] = of;
	}

	// ----- Dates -----

	/** The days since 1 January 1970, each year beginning in March so that a leap day ends it. */
	static int number(int year, int month, int day) {
		int y = month > 2 ? year : year - 1,
			era = Math.floorDiv(y, 400),
			of = y - era * 400;
		return era * 146097 + of * YEAR + of / 4 - of / 100 + (153 * ((month + 9) % MONTHS) + 2) / 5 + day - 1 - 719468;
	}

	static int number(String date) {
		return number(
			Integer.parseInt(date.substring(0, 4)),
			Integer.parseInt(date.substring(5, 7)),
			Integer.parseInt(date.substring(8))
		);
	}

	/** The year, the month and the day of that number. */
	static int[] parts(int number) {
		int z = number + 719468,
			era = Math.floorDiv(z, 146097),
			of = z - era * 146097,
			y = (of - of / 1460 + of / 36524 - of / 146096) / YEAR,
			left = of - (YEAR * y + y / 4 - y / 100),
			m = (5 * left + 2) / 153,
			month = m < 10 ? m + 3 : m - 9;
		return new int[] { y + era * 400 + (month <= 2 ? 1 : 0), month, left - (153 * m + 2) / 5 + 1 };
	}

	static String date(int number) {
		int[] p = parts(number);
		return String.format(java.util.Locale.ROOT, "%04d-%02d-%02d", p[0], p[1], p[2]);
	}

	/** The place of a day in the week of the country. */
	int column(int number) {
		return Math.floorMod(Math.floorMod(number + 3, WEEK) + 1 - weekStart, WEEK);
	}

	// ----- Numbers -----

	private static int half(double v) {
		return (int) Math.floor(v + .5);
	}

	/** The day so many days ago. */
	private Stats.Day back(int n) {
		return days[n] != null ? days[n] : NOTHING;
	}

	private Stats.Day last(int n, int skip) {
		Stats.Day all = new Stats.Day();
		for (int i = skip; i < skip + n; i++) all.add(back(i));
		return all;
	}

	static Integer speed(Stats.Day d) {
		double v = d.speed();
		return v > 0 ? (Integer) half(v) : null;
	}

	/** The speed of a day typed long enough to have one. */
	private static Integer usable(Stats.Day d) {
		return d.time >= Shared.Widgets.LIMITS_DAY_LEAST_MS ? speed(d) : null;
	}

	static int words(Stats.Day d) {
		return half(Math.max(0, d.keys - 2 * d.errors + d.produced - d.replaced) / Stats.WORD);
	}

	private static Integer accuracy(Stats.Day d) {
		return d.keys == 0 ? null : (Integer) (100 - half((100d * d.errors) / d.keys));
	}

	private static int minutes(long ms) {
		return (int) (ms / MINUTE_MS);
	}

	private static Integer change(Integer now, Integer before) {
		return now == null || before == null || before == 0 ? null : (Integer) half((100d * (now - before)) / before);
	}

	/** Whole percents that add up to 100. */
	static int[] shares(final long[] v) {
		long all = 0;
		for (long n : v) all += n;
		int[] of = new int[v.length];
		if (all == 0) return of;
		final long whole = all;
		int left = 100;
		List<Integer> order = new ArrayList<Integer>();
		for (int i = 0; i < v.length; i++) {
			left -= of[i] = (int) ((v[i] * 100) / all);
			order.add(i);
		}
		Collections.sort(
			order,
			new Comparator<Integer>() {
				public int compare(Integer a, Integer b) {
					return Long.compare((v[b] * 100) % whole, (v[a] * 100) % whole);
				}
			}
		);
		for (int i = 0; i < left; i++) of[order.get(i)]++;
		return of;
	}

	private boolean reached(int n, int goal) {
		return goal > 0 ? words(back(n)) >= goal : back(n).keys > 0;
	}

	/** The days in a row until today, and the most of the year. */
	private int[] streak(int goal) {
		int now = 0,
			most = 0,
			run = 0;
		for (int i = reached(0, goal) ? 0 : 1; i < YEAR && reached(i, goal); i++) now++;
		for (int i = YEAR - 1; i >= 0; i--) most = Math.max(most, (run = reached(i, goal) ? run + 1 : 0));
		return new int[] { now, most };
	}

	/** The days of typing in a row that end so many days from now if nothing more is typed; 0 when none does. */
	int ending(int ahead) {
		return ahead == (reached(0, 0) ? 1 : 0) ? streak(0)[0] : 0;
	}

	/** The words of today once they reach the goal, else 0. */
	int reached(int goal) {
		return reached(0, goal) ? words(back(0)) : 0;
	}

	/** The speed of today when it is above that of every other day, else 0: the first day ever beats none. */
	int record() {
		Integer now = usable(back(0));
		if (now == null) return 0;
		boolean some = false;
		for (int i = 1; i < YEAR; i++) {
			Integer v = usable(back(i));
			if (v == null) continue;
			if (v >= now) return 0;
			some = true;
		}
		return some ? now : 0;
	}

	/** The days of this week, null for those to come. */
	private JSONArray week(int goal) {
		JSONArray of = new JSONArray();
		int now = column(today);
		for (int i = 0; i < WEEK; i++) of.put(i > now ? JSONObject.NULL : (Object) reached(now - i, goal));
		return of;
	}

	/** The best day, the first of two equal ones, or null. */
	private JSONArray best(boolean speed) {
		Integer most = null;
		int at = 0;
		for (int i = YEAR - 1; i >= 0; i--) {
			Integer v = speed ? usable(back(i)) : (Integer) words(back(i));
			if (v == null || v == 0 || (most != null && v <= most)) continue;
			most = v;
			at = i;
		}
		return most == null ? null : new JSONArray(Arrays.<Object>asList(most, date(today - at)));
	}

	private static JSONArray list(int[] v) {
		JSONArray a = new JSONArray();
		for (int n : v) a.put(n);
		return a;
	}

	private static JSONArray list(Object... v) {
		JSONArray a = new JSONArray();
		for (Object o : v) a.put(o == null ? JSONObject.NULL : o);
		return a;
	}

	private static int most(long[] v) {
		int at = 0;
		for (int i = 1; i < v.length; i++) if (v[i] > v[at]) at = i;
		return at;
	}

	/** The names of a total, the largest first, two equal ones by name. */
	private static List<String> order(final Map<String, Integer> of) {
		List<String> l = new ArrayList<String>(of.keySet());
		Collections.sort(
			l,
			new Comparator<String>() {
				public int compare(String a, String b) {
					int n = of.get(b).compareTo(of.get(a));
					return n != 0 ? n : a.compareTo(b);
				}
			}
		);
		return l;
	}

	private static long total(Map<String, Integer> of) {
		long all = 0;
		for (int n : of.values()) all += n;
		return all;
	}

	// ----- The widgets -----

	/** The answer being written. */
	private JSONObject out;

	private Figures put(String name, Object v) throws JSONException {
		out.put(name, v == null ? JSONObject.NULL : v);
		return this;
	}

	/** What a widget shows; its state alone when it has nothing to show. */
	JSONObject of(String widget, Choice o) {
		try {
			out = new JSONObject();
			String state = !on ? OFF : fill(widget, o) ? READY : EMPTY;
			if (!state.equals(READY)) out = new JSONObject();
			return out.put(STATE, state);
		} catch (JSONException e) {
			throw new IllegalStateException(widget, e);
		}
	}

	private boolean typed() {
		for (Stats.Day d : days) if (d != null && d.keys > 0) return true;
		return false;
	}

	private boolean fill(String widget, Choice o) throws JSONException {
		if (widget.equals("keys_heat")) return heat();
		if (widget.equals("hands")) return hands();
		if (widget.equals("hours")) return busy();
		if (widget.equals("languages")) return ranked(languages, Shared.Widgets.LIMITS_LANGUAGES);
		if (widget.equals("apps")) return ranked(apps, Shared.Widgets.LIMITS_APPS);
		if (!typed()) return false;
		Stats.Day now = back(0);
		if (widget.equals("speed_day")) return hourly(now);
		if (widget.equals("speed_trend")) return trend(o.period);
		if (widget.equals("goal")) {
			int n = words(now);
			put("words", n)
				.put("goal", o.goal)
				.put("percent", (int) ((100L * n) / o.goal));
			put("left", Math.max(0, o.goal - n))
				.put("week", week(o.goal))
				.put("today", column(today));
		} else if (widget.equals("streak")) {
			int goal = o.streak.equals("goal") ? o.goal : 0;
			int[] n = streak(goal);
			put("days", n[0]).put("record", n[1]).put("week", week(goal)).put("today", column(today));
		} else if (widget.equals("best_speed")) {
			JSONArray best = best(true);
			if (best == null) return false;
			put("speed", best.get(0)).put("date", best.get(1));
		} else if (widget.equals("accuracy")) {
			Stats.Day week = last(WEEK, 0);
			if (week.keys == 0) return false;
			JSONArray series = new JSONArray();
			for (int i = WEEK - 1; i >= 0; i--) series.put(accuracy(back(i)) == null ? JSONObject.NULL : accuracy(back(i)));
			put("accuracy", accuracy(week)).put("erased", week.errors).put("series", series);
			put("today", WEEK - 1).put("first", date(today - WEEK + 1));
		} else if (widget.equals("saved")) {
			Stats.Day d = last(o.period, 0);
			if (d.keys == 0) return false;
			long[] parts = new long[d.saved.length];
			JSONArray each = new JSONArray();
			for (int i = 0; i < parts.length; i++) each.put((int) (parts[i] = Math.max(0, d.saved[i])));
			put("saved", d.gain()).put("minutes", minutes((d.time * d.gain()) / d.keys));
			put("parts", each).put("shares", list(shares(parts)));
		} else if (widget.equals("words") || widget.equals("typing_time")) {
			int all = 0;
			JSONArray series = new JSONArray();
			for (int i = WEEK - 1; i >= 0; i--) {
				int v = widget.equals("words") ? words(back(i)) : minutes(back(i).time);
				series.put(v);
				all += v;
			}
			put("value", series.get(WEEK - 1))
				.put("series", series)
				.put("first", date(today - WEEK + 1))
				.put("total", all);
		} else if (widget.equals("compare")) {
			Stats.Day a = last(WEEK, 0),
				b = last(WEEK, WEEK);
			if (a.keys == 0 || b.keys == 0) return false;
			put("speed", list(speed(a), speed(b), change(speed(a), speed(b))));
			put("words", list(words(a), words(b), change(words(a), words(b))));
			put("accuracy", list(accuracy(a), accuracy(b), accuracy(a) - accuracy(b)));
		} else if (widget.equals("records")) put("speed", best(true)).put("words", best(false)).put("streak", streak(0)[1]);
		else if (widget.equals("number")) {
			Integer v = metric(o.metric, now);
			if (v == null) return false;
			put("metric", o.metric).put("value", v);
		} else if (widget.equals("dashboard")) {
			int n = words(now);
			put("speed", speed(now))
				.put("words", n)
				.put("percent", (int) ((100L * n) / o.goal))
				.put("goal", o.goal);
			put("accuracy", accuracy(now)).put("streak", streak(0)[0]).put("saved", now.gain());
		} else if (widget.equals("weekdays")) return weekdays();
		else if (widget.equals("year")) squares(o.goal);
		else throw new IllegalArgumentException("widget " + widget);
		return true;
	}

	private Integer metric(String id, Stats.Day d) {
		if (id.equals("speed")) return speed(d);
		if (id.equals("words")) return words(d);
		if (id.equals("time")) return minutes(d.time);
		if (id.equals("accuracy")) return accuracy(d);
		if (id.equals("saved")) return d.gain();
		if (id.equals("streak")) return streak(0)[0];
		throw new IllegalArgumentException("metric " + id);
	}

	private boolean hourly(Stats.Day now) throws JSONException {
		Integer[] v = new Integer[HOURS];
		int from = HOURS,
			to = -1,
			best = -1;
		for (int i = 0; hours[0] != null && i < HOURS; i++) {
			Stats.Day d = hours[0][i];
			if (d == null || d.time < Shared.Widgets.LIMITS_HOUR_LEAST_MS || (v[i] = speed(d)) == null) continue;
			from = Math.min(from, i);
			to = i;
			if (best < 0 || v[i] > v[best]) best = i;
		}
		if (to < 0 || speed(now) == null) return false;
		put("speed", speed(now))
			.put("change", change(speed(now), speed(back(1))))
			.put("from", from);
		put("series", list((Object[]) Arrays.copyOfRange(v, from, to + 1))).put("best", best);
		return true;
	}

	private boolean trend(int period) throws JSONException {
		Integer now = speed(last(period, 0));
		if (now == null) return false;
		Object[] v;
		if (period == YEAR) {
			v = new Object[MONTHS];
			Stats.Day[] of = new Stats.Day[MONTHS];
			int[] p = parts(today);
			for (int i = 0; i < YEAR; i++) {
				int[] q = parts(today - i);
				int m = MONTHS - 1 - ((p[0] - q[0]) * MONTHS + p[1] - q[1]);
				if (m < 0) break;
				if (of[m] == null) of[m] = new Stats.Day();
				of[m].add(back(i));
			}
			for (int i = 0; i < MONTHS; i++) v[i] = usable(of[i]);
		} else {
			v = new Object[period];
			for (int i = 0; i < period; i++) v[i] = usable(back(period - 1 - i));
		}
		boolean some = false;
		for (Object n : v) some |= n != null;
		if (!some) return false;
		Object[] each = new Object[Shared.Widgets.OPTIONS_PERIOD.length];
		for (int i = 0; i < each.length; i++) each[i] = speed(last(Shared.Widgets.OPTIONS_PERIOD[i], 0));
		put("speed", now).put("change", period == YEAR ? null : change(now, speed(last(period, period))));
		put("series", list(v)).put("periods", list(each));
		return true;
	}

	private boolean heat() throws JSONException {
		long all = total(keys);
		if (all == 0) return false;
		List<String> order = order(keys);
		double most = keys.get(order.get(0));
		JSONObject of = new JSONObject();
		JSONArray top = new JSONArray();
		for (String code : order) {
			of.put(code, half((1000 * keys.get(code)) / most));
			if (top.length() < Shared.Widgets.LIMITS_TOP_KEYS) top.put(list(code, half((1000d * keys.get(code)) / all)));
		}
		put("heat", of).put("top", top);
		return true;
	}

	private boolean hands() throws JSONException {
		long[] of = new long[FINGERS.length],
			two = new long[2];
		List<String> names = Arrays.asList(FINGERS);
		for (int i = 0; i < Shared.Fingers.KEYS_CODE.length; i++) {
			Integer n = keys.get(Shared.Fingers.KEYS_CODE[i]);
			int f = names.indexOf(Shared.Fingers.KEYS_FINGER[i]);
			if (n == null || f < 0) continue;
			of[f] += n;
			two[f < FINGERS.length / 2 ? 0 : 1] += n;
		}
		if (two[0] + two[1] == 0) return false;
		put("hands", list(shares(two))).put("fingers", list(shares(of)));
		return true;
	}

	private boolean busy() throws JSONException {
		long[] v = new long[HOURS];
		for (Stats.Day[] of : hours) for (int i = 0; of != null && i < HOURS; i++) if (of[i] != null) v[i] += of[i].time;
		int best = most(v);
		if (v[best] == 0) return false;
		JSONArray series = new JSONArray();
		for (long n : v) series.put(half((1000d * n) / v[best]));
		put("best", best).put("series", series);
		return true;
	}

	private boolean weekdays() throws JSONException {
		long[] sum = new long[WEEK],
			mean = new long[WEEK];
		int[] n = new int[WEEK];
		int all = 0;
		for (int i = 0; i < Shared.Widgets.LIMITS_WEEKDAYS_DAYS; i++) {
			if (back(i).keys == 0) continue;
			int at = column(today - i);
			sum[at] += words(back(i));
			n[at]++;
			all++;
		}
		if (all == 0) return false;
		JSONArray series = new JSONArray();
		for (int i = 0; i < WEEK; i++) series.put((int) (mean[i] = n[i] == 0 ? 0 : half((double) sum[i] / n[i])));
		put("best", most(mean)).put("series", series);
		return true;
	}

	private void squares(int goal) throws JSONException {
		int cells = WEEK * Shared.Widgets.LIMITS_WEEKS,
			start = today - column(today) - cells + WEEK,
			typed = 0;
		StringBuilder of = new StringBuilder();
		for (int i = 0; i < cells; i++) {
			int back = today - start - i;
			if (back < 0 || back >= YEAR) of.append('.');
			else if (back(back).keys == 0) of.append(0);
			else {
				of.append(1 + Math.min(3, (3L * words(back(back))) / goal));
				typed++;
			}
		}
		put("days", typed).put("from", date(start)).put("levels", of.toString());
	}

	private boolean ranked(Map<String, Integer> of, int most) throws JSONException {
		if (total(of) == 0) return false;
		List<String> order = order(of);
		int shown = Math.min(most, order.size());
		long[] v = new long[shown + 1];
		for (int i = 0; i < order.size(); i++) v[Math.min(i, shown)] += of.get(order.get(i));
		int[] shares = shares(v);
		put("names", new JSONArray(order.subList(0, shown))).put("shares", list(Arrays.copyOf(shares, shown)));
		put("rest", shares[shown]);
		return true;
	}

	/** What a list gives today: one more each day, from its first. */
	int pick(int length) {
		return Math.floorMod(today, length);
	}
}
