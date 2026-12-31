package keyboard;

import android.app.Application;
import android.content.Context;
import android.content.SharedPreferences;
import android.os.Build;
import android.os.SystemClock;
import android.util.JsonWriter;
import android.util.Log;
import java.io.File;
import java.io.IOException;
import java.io.OutputStream;
import java.time.Instant;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.time.ZoneId;
import java.time.format.DateTimeFormatter;
import java.util.Locale;
import java.util.concurrent.ScheduledThreadPoolExecutor;
import java.util.concurrent.ThreadFactory;
import java.util.concurrent.ThreadPoolExecutor;
import java.util.concurrent.TimeUnit;

/**
 * The log of the keyboard, with the levels, the pairs and the line of the computers (the logger's SPEC.md). A line holds
 * no typed text, no address of a page and no name of an application: what an error of Android says stays in the log of
 * the phone, and the files keep its class and where it came from. Lines are written together, away from the keys, and
 * nothing wakes the phone while there is none.
 */
final class Logger {

	/** The eight ways to log; those of a pair are written with the level of their row. */
	enum Variant {
		DEBUG(Log.DEBUG, "DEBUG"),
		TRACE(Log.DEBUG, "TRACE"),
		DONE(Log.DEBUG, "DONE"),
		INFO(Log.INFO, "INFO"),
		START(Log.INFO, "START"),
		SUCCESS(Log.INFO, "SUCCESS"),
		WARN(Log.WARN, "WARNING"),
		ERROR(Log.ERROR, "ERROR");

		final int level;
		final String label;

		Variant(int level, String label) {
			this.level = level;
			this.label = label;
		}
	}

	/** The name of the keyboard in the log of the phone. */
	private static final String TAG = "Clavier",
		OWN = "logger";
	static final String DETAILED = "detailedLogs";
	/** The file of what the log must remember from one process to the next, in no backup. */
	private static final String FILE = "journal",
		UNTIL = "until",
		FOLDER = "logs";
	/** The end of the thread that writes, once it has nothing left to do. */
	private static final long IDLE_MS = Shared.Tuning.LOGS_IDLE_MS;
	private static final long WAIT_MS = Shared.Tuning.LOGS_WAIT_MS;
	static final DateTimeFormatter STAMP = DateTimeFormatter.ofPattern("yyyy-MM-dd HH:mm:ss:SSS", Locale.ROOT); // system-api: a pattern of java.time

	private static volatile Logger now;

	private final Application app;
	final LogFiles files;
	private final ScheduledThreadPoolExecutor hand;
	private final Repeats repeats = new Repeats();
	private StringBuilder waiting = new StringBuilder();
	private boolean asked;
	/** Android keeps a listener only as long as somebody holds it. */
	private final SharedPreferences.OnSharedPreferenceChangeListener chosen =
		new SharedPreferences.OnSharedPreferenceChangeListener() {
			public void onSharedPreferenceChanged(SharedPreferences p, String key) {
				if (key == null || key.equals(DETAILED)) follow();
			}
		};

	private Logger(Application app) {
		this.app = app;
		files = new LogFiles(new File(app.getNoBackupFilesDir(), FOLDER));
		hand = new ScheduledThreadPoolExecutor(
			1,
			new ThreadFactory() {
				public Thread newThread(Runnable r) {
					Thread t = new Thread(r, FOLDER);
					t.setDaemon(true);
					t.setPriority(Thread.MIN_PRIORITY);
					return t;
				}
			}
		);
		hand.setKeepAliveTime(IDLE_MS, TimeUnit.MILLISECONDS);
		hand.allowCoreThreadTimeOut(true);
		hand.setExecuteExistingDelayedTasksAfterShutdownPolicy(false);
		// What a thread that outlives the log still says goes to the log of the phone alone.
		hand.setRejectedExecutionHandler(new ThreadPoolExecutor.DiscardPolicy());
	}

