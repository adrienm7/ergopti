package keyboard;

import android.app.AppOpsManager;
import android.app.usage.UsageEvents;
import android.app.usage.UsageStatsManager;
import android.content.ContentValues;
import android.content.Context;
import android.content.Intent;
import android.content.pm.ApplicationInfo;
import android.content.pm.PackageManager;
import android.content.pm.ResolveInfo;
import android.database.Cursor;
import android.database.sqlite.SQLiteDatabase;
import android.database.sqlite.SQLiteOpenHelper;
import android.os.Process;
import ergopti.metrics.ScreenTime;
import java.io.File;
import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.StandardCopyOption;
import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneId;
import java.time.ZoneOffset;
import java.time.format.DateTimeFormatter;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.TreeSet;
import java.util.UUID;
import java.util.concurrent.TimeUnit;
import org.json.JSONException;
import org.json.JSONObject;

/**
 * The time in each application. Android writes down by itself which one is in front; this asks for it once the user has
 * given Android's own permission, and keeps the rows of the computers, in their tables, on this phone only.
 */
final class ScreenLog extends SQLiteOpenHelper {

	static final String FILE = "screen_time.db";
	private static final int VERSION = 1; // system-api: the version Android keeps in the file
	private static final String SWITCHES = "events_app_switch",
		SYSTEM = "events_system";
	/** What the table of the rest knows: this phone, the day under way, and the first row of each table that belongs to it. */
	private static final String DEVICE = "device_id",
		DAY = "open_day",
		FROM = "open_from",
		STATE = "open_state",
		READ = "last_read",
		LOST = "lost_until",
		HIDDEN = "hidden_apps",
		FIRST = "open_first_";
	/** The moments of the ledgers of the computers: in UTC, to the millisecond. */
	private static final DateTimeFormatter STAMP = DateTimeFormatter.ofPattern("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'").withZone(
		ZoneOffset.UTC
	);
	private static final long MINUTE_MS = TimeUnit.MINUTES.toMillis(1);

	/** Open as long as the application lives: a keyboard is stopped without a word. */
	private static SQLiteDatabase file;

	private ScreenLog(Context c) {
		super(c, FILE, null, VERSION);
	}

	private static SQLiteDatabase open(Context c) {
		if (file == null) file = new ScreenLog(c.getApplicationContext()).getWritableDatabase();
		return file;
	}

	/** Lets go of the file, as when the system stops the application. */
	static synchronized void restart() {
		if (file != null) file.close();
		file = null;
	}

	@Override
	public void onCreate(SQLiteDatabase db) {
		for (String statement : Shared.ScreenTime.CREATE) db.execSQL(statement);
		put(db, DEVICE, UUID.randomUUID().toString());
	}

	@Override
	public void onUpgrade(SQLiteDatabase db, int from, int to) {
		throw new IllegalStateException("screen time: version " + from + " to " + to);
	}

	// ----- What the user allows -----

	/** Whether the user gave this application the permission, in the settings of Android. */
	static boolean allowed(Context c) {
		AppOpsManager ops = c.getSystemService(AppOpsManager.class);
		int mode = ops.checkOpNoThrow(AppOpsManager.OPSTR_GET_USAGE_STATS, Process.myUid(), c.getPackageName());
		if (mode != AppOpsManager.MODE_DEFAULT) return mode == AppOpsManager.MODE_ALLOWED;
		return c.checkSelfPermission(android.Manifest.permission.PACKAGE_USAGE_STATS) == PackageManager.PERMISSION_GRANTED;
	}

	/** The applications the user hides. They stay beside the rows, so that no backup brings one without the other. */
	static synchronized Set<String> hidden(Context c) {
		Set<String> s = new TreeSet<String>();
		String kept = get(open(c), HIDDEN);
		if (kept != null) for (String app : kept.split("\n")) if (!app.isEmpty()) s.add(app);
		return s;
	}

	/** Hides an application, with all that is known of it, or counts it again from now on. */
	static synchronized void hide(Context c, String app, boolean on) {
		SQLiteDatabase db = open(c);
		Set<String> s = hidden(c);
		if (on) s.add(app);
		else s.remove(app);
		put(db, HIDDEN, android.text.TextUtils.join("\n", s));
		if (!on) return;
		String[] its = { app };
		db.delete(SWITCHES, "prev_app=?", its);
		db.execSQL(Shared.ScreenTime.SQL_UNNAME, its);
	}

