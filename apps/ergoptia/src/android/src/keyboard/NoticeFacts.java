package keyboard;

import android.content.Context;
import android.content.SharedPreferences;
import java.time.LocalDate;
import java.time.ZoneId;
import java.time.temporal.ChronoUnit;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.TimeUnit;

/**
 * What the notifications say, read from what the application already counts: today's facts, then those of each day after if
 * nothing more is typed. Only what a kind turned on needs is read. None holds a text the user typed.
 */
final class NoticeFacts {

	/** Its own file, which no backup takes: when a file of the settings was last saved, and what was already told. */
	static final String FILE = "noticed";
	private static final String SAVED = "saved",
		SEEN = "wordsSeen",
		READY = "ready";
	private static final String TRICK = "noticeTrick",
		EXERCISE = "noticeExercise",
		LANGUAGE = "noticeReady",
		BACKUP = "noticeBackup",
		WEEK = "noticeWeek",
		DAY = "noticeDay",
		WORDS = "noticeWords",
		PHRASE = "noticePhrase",
		STREAK = "noticeStreak",
		GOAL = "noticeGoal",
		RECORD = "noticeRecord";
	private static final int WEEK_DAYS = java.time.DayOfWeek.values().length;

	private NoticeFacts() {}

	private static SharedPreferences file(Context c) {
		return c.getSharedPreferences(FILE, Context.MODE_PRIVATE);
	}

	/** The figures of the statistics for each day to plan. Asked on the thread that draws, which owns them. */
	static List<Map<String, Object>> counted(Context c, Map<String, Notices.Choice> on, LocalDate today) {
		List<Map<String, Object>> all = new ArrayList<Map<String, Object>>();
		for (int i = 0; i < Shared.Notices.RULES_DAYS; i++) {
			long noon = today.plusDays(i).atTime(12, 0).atZone(ZoneId.systemDefault()).toInstant().toEpochMilli();
			Map<String, Object> f = new HashMap<String, Object>();
			if (on.containsKey(DAY)) figures(f, "day", Stats.sum(c, 1, noon));
			if (on.containsKey(WEEK)) figures(f, "week", Stats.sum(c, WEEK_DAYS, noon));
			all.add(f);
		}
		if (on.containsKey(STREAK) || on.containsKey(GOAL) || on.containsKey(RECORD)) compared(c, on, today, all);
		return all;
	}

	/** What the days before say of today, as the widgets do. Tomorrow has no goal reached and no record yet. */
	private static void compared(
		Context c,
		Map<String, Notices.Choice> on,
		LocalDate today,
		List<Map<String, Object>> all
	) {
		Figures of = Figures.of(c, today.atTime(12, 0).atZone(ZoneId.systemDefault()).toInstant().toEpochMilli());
		if (on.containsKey(STREAK)) for (int i = 0; i < all.size(); i++) all.get(i).put("streakAtRisk", of.ending(i));
		Map<String, Object> now = all.get(0);
		if (on.containsKey(RECORD)) now.put("record", of.record());
		if (!on.containsKey(GOAL)) return;
		int words = of.reached(Store.prefs(c).getInt("noticeGoalWords", Shared.Defaults.NOTICE_GOAL_WORDS));
		now.put("goal", words > 0 ? 1 : 0);
		now.put("dayWords", words);
	}

	/**
	 * Adds the facts read from files, for the kinds turned on.
	 *
	 * @param whole Whether those of the least important kinds are read too: they take long, and never take the place of others.
	 */
	static void read(
		Context c,
		Map<String, Notices.Choice> on,
		LocalDate today,
		List<Map<String, Object>> all,
		boolean whole
	) {
		List<Hotstrings.Entry> tricks = whole && on.containsKey(TRICK) ? tricks(c) : new ArrayList<Hotstrings.Entry>();
		boolean exercise = whole && on.containsKey(EXERCISE) && teaches(c);
		int words = whole && on.containsKey(WORDS) ? newWords(c) : 0;
		int phrase = on.containsKey(PHRASE) && PhraseBook.waits(c) ? 1 : 0;
		long age = on.containsKey(BACKUP) ? ChronoUnit.DAYS.between(saved(c, today), today) : 0;
		for (int i = 0; i < all.size(); i++) {
			Map<String, Object> f = all.get(i);
			if (on.containsKey(LANGUAGE)) f.put("ready", file(c).getInt(READY, 0));
			f.put("backupAge", (int) age + i);
			f.put("newWords", words);
			f.put("phrase", phrase);
			f.put("exercise", exercise ? 1 : 0);
			if (!tricks.isEmpty()) {
				Hotstrings.Entry e = tricks.get(Notices.pick(today.plusDays(i), tricks.size()));
				f.put("trick", 1);
				f.put("trigger", e.trigger);
				f.put("output", e.output);
			}
		}
	}

	private static void figures(Map<String, Object> f, String name, Stats.Day d) {
		f.put(name + "Keys", d.keys);
		f.put(name + "Speed", (int) Math.round(d.speed()));
		f.put(name + "Minutes", (int) TimeUnit.MILLISECONDS.toMinutes(d.time));
	}

	/** The hotstrings that come with the application, on one line and short enough to be read at a glance: never one of the user. */
	private static List<Hotstrings.Entry> tricks(Context c) {
		List<Hotstrings.Entry> l = new ArrayList<Hotstrings.Entry>();
		for (Hotstrings.Entry e : Store.shipped(c).all)
			if (
				Lessons.saves(e) >= Lessons.LEAST &&
				e.output.indexOf('\n') < 0 &&
				e.output.length() <= Shared.Tuning.LESSONS_SHOWN
			) l.add(e);
		return l;
	}

	private static boolean teaches(Context c) {
		Layout l = Store.layout(c);
		return l.big != null && l.big.teaches();
	}

	// ----- What was already told -----

	/** The words learned since the page of the words was last opened; from now on when it never was. */
	private static int newWords(Context c) {
		int now = new Learned(c).all().size();
		int seen = file(c).getInt(SEEN, -1);
		if (seen < 0 || now < seen) file(c)
			.edit()
			.putInt(SEEN, (seen = now))
			.apply();
		return now - seen;
	}

	/** The page of the learned words was opened with so many. */
	static void reviewed(Context c, int words) {
		file(c).edit().putInt(SEEN, words).apply();
	}

	/** The day a file of the settings was last saved; today when none is known. */
	private static LocalDate saved(Context c, LocalDate today) {
		String day = file(c).getString(SAVED, null);
		if (day == null) savedOn(c, today);
		return day == null ? today : LocalDate.parse(day);
	}

	static void savedOn(Context c, LocalDate day) {
		file(c).edit().putString(SAVED, day.toString()).apply();
	}

	/** The words of a language the user chose arrived. */
	static void ready(Context c) {
		if (Told.on(c).containsKey(LANGUAGE)) file(c).edit().putInt(READY, 1).apply();
	}

	/** A kind just came: what it told is no news any more. */
	static void told(Context c, String id) {
		if (id.equals(LANGUAGE)) file(c).edit().remove(READY).apply();
	}
}
