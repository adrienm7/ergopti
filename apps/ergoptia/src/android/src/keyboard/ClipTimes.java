package keyboard;

import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.Locale;

/** Days and hours as the page of copied texts writes them. */
final class ClipTimes {

	private static final String HOUR = "HH:mm";

	/** Tells the moment, in milliseconds since 1970; a test gives its own, as the limits of the copies are days. */
	interface Clock {
		long now();
	}

	static Clock clock = new Clock() {
		public long now() {
			return System.currentTimeMillis();
		}
	};

	private ClipTimes() {}

	/** The moment every copy is dated by, and leaves by. */
	static long now() {
		return clock.now();
	}

	private static String format(String how, long at) {
		return new SimpleDateFormat(how, Locale.FRANCE).format(new Date(at));
	}

	static String hour(long at) {
		return format(HOUR, at);
	}

	/** « Aujourd’hui », « Hier », then the date, with its year when it is not this one. */
	static String day(long at) {
		long now = now(),
			day = ClipFilter.midnight(at, 0);
		if (day == ClipFilter.midnight(now, 0)) return "Aujourd’hui";
		if (day == ClipFilter.midnight(now, -1)) return "Hier";
		boolean year = format("yyyy", at).equals(format("yyyy", now));
		String s = format(year ? "EEEE d MMMM" : "EEEE d MMMM yyyy", at);
		return s.substring(0, 1).toUpperCase(Locale.FRANCE) + s.substring(1);
	}

	/** The hour alone today, with the day before that. */
	static String moment(long at) {
		long now = now();
		if (at >= ClipFilter.midnight(now, 0)) return hour(at);
		if (at >= ClipFilter.midnight(now, -1)) return "Hier " + hour(at);
		return format("d MMM " + HOUR, at);
	}

	/** The day and the month in letters, for a search such as « vendredi » or « décembre ». */
	static String letters(long at) {
		return format("EEEE MMMM", at);
	}
}
