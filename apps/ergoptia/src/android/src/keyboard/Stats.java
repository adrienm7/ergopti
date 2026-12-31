package keyboard;

import android.content.Context;
import android.content.SharedPreferences;
import java.util.Arrays;
import java.util.GregorianCalendar;
import java.util.Locale;
import java.util.Map;
import java.util.TreeMap;

/**
 * How much was typed each day, as the computers count it (the metrics service): five numbers for each day, in a
 * file of their own that no exported copy of the settings takes. It hears that a key was pressed and how many
 * characters were written, never which ones, nor in which application.
 */
final class Stats {

	static final String ON = "stats",
		BAR = "statsBar",
		/** The file of the numbers, apart from the settings. */
		FILE = "typing";
	/** The characters of a word: the canon of metrics.lua and metrics_wpm.js, which wpm_vectors.json holds. */
	static final double WORD = Shared.Tuning.STATS_WORD_LENGTH;
	private static final double MINUTE_MS = java.util.concurrent.TimeUnit.MINUTES.toMillis(1);

	/** What one day, or several, add up to. */
	static final class Day {

		/** The keys that write or erase, and those of them that erase. */
		int keys, errors;
		/** The milliseconds between two keys, without the long pauses. */
		long time;
		/** The characters a hotstring, a correction or a suggestion wrote, and those they took the place of. */
		int produced, replaced;

		void add(Day d) {
			keys += d.keys;
			errors += d.errors;
			time += d.time;
			produced += d.produced;
			replaced += d.replaced;
		}

		void clear() {
			keys = errors = produced = replaced = 0;
			time = 0;
		}

		/** The words per minute, with the text the keyboard wrote by itself. */
		double speed() {
			return Stats.speed(keys + Math.max(0, produced - replaced), time, WORD);
		}

		String write() {
			return keys + "," + errors + "," + time + "," + produced + "," + replaced;
		}

		static Day read(String s) {
			String[] f = s.split(",");
			Day d = new Day();
			d.keys = Integer.parseInt(f[0]);
			d.errors = Integer.parseInt(f[1]);
			d.time = Long.parseLong(f[2]);
			d.produced = Integer.parseInt(f[3]);
			d.replaced = Integer.parseInt(f[4]);
			return d;
		}
	}

	/** The words per minute; no time or no character gives 0. */
	static double speed(int characters, double ms, double word) {
		return characters > 0 && ms > 0 ? characters / word / (ms / MINUTE_MS) : 0;
	}

	// ----- The days -----

	/** Each day by its date, « 2026-12-29 », shared by the keyboard and its settings; null until it is read. */
	private static TreeMap<String, Day> known;

	private static SharedPreferences file(Context c) {
		return c.getSharedPreferences(FILE, Context.MODE_PRIVATE);
	}

	/** The days of the file, those older than the longest period shown erased. */
	private static TreeMap<String, Day> days(Context c, long now) {
		if (known != null) return known;
		known = new TreeMap<String, Day>();
		int longest = 0;
		for (int days : Shared.Statistics.PERIODS_DAYS) longest = Math.max(longest, days);
		String first = first(longest, now);
		SharedPreferences.Editor old = null;
		for (Map.Entry<String, ?> e : file(c).getAll().entrySet())
			if (e.getKey().compareTo(first) >= 0) known.put(e.getKey(), Day.read((String) e.getValue()));
			else old = (old == null ? file(c).edit() : old).remove(e.getKey());
		if (old != null) old.apply();
		return known;
	}

	/** The dates are those of the computers, whatever the calendar of the phone. */
	private static GregorianCalendar midnight(long now) {
		GregorianCalendar d = new GregorianCalendar();
		d.setTimeInMillis(now);
		d.set(GregorianCalendar.HOUR_OF_DAY, 0);
		d.set(GregorianCalendar.MINUTE, 0);
		d.set(GregorianCalendar.SECOND, 0);
		d.set(GregorianCalendar.MILLISECOND, 0);
		return d;
	}

	private static String name(GregorianCalendar d) {
		return String.format(
			Locale.ROOT,
			"%04d-%02d-%02d",
			d.get(GregorianCalendar.YEAR),
			d.get(GregorianCalendar.MONTH) + 1,
			d.get(GregorianCalendar.DAY_OF_MONTH)
		);
	}

	/** The first of so many days, the last one being today. */
	private static String first(int days, long now) {
		GregorianCalendar d = midnight(now);
		d.add(GregorianCalendar.DAY_OF_MONTH, 1 - days);
		return name(d);
	}

