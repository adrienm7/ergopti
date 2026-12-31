// packages/services/metrics/src/android/engine/ScreenTime.java
package ergopti.metrics;

import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneId;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.Set;

/**
 * Which application was in front, and for how long, from what Android wrote down by itself. Its rows are those of the
 * computers (events_app_switch: the application left, the one entered, the time spent).
 *
 * The day under way is built again whole at each reading, from its beginning and from what was in front then: a reading
 * twice counts nothing twice, and a keyboard the system killed misses nothing, as long as Android still has the events.
 */
public final class ScreenTime {

	/** The kinds of event read here, by the numbers of android.app.usage.UsageEvents.Event. */
	public static final int SHOWN = 1, // system-api: UsageEvents.Event
		LEFT = 2,
		SCREEN_ON = 15,
		SCREEN_OFF = 16,
		UNLOCKED = 18,
		HIDDEN = 23,
		SHUTDOWN = 26,
		STARTUP = 27;

	/** One line of what Android wrote down. */
	public static final class Event {

		public final long at;
		public final int kind;
		/** The application, and the screen of it; null for an event of the whole phone. */
		public final String app, screen;

		public Event(long at, int kind, String app, String screen) {
			this.at = at;
			this.kind = kind;
			this.app = app;
			this.screen = screen;
		}
	}

	/** The time spent in one application, and the one that followed it; null when the screen went off or it is not known. */
	public static final class Row {

		public final String app;
		public String next;
		public final long from, to;

		Row(String app, long from, long to) {
			this.app = app;
			this.from = from;
			this.to = to;
		}
	}

	/** What the phone did, in the words of the computers (events_system). */
	public static final class Mark {

		/** The user opened the lock, the screen came on, and how long it had been off. */
		public static final String UNLOCK = "unlock",
			WAKE = "wake",
			AWAY = "passive_period";

		public final String action;
		public final long at;
		/** How long, for a period; 0 for a moment. */
		public final long ms;

		Mark(String action, long at, long ms) {
			this.action = action;
			this.at = at;
			this.ms = ms;
		}
	}

	/** What is not counted, and what is not believed. */
	public static final class Rules {

		/** Passed through on the way from one application to another: the home screens. */
		public final Set<String> passages;
		/** Those the user hides: neither their time nor their name is kept. */
		public final Set<String> hidden;
		/** An application that shows another of its screens leaves the front for less than this. */
		public final long seamMs;
		/** No application stays in front so long without any event: its end was lost. */
		public final long silenceMs;
		/** How far back Android surely still has the events. */
		public final int keptDays;

		public Rules(Set<String> passages, Set<String> hidden, long seamMs, long silenceMs, int keptDays) {
			this.passages = passages;
			this.hidden = hidden;
			this.seamMs = seamMs;
			this.silenceMs = silenceMs;
			this.keptDays = keptDays;
		}
	}

	/** What was in front at one moment. */
	public static final class State {

		final boolean on;
		/** The screens of the applications that are shown, the one in front last. */
		final List<String[]> shown;

		State(boolean on, List<String[]> shown) {
			this.on = on;
			this.shown = shown;
		}

		/** Nothing is known: the next event says it. */
		public static final State UNKNOWN = new State(true, Collections.<String[]>emptyList());

		/** One line for the store: neither a name of application nor one of screen holds a space. */
		public String write() {
			StringBuilder s = new StringBuilder(on ? "on" : "off");
			for (String[] one : shown) s.append(' ').append(one[0]).append(' ').append(one[1]);
			return s.toString();
		}

		public static State read(String line) {
			String[] f = line.split(" ");
			List<String[]> shown = new ArrayList<>();
			for (int i = 1; i < f.length; i += 2) shown.add(new String[] { f[i], f[i + 1] });
			return new State(f[0].equals("on"), shown);
		}
	}

	/** Where the readings are: the day under way, when it began and what was in front then. */
	public static final class Cursor {

		public final LocalDate day;
		public final long from;
		public final State state;

		public Cursor(LocalDate day, long from, State state) {
			this.day = day;
			this.from = from;
			this.state = state;
		}
	}

	/** One day, or the part of it since the cursor. */
	public static final class Day {

		public final LocalDate date;
		public final List<Row> rows = new ArrayList<>();
		public final List<Mark> marks = new ArrayList<>();
		State after;

		Day(LocalDate date) {
			this.date = date;
		}
	}

	/** What a reading found: the days it finished, then the one under way, and where the next reading starts. */
	public static final class Reading {

		public final List<Day> days = new ArrayList<>();
		/** The last day of the list, as it was when it began. */
		public Cursor cursor;
		/** Whether days were lost since the reading before: Android no longer has their events. */
		public boolean gap;
	}

	private ScreenTime() {}