	/** Erases every row; what Android itself still holds of the days before is not taken again. */
	static synchronized void forget(Context c, long now) {
		SQLiteDatabase db = open(c);
		db.beginTransaction();
		try {
			db.delete(SWITCHES, null, null);
			db.delete(SYSTEM, null, null);
			from(db, now);
			db.setTransactionSuccessful();
		} finally {
			db.endTransaction();
		}
	}

	/** Counts from this moment on, as if nothing had been read before. */
	private static void from(SQLiteDatabase db, long now) {
		db.delete("meta", "key=?", new String[] { LOST });
		LocalDate today = Instant.ofEpochMilli(now).atZone(ZoneId.systemDefault()).toLocalDate();
		keep(db, new ScreenTime.Cursor(today, now, ScreenTime.State.UNKNOWN), now);
	}

	// ----- The backups -----

	/** A copy of the whole file, between two readings; false when there is none. */
	static synchronized boolean copy(Context c, File to) throws IOException {
		File here = c.getDatabasePath(FILE);
		if (!here.isFile()) return false;
		Files.copy(here.toPath(), to.toPath(), StandardCopyOption.REPLACE_EXISTING);
		return true;
	}

	/** Takes the days of the phone before, which this one goes on with under a name of its own. */
	static synchronized void takes(Context c, File came, long now) throws IOException {
		restart();
		File here = c.getDatabasePath(FILE);
		here.getParentFile().mkdirs();
		Files.move(came.toPath(), here.toPath(), StandardCopyOption.REPLACE_EXISTING);
		SQLiteDatabase db = open(c);
		put(db, DEVICE, UUID.randomUUID().toString());
		from(db, now);
	}

	// ----- The readings -----

	/** Whether the keyboard, which shows many times a minute, should ask Android again. */
	static synchronized boolean due(Context c, long now) {
		String last = get(open(c), READ);
		return last == null || Math.abs(now - Long.parseLong(last)) >= Shared.ScreenTime.READ_MS;
	}

	/** Takes what Android wrote down since the last time; false when it does not answer. */
	static synchronized boolean read(Context c, long now) {
		if (!allowed(c)) return false;
		SQLiteDatabase db = open(c);
		ScreenTime.Rules rules = rules(c);
		ZoneId zone = ZoneId.systemDefault();
		ScreenTime.Cursor last = cursor(db),
			from = ScreenTime.start(last, now, zone, rules);
		UsageEvents events = c.getSystemService(UsageStatsManager.class).queryEvents(from.from, now);
		// Until the phone is unlocked for the first time after it started.
		if (events == null) return false;
		ScreenTime.Reading r = ScreenTime.read(last, list(events), now, zone, rules);
		db.beginTransaction();
		try {
			if (r.gap) put(db, LOST, from.day.toString());
			// Where the day goes on, its rows are written again; where another part begins, they stay.
			if (from == last) for (String table : new String[] { SWITCHES, SYSTEM })
				db.delete(table, "id>=?", new String[] { get(db, FIRST + table) });
			for (ScreenTime.Day day : r.days) {
				if (day.date.equals(r.cursor.day)) keep(db, r.cursor, now);
				write(db, day, zone);
			}
			LocalDate first = r.cursor.day.minusDays(Shared.ScreenTime.SHOWN_DAYS - 1);
			for (String table : new String[] { SWITCHES, SYSTEM })
				db.delete(table, "date<?", new String[] { first.toString() });
			db.setTransactionSuccessful();
		} finally {
			db.endTransaction();
		}
		return true;
	}

	private static List<ScreenTime.Event> list(UsageEvents events) {
		List<ScreenTime.Event> l = new ArrayList<ScreenTime.Event>();
		UsageEvents.Event e = new UsageEvents.Event();
		while (events.getNextEvent(e))
			l.add(
				new ScreenTime.Event(e.getTimeStamp(), e.getEventType(), e.getPackageName(), String.valueOf(e.getClassName()))
			);
		return l;
	}