	// ----- Its life -----

	/** Begins the log of this process: App alone calls it, before anything else runs. */
	static void starts(final Application app) {
		if (now != null && now.app == app) throw new IllegalStateException("the log has begun already");
		if (now != null) now.stops();
		final Logger j = new Logger(app);
		now = j;
		Crash.watch();
		Store.prefs(app).registerOnSharedPreferenceChangeListener(j.chosen);
		j.follow();
		j.later(
			new Runnable() {
				public void run() {
					Starts.tell(app, j.kept());
				}
			}
		);
	}

	/** Another application takes the place of this one, in the tests alone. */
	private void stops() {
		Store.prefs(app).unregisterOnSharedPreferenceChangeListener(chosen);
		hand.shutdown();
		Trace.now = null;
	}

	/** The log of this process; null in one that Android opened for a backup. */
	static Logger now() {
		return now;
	}

	private SharedPreferences kept() {
		return app.getSharedPreferences(FILE, Context.MODE_PRIVATE);
	}

	// ----- The detailed logs -----

	/** The end of the detailed logs, or 0 while they are off. */
	long until() {
		return kept().getLong(UNTIL, 0); // local-state: when the detailed logs switch themselves off
	}

	/** Begins or ends the detailed logs, as the setting says. */
	private void follow() {
		boolean on = Store.prefs(app).getBoolean(DETAILED, Shared.Defaults.DETAILED_LOGS);
		if (on == (Trace.now != null)) return;
		if (!on) {
			Trace.now.ends();
			Trace.now = null;
			kept().edit().remove(UNTIL).apply();
			Logger.info(OWN, "Detailed logs off.");
			return;
		}
		long today = System.currentTimeMillis(),
			most = today + TimeUnit.DAYS.toMillis(Shared.Tuning.LOGS_DETAILED_DAYS),
			until = until();
		// A clock put back must not make them last for months.
		if (until == 0 || until > most) {
			until = most;
			kept().edit().putLong(UNTIL, until).apply(); // local-state: when the detailed logs switch themselves off
		}
		Trace.now = new Trace(this, until);
		Logger.info(OWN, "Detailed logs on.");
		if (Trace.now.over(today)) expires();
	}

	/** Their days are over: the setting goes back to off by itself. */
	void expires() {
		Logger.info(OWN, "Detailed logs reached their last day.");
		Store.prefs(app).edit().putBoolean(DETAILED, false).apply();
	}

	// ----- The lines -----

	static void debug(String module, String text) {
		log(Variant.DEBUG, module, text, "", null);
	}

	static void info(String module, String text) {
		log(Variant.INFO, module, text, "", null);
	}

	/** The first half of a pair: `success` or `error` ends it. */
	static void start(String module, String text) {
		log(Variant.START, module, text, "", null);
	}

	static void success(String module, String text) {
		log(Variant.SUCCESS, module, text, "", null);
	}

	static void warn(String module, String text) {
		log(Variant.WARN, module, text, "", null);
	}

	/** An error the keyboard goes on after. */
	static void warn(String module, String text, Throwable why) {
		log(Variant.WARN, module, text, "", why);
	}

	/** The same, with what only the log of the phone may say: a name, a path, the text of another error. */
	static void warn(String module, String text, String aside) {
		log(Variant.WARN, module, text, aside, null);
	}

	static void error(String module, String text) {
		log(Variant.ERROR, module, text, "", null);
	}

	static void error(String module, String text, Throwable why) {
		log(Variant.ERROR, module, text, "", why);
	}

	private static void log(Variant v, String module, String text, String aside, Throwable why) {
		Log.println(v.level, TAG, text + aside + (why == null ? "" : '\n' + Log.getStackTraceString(why)));
		Logger j = now;
		if (j == null || (v.level < Log.INFO && Trace.now == null)) return;
		j.take(v, module, why == null ? text : text + ": " + Crash.told(why, Crash.BRIEF));
	}