	/** What the last days add up to, today included. */
	static Day sum(Context c, int days, long now) {
		Day all = new Day();
		for (Day d : days(c, now).tailMap(first(days, now)).values()) all.add(d);
		return all;
	}

	/** Erases every number; the keyboard that is open starts again from nothing too. */
	static void forget(Context c) {
		// The days stay, empty: the open keyboard holds the one of today.
		if (known != null) for (Day d : known.values()) d.clear();
		file(c).edit().clear().apply();
	}

	// ----- The keys -----

	private final Context c;
	private boolean listens;
	/** When the last key was pressed, or 0 after a silence nothing is known of. */
	private long previous;
	/** Today, when it begins and when it ends. */
	private Day day;
	private String date;
	private long from, to;
	private boolean dirty;
	/** When characters were written lately and how many each time, the oldest first, for the speed of the moment. */
	private long[] times = new long[ROOM];
	private int[] counts = new int[ROOM];
	private int size;
	private long lastWritten;
	private static final int ROOM = Shared.Tuning.STATS_ROOM;

	Stats(Context c) {
		this.c = c;
	}

	/** Another field: whether it is counted. A password never is, nor a private field. */
	void field(boolean counts) {
		if (listens && !counts) {
			// The next key does not tell the time spent there either.
			previous = lastWritten = 0;
			size = 0;
		}
		listens = counts;
	}

	boolean listens() {
		return listens;
	}

	private Day today(long now) {
		if (day != null && now >= from && now < to) return day;
		save();
		GregorianCalendar d = midnight(now);
		date = name(d);
		from = d.getTimeInMillis();
		d.add(GregorianCalendar.DAY_OF_MONTH, 1);
		to = d.getTimeInMillis();
		day = days(c, now).get(date);
		if (day == null) known.put(date, (day = new Day()));
		return day;
	}

	/** A key was pressed that writes a character, or erases. */
	void key(boolean erases, long now) {
		if (!listens) return;
		Day d = today(now);
		d.keys++;
		if (erases) d.errors++;
		// A clock set back tells nothing of the time between two keys, and what was written « later » is of no moment.
		if (now < previous) size = 0;
		long delay = previous == 0 ? 0 : Math.max(0, now - previous);
		if (delay <= Shared.Statistics.TIMINGS_PAUSE) d.time += delay;
		previous = now;
		dirty = true;
		if (!erases) record(1, now);
	}

	/** The keyboard wrote characters by itself in the place of others, the key that asked for it included. */
	void wrote(int count, int over, long now) {
		if (!listens || (count == 0 && over == 0)) return;
		Day d = today(now);
		d.produced += count;
		d.replaced += over;
		dirty = true;
		for (int left = over; left > 0 && size > 0; ) {
			int taken = Math.min(left, counts[size - 1]);
			left -= taken;
			if ((counts[size - 1] -= taken) == 0) size--;
		}
		if (count > 0) record(count, now);
	}

	private void record(int count, long now) {
		if (size == times.length) {
			prune(now);
			if (size == times.length) {
				times = Arrays.copyOf(times, 2 * size);
				counts = Arrays.copyOf(counts, 2 * size);
			}
		}
		times[size] = now;
		counts[size++] = count;
		lastWritten = now;
	}

	private void prune(long now) {
		int gone = 0;
		while (gone < size && now - times[gone] > Shared.Statistics.TIMINGS_WINDOW) gone++;
		if (gone == 0) return;
		size -= gone;
		System.arraycopy(times, gone, times, 0, size);
		System.arraycopy(counts, gone, counts, 0, size);
	}

	/** The words per minute of the last seconds, 0 after a silence. */
	int speed(long now) {
		prune(now);
		if (size == 0 || now - lastWritten > Shared.Statistics.TIMINGS_IDLE) return 0;
		int n = 0;
		for (int i = 0; i < size; i++) n += counts[i];
		if (n <= 1) return 0;
		return (int) Math.floor(speed(n, Math.max(now - times[0], Shared.Statistics.TIMINGS_LEAST), WORD) + .5);
	}

	/** When a character was last written, 0 when none was in this field. */
	long last() {
		return lastWritten;
	}

	/** Writes the day, on another thread. */
	void save() {
		// Nothing left: the numbers were erased meanwhile.
		if (dirty && (day.keys > 0 || day.produced > 0)) file(c).edit().putString(date, day.write()).apply();
		dirty = false;
	}

	/** Forgets what was read, for the tests alone: another start of the application. */
	static void restart() {
		known = null;
	}
}