	/** From when the events are asked for, given where the last reading was; null for a first one. */
	public static Cursor start(Cursor last, long now, ZoneId zone, Rules rules) {
		LocalDate today = Instant.ofEpochMilli(now).atZone(zone).toLocalDate();
		LocalDate first = today.minusDays(rules.keptDays);
		long kept = midnight(first, zone);
		if (last == null || last.from < kept) return new Cursor(first, kept, State.UNKNOWN);
		// The clock was put back before the day under way began: another part of this day starts now.
		return last.from > now ? new Cursor(today, now, State.UNKNOWN) : last;
	}

	/** Reads the events of [cursor.from, now], in their order. */
	public static Reading read(Cursor last, List<Event> events, long now, ZoneId zone, Rules rules) {
		Cursor c = start(last, now, zone, rules);
		Reading r = new Reading();
		r.gap = last != null && last.from < c.from;
		int next = 0;
		for (;;) {
			long end = Math.min(now, Math.max(c.from, midnight(c.day.plusDays(1), zone)));
			boolean over = midnight(c.day.plusDays(1), zone) <= now;
			int first = next;
			while (next < events.size() && (!over || events.get(next).at < end)) next++;
			Day day = new Walk(c, rules).to(events.subList(first, next), end);
			r.days.add(day);
			r.cursor = c;
			if (!over) return r;
			c = new Cursor(c.day.plusDays(1), end, day.after);
		}
	}

	private static long midnight(LocalDate day, ZoneId zone) {
		return day.atStartOfDay(zone).toInstant().toEpochMilli();
	}

	/** Follows the events of one day. */
	private static final class Walk {

		private final Rules rules;
		private final Day day;
		private final List<String[]> shown;
		private boolean on;
		/** The application counted, since when; null when none is. */
		private String front;
		private long since;
		/** When the screen went off. */
		private long off;
		/** The last event, or the beginning. */
		private long seen;
		/** The row whose follower is not known yet; null once the screen went off. */
		private Row left;

		Walk(Cursor c, Rules rules) {
			this.rules = rules;
			day = new Day(c.day);
			shown = new ArrayList<>(c.state.shown);
			on = c.state.on;
			seen = since = off = c.from;
			front = counted();
		}

		Day to(List<Event> events, long end) {
			for (Event e : events) step(e);
			boolean known = end - seen <= rules.silenceMs;
			close(known ? end : seen);
			if (!on) away(end);
			if (!known && on) shown.clear();
			day.after = new State(on, shown);
			return day;
		}

		private void step(Event e) {
			// A clock put back while an application is in front: what it had is kept, and it goes on from here.
			long at = Math.max(e.at, seen);
			if (at - seen > rules.silenceMs || e.kind == STARTUP) {
				// The end was lost: with it, the time since the last event that is known.
				close(seen);
				if (on) shown.clear();
				left = null;
			}
			change(e, at);
			seen = at;
			String now = counted();
			boolean same = now == null ? front == null : now.equals(front);
			if (!same) close(at);
			// What follows a screen turned off, or a hidden application, is not a passage from the one before.
			if (!on || hides()) left = null;
			if (!same && now != null) open(now, at);
		}

		private void change(Event e, long at) {
			switch (e.kind) {
				case SHOWN:
					remove(e);
					shown.add(new String[] { e.app, e.screen });
					break;
				case LEFT:
				case HIDDEN:
					remove(e);
					break;
				case SCREEN_ON:
					day.marks.add(new Mark(Mark.WAKE, at, 0));
					turn(true, at);
					break;
				case STARTUP:
					shown.clear();
					turn(true, at);
					break;
				case SCREEN_OFF:
				case SHUTDOWN:
					// A screen that is still said to be shown is one whose end was not written down.
					shown.clear();
					turn(false, at);
					break;
				case UNLOCKED:
					day.marks.add(new Mark(Mark.UNLOCK, at, 0));
					break;
				default:
			}
		}

		private void remove(Event e) {
			for (int i = shown.size() - 1; i >= 0; i--)
				if (shown.get(i)[0].equals(e.app) && shown.get(i)[1].equals(e.screen)) shown.remove(i);
		}

		private void turn(boolean to, long at) {
			if (on && !to) off = at;
			else if (!on && to) away(at);
			on = to;
		}

		private void away(long to) {
			if (to > off) day.marks.add(new Mark(Mark.AWAY, to, to - off));
		}

		private String top() {
			return shown.isEmpty() ? null : shown.get(shown.size() - 1)[0];
		}

		private boolean hides() {
			// A sorted set refuses to be asked about nothing.
			return top() != null && rules.hidden.contains(top());
		}

		/** The application whose time counts now. */
		private String counted() {
			return !on || top() == null || hides() || rules.passages.contains(top()) ? null : top();
		}

		private void close(long at) {
			if (front != null && at > since) {
				left = new Row(front, since, at);
				day.rows.add(left);
			}
			front = null;
			since = at;
		}

		private void open(String app, long at) {
			front = app;
			since = at;
			if (left == null) return;
			if (!left.app.equals(app)) left.next = app;
			else if (at - left.to < rules.seamMs) {
				// Another screen of the same application: one stay.
				since = left.from;
				day.rows.remove(day.rows.size() - 1);
			}
			left = null;
		}
	}
}