	private static ScreenTime.Rules rules(Context c) {
		Set<String> homes = new HashSet<String>();
		Intent home = new Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME);
		for (ResolveInfo i : c.getPackageManager().queryIntentActivities(home, 0)) homes.add(i.activityInfo.packageName);
		return new ScreenTime.Rules(
			homes,
			hidden(c),
			Shared.ScreenTime.SEAM_MS,
			Shared.ScreenTime.SILENCE_MS,
			Shared.ScreenTime.KEPT_DAYS
		);
	}

	// ----- The tables -----

	private static String get(SQLiteDatabase db, String key) {
		Cursor c = db.rawQuery(Shared.ScreenTime.SQL_VALUE, new String[] { key });
		try {
			return c.moveToFirst() ? c.getString(0) : null;
		} finally {
			c.close();
		}
	}

	private static void put(SQLiteDatabase db, String key, String value) {
		ContentValues v = new ContentValues();
		v.put("key", key);
		v.put("value", value);
		db.insertWithOnConflict("meta", null, v, SQLiteDatabase.CONFLICT_REPLACE);
	}

	private static ScreenTime.Cursor cursor(SQLiteDatabase db) {
		String day = get(db, DAY);
		return day == null
			? null
			: new ScreenTime.Cursor(
					LocalDate.parse(day),
					Long.parseLong(get(db, FROM)),
					ScreenTime.State.read(get(db, STATE))
				);
	}

	/** Remembers the day under way, before its rows are written. */
	private static void keep(SQLiteDatabase db, ScreenTime.Cursor c, long now) {
		put(db, DAY, c.day.toString());
		put(db, FROM, String.valueOf(c.from));
		put(db, STATE, c.state.write());
		put(db, READ, String.valueOf(now));
		for (String table : new String[] { SWITCHES, SYSTEM }) put(db, FIRST + table, String.valueOf(next(db, table)));
	}

	private static long next(SQLiteDatabase db, String table) {
		String sql = table.equals(SWITCHES) ? Shared.ScreenTime.SQL_NEXT_SWITCH : Shared.ScreenTime.SQL_NEXT_SYSTEM;
		return android.database.DatabaseUtils.longForQuery(db, sql, null);
	}

	private static void write(SQLiteDatabase db, ScreenTime.Day day, ZoneId zone) {
		String device = get(db, DEVICE);
		long id = next(db, SWITCHES);
		for (ScreenTime.Row r : day.rows) {
			ContentValues v = row(device, id++, r.to, day.date, zone);
			v.put("prev_app", r.app);
			v.put("next_app", r.next);
			v.put("duration_ms", r.to - r.from);
			db.insertOrThrow(SWITCHES, null, v);
		}
		id = next(db, SYSTEM);
		for (ScreenTime.Mark m : day.marks) {
			ContentValues v = row(device, id++, m.at, day.date, zone);
			v.put("action", m.action);
			if (m.ms > 0) v.put("metadata_json", "{\"kind\":\"lock\",\"duration_ms\":" + m.ms + "}");
			db.insertOrThrow(SYSTEM, null, v);
		}
	}

	private static ContentValues row(String device, long id, long at, LocalDate date, ZoneId zone) {
		ContentValues v = new ContentValues();
		Instant t = Instant.ofEpochMilli(at);
		v.put("device_id", device);
		v.put("id", id);
		v.put("ts", STAMP.format(t));
		v.put("date", date.toString());
		v.put("utc_offset_min", (zone.getRules().getOffset(t).getTotalSeconds() * 1000L) / MINUTE_MS);
		return v;
	}

	// ----- What the pages show -----

	/** The milliseconds of each application over the last days, today included, the longest first. */
	static synchronized Map<String, Long> sums(Context c, int days, long now) {
		LocalDate first = Instant.ofEpochMilli(now)
			.atZone(ZoneId.systemDefault())
			.toLocalDate()
			.minusDays(days - 1);
		Map<String, Long> m = new LinkedHashMap<String, Long>();
		Cursor q = open(c).rawQuery(Shared.ScreenTime.SQL_SUMS, new String[] { first.toString() });
		try {
			while (q.moveToNext()) m.put(q.getString(0), q.getLong(1));
		} finally {
			q.close();
		}
		return m;
	}

	/** The day up to which Android had already erased what no reading took; null when nothing was lost. */
	static synchronized String lost(Context c) {
		return get(open(c), LOST);
	}

	/** When Android was last asked; 0 for never. */
	static synchronized long lastRead(Context c) {
		String s = get(open(c), READ);
		return s == null ? 0 : Long.parseLong(s);
	}

	/** The name the user knows an application by, or its identity once it is no longer installed. */
	static String name(PackageManager p, String app) {
		try {
			return String.valueOf(p.getApplicationInfo(app, 0).loadLabel(p));
		} catch (PackageManager.NameNotFoundException e) {
			return app;
		}
	}

	private static String category(PackageManager p, String app) {
		try {
			ApplicationInfo i = p.getApplicationInfo(app, 0);
			for (int n = 0; n < Shared.ScreenTime.CATEGORIES_ANDROID.length; n++) if (
				Shared.ScreenTime.CATEGORIES_ANDROID[n] == i.category
			) return Shared.ScreenTime.CATEGORIES_ID[n];
		} catch (PackageManager.NameNotFoundException e) {
			// An application no longer installed has no category.
		}
		return "general";
	}

	/** Every day as the page of the computers reads it (common/ui/metrics_apps): applications, hours, passages, screen. */
	static synchronized JSONObject manifest(Context c) throws JSONException {
		SQLiteDatabase db = open(c);
		PackageManager p = c.getPackageManager();
		JSONObject days = new JSONObject();
		Map<String, String> names = names(db, p);
		Cursor q = db.rawQuery(Shared.ScreenTime.SQL_HOURS, null);
		try {
			int date = q.getColumnIndexOrThrow("date"),
				who = q.getColumnIndexOrThrow("app"),
				hour = q.getColumnIndexOrThrow("hour"),
				time = q.getColumnIndexOrThrow("time_ms");
			while (q.moveToNext()) {
				JSONObject app = in(in(days, q.getString(date)), names.get(q.getString(who)));
				if (!app.has("category")) app.put("category", category(p, q.getString(who)));
				add(app, "app_time_ms", q.getLong(time));
				in(in(app, "hourly"), q.getString(hour)).put("time_ms", q.getLong(time));
			}
		} finally {
			q.close();
		}
		q = db.rawQuery(Shared.ScreenTime.SQL_PASSAGES, null);
		try {
			while (q.moveToNext()) {
				JSONObject app = in(in(days, q.getString(0)), names.get(q.getString(1)));
				in(app, "switches_to").put(names.get(q.getString(2)), q.getLong(3));
			}
		} finally {
			q.close();
		}
		q = db.rawQuery(Shared.ScreenTime.SQL_SYSTEM, null);
		try {
			while (q.moveToNext()) {
				JSONObject day = in(days, q.getString(0));
				if (q.getString(1).equals(ScreenTime.Mark.UNLOCK)) add(in(day, "_sys"), "unlock", 1);
				if (!q.getString(1).equals(ScreenTime.Mark.AWAY)) continue;
				add(in(day, "_system"), "locked_ms", new JSONObject(q.getString(2)).getLong("duration_ms"));
				add(in(day, "_system"), "passive_count", 1);
			}
		} finally {
			q.close();
		}
		return days;
	}

	/** One name for each application: two that share theirs are told apart by their identity. */
	private static Map<String, String> names(SQLiteDatabase db, PackageManager p) {
		Map<String, String> names = new LinkedHashMap<String, String>();
		Cursor q = db.rawQuery(Shared.ScreenTime.SQL_APPS, null);
		try {
			while (q.moveToNext()) {
				String app = q.getString(0),
					name = name(p, app);
				names.put(app, names.containsValue(name) ? name + " (" + app + ")" : name);
			}
		} finally {
			q.close();
		}
		return names;
	}

	private static JSONObject in(JSONObject o, String key) throws JSONException {
		JSONObject inner = o.optJSONObject(key);
		if (inner == null) o.put(key, (inner = new JSONObject()));
		return inner;
	}

	private static void add(JSONObject o, String key, long n) throws JSONException {
		o.put(key, o.optLong(key) + n);
	}
}