	private synchronized void take(Variant v, String module, String text) {
		for (String line : repeats.lines(v, module, text, SystemClock.elapsedRealtime())) line(line);
		// An error may be the last thing this process says.
		if (v == Variant.ERROR) flush();
	}

	private void line(String text) {
		final String line = LocalDateTime.now().format(STAMP) + ' ' + text;
		add(
			new LogLine("log") {
				void fields(JsonWriter j) throws IOException {
					j.name("line").value(line);
				}
			}
		);
	}

	/** Keeps a line of the plain log, which holds nothing of the user. */
	synchronized void add(LogLine line) {
		waiting.append(line);
		if (asked) return;
		asked = true;
		soon(
			new Runnable() {
				public void run() {
					save();
				}
			}
		);
	}

	/** Lines kept back because they say the same as the one before; the rule and its cases are those of the computers. */
	static final class Repeats {

		private static final long SAME_MS = Shared.Tuning.LOGS_SAME_MS;
		private String last = "";
		private Variant of;
		private long at;
		private int held;

		/** What to write for this line: itself, after what tells of those held back; or nothing. */
		String[] lines(Variant v, String module, String text, long ms) {
			String line = '[' + v.label + "] [" + module + "] " + text;
			if (line.equals(last) && ms - at < SAME_MS) {
				held++;
				return new String[0];
			}
			String told = ends();
			last = line;
			of = v;
			at = ms;
			return told == null ? new String[] { line } : new String[] { told, line };
		}

		/** What tells of the lines held back, or null. */
		String ends() {
			if (held == 0) return null;
			String told = '[' + of.label + "] [" + OWN + "] ↑ " + held + " identical " + (held > 1 ? "lines" : "line");
			held = 0;
			return told + " suppressed";
		}
	}

	// ----- The writing -----

	/** Does this away from the keys, as soon as the ones before are done. */
	void later(Runnable what) {
		hand.execute(what);
	}

	/** The same after a while, so that what comes meanwhile is written with it. */
	void soon(Runnable what) {
		hand.schedule(what, WAIT_MS, TimeUnit.MILLISECONDS);
	}

	/** Writes what waits as soon as possible, away from the keys. */
	void flush() {
		later(
			new Runnable() {
				public void run() {
					save();
				}
			}
		);
	}

	/** Writes what waits, now. */
	void save() {
		String lines;
		synchronized (this) {
			asked = false;
			lines = waiting.toString();
			waiting = new StringBuilder();
		}
		write(LogFiles.Kind.PLAIN, lines);
	}

	/** Adds lines to their file. A full disk loses them, and only the log of the phone can say so. */
	void write(LogFiles.Kind kind, String lines) {
		if (lines.isEmpty()) return;
		try {
			files.add(kind, LocalDate.now(), lines);
		} catch (IOException e) {
			Log.w(TAG, "logs not written", e);
		}
	}

	/** Writes everything that waits, on this thread: the process is about to end, or the files to leave. */
	void saveAll() {
		synchronized (this) {
			String told = repeats.ends();
			if (told != null) line(told);
		}
		Trace t = Trace.now;
		if (t != null) t.save();
		save();
	}

	/** All the logs in one file, what they come from first. */
	void export(OutputStream out) throws IOException {
		saveAll();
		files.copy(LogHeader.of(app).toString(), out);
	}

	/** Erases the logs; what waited to be written goes with them. */
	void forget() throws IOException {
		saveAll();
		files.forget();
	}

	/** The day on which something happened, as the lines of the log say it. */
	static String stamp(long ms) {
		return LocalDateTime.ofInstant(Instant.ofEpochMilli(ms), ZoneId.systemDefault()).format(STAMP);
	}

	static boolean knowsExits() {
		return Build.VERSION.SDK_INT >= Build.VERSION_CODES.R;
	}
}
