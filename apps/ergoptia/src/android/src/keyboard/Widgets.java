package keyboard;

import android.app.AlarmManager;
import android.app.PendingIntent;
import android.appwidget.AppWidgetManager;
import android.appwidget.AppWidgetProviderInfo;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.res.Configuration;
import android.os.Build;
import android.os.Bundle;
import android.util.SizeF;
import android.view.View;
import android.widget.RemoteViews;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.GregorianCalendar;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/**
 * The widgets on the home screen: which there are, what each was asked to show, and when they are drawn again. Nothing
 * wakes the phone for them: the keyboard draws them as it closes, a setting as it changes, and the day once it began.
 */
final class Widgets {

	/** The file of the widgets, by the number Android gave each, and of the note. */
	static final String FILE = "widgets";
	private static final String NOTE = "note";
	/** What a touch asks the receiver, and with what. */
	static final String COPY = "keyboard.widget.COPY",
		THEME = "keyboard.widget.THEME",
		LAYOUT = "keyboard.widget.LAYOUT",
		DAY = "keyboard.widget.DAY",
		WITH = "with";
	private static final int NONE = PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT;
	/** The bitmaps of a widget may fill the screen one time and a half; a little less leaves room for the rest. */
	private static final float SCREENS = 1.4f; // system-api: Android refuses the pictures of a widget above 1.5 screens

	/** How often a widget came or went: the open keyboard then reads again what it counts. */
	static int changes;
	/** Whether there is any, and after how many changes that was read: each closing of the keyboard asks. */
	private static boolean some;
	private static int read = -1;

	private Widgets() {}

	/** Whether the home screen has a widget. */
	static boolean any(Context c) {
		if (read != changes) {
			some = !live(c).isEmpty();
			read = changes;
		}
		return some;
	}

	static int index(String widget) {
		int i = Arrays.asList(Shared.Widgets.WIDGETS_ID).indexOf(widget);
		if (i < 0) throw new IllegalArgumentException("widget " + widget);
		return i;
	}

	static SharedPreferences file(Context c) {
		return c.getSharedPreferences(FILE, Context.MODE_PRIVATE);
	}

	// ----- Which there are -----

	/** The widgets on the home screen, by the number of each. */
	static Map<Integer, Choice> live(Context c) {
		Map<Integer, Choice> all = new HashMap<Integer, Choice>();
		for (Map.Entry<String, ?> e : file(c).getAll().entrySet())
			if (Character.isDigit(e.getKey().charAt(0))) all.put(
				Integer.parseInt(e.getKey()),
				Choice.read((String) e.getValue())
			);
		return all;
	}

	/** Whether a widget shows this total, which is only counted then. */
	static boolean counts(Context c, String kind) {
		for (Choice o : live(c).values()) if (Shared.Widgets.WIDGETS_COUNTS[index(o.widget)].equals(kind)) return true;
		return false;
	}

	/** What the user chose for a widget; one just added takes what the page of the app was showing. */
	static Choice choice(Context c, int id, String widget) {
		String s = file(c).getString(String.valueOf(id), null);
		return s == null ? model(c, widget) : Choice.read(s);
	}

	/** What the page of the app shows, and what the next widget of this kind begins with. */
	static Choice model(Context c, String widget) {
		String s = file(c).getString(widget, null);
		return s == null ? new Choice(widget) : Choice.read(s);
	}

	/** Keeps the choices of the page, for the widgets of this kind already there too. */
	static void model(Context c, Choice o) {
		SharedPreferences.Editor e = file(c).edit().putString(o.widget, o.write());
		for (Map.Entry<Integer, Choice> it : live(c).entrySet())
			if (it.getValue().widget.equals(o.widget)) e.putString(String.valueOf(it.getKey()), o.write());
		e.apply();
		draw(c, o.widget);
	}

	/** What the next widget of this kind begins with; those already there stay as they are. */
	static void next(Context c, Choice o) {
		file(c).edit().putString(o.widget, o.write()).apply();
	}

	static void added(Context c, String widget, int[] ids) {
		SharedPreferences.Editor e = file(c).edit();
		for (int id : ids)
			if (!file(c).contains(String.valueOf(id))) e.putString(String.valueOf(id), model(c, widget).write());
		e.apply();
		changes++;
		tomorrow(c);
	}

	/** The totals nobody shows any more are erased with the last widget that did. */
	static void gone(Context c, int[] ids) {
		SharedPreferences.Editor e = file(c).edit();
		for (int id : ids) e.remove(String.valueOf(id));
		e.apply();
		for (String kind : new String[] { Tally.KEYS, Tally.LANGUAGES, Tally.APPS })
			if (!counts(c, kind)) Tally.forget(c, kind);
		changes++;
		tomorrow(c);
	}

	static String note(Context c) {
		return file(c).getString(NOTE, "");
	}

	static void note(Context c, String s) {
		file(c).edit().putString(NOTE, s).apply();
		draw(c, "note");
	}

	// ----- When they are drawn -----

	/** Draws again the widgets that read one of these; without a widget, Android is asked nothing. */
	static void draw(Context c, String... what) {
		if (!any(c)) return;
		Map<Integer, Choice> all = live(c);
		Figures f = null;
		List<String> wanted = Arrays.asList(what);
		for (Map.Entry<Integer, Choice> e : all.entrySet()) {
			Choice o = e.getValue();
			boolean asked = what.length == 0 || wanted.contains(o.widget);
			for (String read : Shared.Widgets.WIDGETS_READS[index(o.widget)]) asked |= wanted.contains(read);
			// Locked, one would hide what it shows and stay so once unlocked: the home screen is not seen meanwhile.
			if (!asked || (Shared.Widgets.WIDGETS_PRIVATE[index(o.widget)] && locked(c))) continue;
			if (f == null) f = Figures.of(c, System.currentTimeMillis());
			draw(c, e.getKey(), o, f);
		}
	}

	/** The next midnight, if a widget is there: the phone is not woken, they are drawn when it wakes by itself. */
	static void tomorrow(Context c) {
		PendingIntent it = PendingIntent.getBroadcast(c, 0, new Intent(c, Widget.class).setAction(DAY), NONE);
		AlarmManager m = (AlarmManager) c.getSystemService(Context.ALARM_SERVICE);
		if (live(c).isEmpty()) {
			m.cancel(it);
			return;
		}
		GregorianCalendar d = Stats.midnight(System.currentTimeMillis());
		d.add(GregorianCalendar.DAY_OF_MONTH, 1);
		m.set(AlarmManager.RTC, d.getTimeInMillis(), it);
	}

	/** What a widget shows now, the state of the phone included. */
	static JSONObject shows(Context c, Choice o, Say say, Figures f) {
		try {
			JSONObject d;
			int i = index(o.widget);
			// It hides its private parts alone.
			if (o.widget.equals(Composed.WIDGET)) d = Composed.shows(c, o.made, f, locked(c));
			else if (Shared.Widgets.WIDGETS_PRIVATE[i] && locked(c)) d = new JSONObject().put(Figures.STATE, Figures.LOCKED);
			else if (Example.has(o.widget)) {
				d = f.of(o.widget, o);
				// The largest dashboard has the hours too.
				if (o.widget.equals("dashboard") && d.getString(Figures.STATE).equals(Figures.READY)) {
					JSONObject hours = f.of("speed_day", o);
					if (hours.has("series")) d.put("series", hours.getJSONArray("series"));
				}
			} else d = Items.of(c, o, say, f);
			return d.put(Faces.WEEK_START, f.weekStart).put("day", f.today);
		} catch (JSONException e) {
			throw new IllegalStateException(o.widget, e);
		}
	}

	private static boolean locked(Context c) {
		return ((android.app.KeyguardManager) c.getSystemService(Context.KEYGUARD_SERVICE)).isDeviceLocked();
	}

	/** The theme a widget wears, by day or by night. */
	static Tones tones(Context c, Choice o) {
		if (o.widget.equals(Composed.WIDGET)) {
			JSONObject d = Composed.of(c, o.made);
			Palette p = Palette.of(c, Palette.theme(c));
			int accent = d == null ? 0 : Composed.accent(d);
			return Tones.of(
				p.back,
				p.top,
				p.key,
				p.ink,
				accent == 0 ? p.accent : accent,
				d == null ? o.transparency : d.optInt(Composed.TRANSPARENCY)
			);
		}
		boolean night = Palette.night(c);
		String theme = o.color.equals("theme")
			? Palette.theme(c)
			: o.color.equals("system")
				? night
					? "dark"
					: "light"
				: o.color;
		return Tones.of(Palette.of(c, theme), o.transparency);
	}

	// ----- What Android shows -----

	static void draw(Context c, int id, Choice o, Figures f) {
		AppWidgetManager m = AppWidgetManager.getInstance(c);
		Bundle b = m.getAppWidgetOptions(id);
		List<SizeF> sizes = Build.VERSION.SDK_INT >= 31 ? Sizes.of(b) : null;
		RemoteViews v;
		if (sizes != null && !sizes.isEmpty()) {
			Map<SizeF, RemoteViews> each = new HashMap<SizeF, RemoteViews>();
			for (SizeF s : sizes) each.put(s, views(c, o, f, s.getWidth(), s.getHeight(), sizes.size()));
			v = Sizes.views(each);
		} else {
			// Upright the widget is as narrow and as tall as it gets, and the other way round on its side.
			int[] cells = first(o.widget);
			float w = b.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH),
				tall = b.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT),
				wide = b.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH),
				h = b.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT);
			if (w <= 0 || tall <= 0 || wide <= 0 || h <= 0) v = views(c, o, f, cells[0], cells[1], 1);
			else v = new RemoteViews(views(c, o, f, wide, h, 2), views(c, o, f, w, tall, 2));
		}
		m.updateAppWidget(id, v);
	}

	/** Those of Android 12, apart so that an older one does not look for them. */
	private static final class Sizes {

		static List<SizeF> of(Bundle b) {
			return b.getParcelableArrayList(AppWidgetManager.OPTION_APPWIDGET_SIZES);
		}

		static RemoteViews views(Map<SizeF, RemoteViews> each) {
			return new RemoteViews(each);
		}
	}

	/** The place of a widget when it is added, in dp. */
	static int[] first(String widget) {
		String[] sizes = Shared.Widgets.WIDGETS_SIZES[index(widget)];
		String s = sizes[0];
		// The first that says something: a square of two cells where there is one.
		for (String size : sizes) if (size.equals("2x2")) s = size;
		return place(s);
	}

	/** The place of a design, in dp. */
	static int[] place(String size) {
		return new int[] { Faces.CELLS[size.charAt(0) - '0'], Faces.CELLS[size.charAt(2) - '0'] };
	}

	/** One picture that fills the widget, with what a screen reader says, and the places that are touched above it. */
	static RemoteViews views(Context c, Choice o, Figures f, float w, float h, int among) {
		Say say = Say.of(c);
		JSONObject d = shows(c, o, say, f);
		android.util.DisplayMetrics screen = c.getResources().getDisplayMetrics();
		boolean both = turns(c, o);
		float dp = screen.density,
			text = Math.max(1, c.getResources().getConfiguration().fontScale),
			most = (SCREENS * screen.widthPixels * screen.heightPixels) / (among * (both ? 2 : 1));
		if (w * h * dp * dp > most) dp = (float) Math.sqrt(most / (w * h));
		RemoteViews v = new RemoteViews(c.getPackageName(), both ? R.layout.widget_both : R.layout.widget);
		Faces.Shown s = Faces.draw(c, say, o, d, tones(lit(c, both, false), o), w, h, dp, text);
		v.setImageViewBitmap(R.id.widget_picture, s.picture);
		v.setContentDescription(R.id.widget_root, s.spoken);
		if (both) v.setImageViewBitmap(
			R.id.widget_night,
			Faces.draw(c, say, o, d, tones(lit(c, true, true), o), w, h, dp, text).picture
		);
		if (s.touched != null) buttons(c, v, s, (screen.density * w) / s.w);
		else touch(c, v, o, d, s.size, (Shared.Widgets.LOOK_HEADER * screen.density * w) / s.w);
		return v;
	}

	/** Whether the colors follow the night of the phone: Android then shows the other picture by itself. */
	private static boolean turns(Context c, Choice o) {
		if (o.color.equals("system")) return true;
		if (!o.color.equals("theme")) return false;
		String day = Palette.theme(Store.prefs(c)),
			night = Store.prefs(c).getString(Palette.NIGHT, Shared.Defaults.THEME_NIGHT);
		return !night.isEmpty() || day.equals("auto") || day.equals("dynamic");
	}

	/** The application by day or by night, whatever the phone is now. */
	static Context lit(Context c, boolean both, boolean night) {
		if (!both) return c;
		Configuration as = new Configuration(c.getResources().getConfiguration());
		as.uiMode =
			(as.uiMode & ~Configuration.UI_MODE_NIGHT_MASK) |
			(night ? Configuration.UI_MODE_NIGHT_YES : Configuration.UI_MODE_NIGHT_NO);
		return c.createConfigurationContext(as);
	}

	// ----- What a touch does -----

	private static void touch(Context c, RemoteViews v, Choice o, JSONObject d, String size, float header) {
		String state = d.optString(Figures.STATE);
		JSONArray acts = d.optJSONArray(Items.ACTS);
		// A launcher keeps the views of before.
		v.removeAllViews(R.id.widget_rows);
		if (state.equals(Figures.OFF)) {
			v.setOnClickPendingIntent(R.id.widget_root, page(c, Reglages.STATS));
			return;
		}
		if (state.equals(Figures.LOCKED)) {
			v.setOnClickPendingIntent(R.id.widget_root, asks(c, DAY, ""));
			return;
		}
		if (acts == null) {
			v.setOnClickPendingIntent(R.id.widget_root, opens(c, o, d));
			return;
		}
		v.setOnClickPendingIntent(R.id.widget_root, page(c, Reglages.WIDGETS));
		int n = Math.min(acts.length(), Faces.room(o.widget, size)),
			columns = o.widget.equals("clips") ? (size.equals("4x2") && n > 2 ? 2 : 1) : Faces.columns(size, n);
		if (o.widget.equals("clips")) v.setViewPadding(R.id.widget_rows, 0, Math.round(header), 0, 0);
		JSONArray labels = d.optJSONArray(Items.LABELS);
		String does = Shared.Widgets.WIDGETS_OPENS[index(o.widget)];
		for (int i = 0; i < n; i += columns) {
			RemoteViews row = new RemoteViews(c.getPackageName(), R.layout.widget_row);
			for (int k = i; k < i + columns; k++) {
				RemoteViews cell = new RemoteViews(c.getPackageName(), R.layout.widget_cell);
				if (k < n) {
					String act = acts.optString(k);
					cell.setContentDescription(
						R.id.widget_cell,
						labels == null ? Faces.theme(Say.of(c), act) : labels.optString(k)
					);
					cell.setOnClickPendingIntent(
						R.id.widget_cell,
						does.equals("copy")
							? asks(c, COPY, act)
							: does.equals("each")
								? shortcut(c, act)
								: asks(c, o.widget.equals("themes") ? THEME : LAYOUT, act)
					);
				}
				row.addView(R.id.widget_row, cell);
			}
			v.addView(R.id.widget_rows, row);
		}
	}

	/** The buttons of a composed widget, each above its drawing; elsewhere a touch opens the page where it is changed. */
	private static void buttons(Context c, RemoteViews v, Faces.Shown s, float dp) {
		v.setOnClickPendingIntent(R.id.widget_root, page(c, Reglages.WIDGETS));
		v.removeAllViews(R.id.widget_rows);
		v.setViewPadding(
			R.id.widget_rows,
			Math.round(s.touched[0] * dp),
			Math.round(s.touched[1] * dp),
			Math.round(s.touched[2] * dp),
			Math.round(s.touched[3] * dp)
		);
		List<JSONObject> all = s.buttons;
		for (int i = 0; i < all.size(); i += s.columns) {
			RemoteViews row = new RemoteViews(c.getPackageName(), R.layout.widget_row);
			for (int k = i; k < i + s.columns; k++) {
				RemoteViews cell = new RemoteViews(c.getPackageName(), R.layout.widget_cell);
				String act = all.get(k).optString(Composed.ACTION);
				cell.setContentDescription(R.id.widget_cell, all.get(k).optString(Composed.LABEL));
				cell.setOnClickPendingIntent(
					R.id.widget_cell,
					act.equals("copy") ? asks(c, COPY, all.get(k).optString(Composed.VALUE)) : shortcut(c, act)
				);
				row.addView(R.id.widget_row, cell);
			}
			v.addView(R.id.widget_rows, row);
		}
	}

	/** What each touch asks has a number of its own, or Android would take it for another one. */
	private static PendingIntent asks(Context c, String action, String with) {
		return PendingIntent.getBroadcast(
			c,
			with.hashCode(),
			new Intent(c, Widget.class).setAction(action).putExtra(WITH, with),
			NONE
		);
	}

	private static PendingIntent page(Context c, int page) {
		return PendingIntent.getActivity(
			c,
			page,
			new Intent(c, Reglages.class).setAction(Intent.ACTION_VIEW).putExtra(Reglages.PAGE, page),
			NONE
		);
	}

	private static PendingIntent pad(Context c, String what) {
		return PendingIntent.getActivity(
			c,
			what.hashCode(),
			new Intent(c, Notepad.class).setAction(what).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
			NONE
		);
	}

	private static PendingIntent practice(Context c) {
		return PendingIntent.getActivity(c, 0, new Intent(c, Practice.class).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK), NONE);
	}

	static PendingIntent shortcut(Context c, String id) {
		if (id.equals("dictation")) return pad(c, Notepad.DICTATE);
		if (id.equals("stats")) return page(c, Reglages.STATS);
		if (id.equals("clips")) return page(c, Reglages.CLIPS);
		if (id.equals("exercise")) return practice(c);
		if (id.equals("settings")) return page(c, Reglages.MENU);
		throw new IllegalArgumentException("shortcut " + id);
	}

	/** The page of the settings where a tip is tried. */
	static int tried(String page) {
		if (page.equals("typing")) return Reglages.TYPING;
		if (page.equals("suggestions")) return Reglages.SUGGESTIONS;
		if (page.equals("clipboard")) return Reglages.CLIPS;
		if (page.equals("theme")) return Reglages.THEME;
		if (page.equals("size")) return Reglages.SIZE;
		throw new IllegalArgumentException("page " + page);
	}

	static PendingIntent opens(Context c, Choice o, JSONObject d) {
		String to = Shared.Widgets.WIDGETS_OPENS[index(o.widget)];
		if (to.equals("stats")) return page(c, Reglages.STATS);
		if (to.equals("layouts")) return page(c, Reglages.LAYOUTS);
		if (to.equals("hotstrings")) return page(c, Reglages.HOTSTRINGS);
		if (to.equals("words")) return page(c, Reglages.WORDS);
		if (to.equals("copy")) return page(c, Reglages.CLIPS);
		if (to.equals("exercise")) return practice(c);
		if (to.equals("note")) return pad(c, Notepad.WRITE);
		if (to.equals("dictation")) return pad(c, Notepad.DICTATE);
		if (to.equals("composed")) return page(c, Reglages.WIDGETS);
		if (to.equals("keyboards")) return pad(c, Notepad.CHOOSE);
		if (to.equals("wear")) return asks(c, THEME, "");
		if (to.equals("tip")) {
			int tip = Arrays.asList(Shared.Widgets.TIPS_ID).indexOf(d.optString("id"));
			return page(c, tried(Shared.Widgets.TIPS_PAGE[tip]));
		}
		throw new IllegalArgumentException("opens " + to);
	}

	// ----- The picker of the launcher -----

	/** The receiver of a widget: build-apk.cjs makes one for each, so that each has its place in the picker. */
	static ComponentName receiver(Context c, String widget) {
		return new ComponentName(c, "keyboard.widgets." + widget);
	}

	/** What the previews show: the colors and the language they were drawn with, and the version that drew them. */
	private static final String SHOWN = "shown";

	/**
	 * Gives Android 15 and later a drawing of each widget for the picker of the launcher, with made-up numbers and never a
	 * private text. Android takes a few of them an hour: each of those it refused is given the next time.
	 */
	static void previews(Context c, Figures f) {
		if (Build.VERSION.SDK_INT < 35) return;
		AppWidgetManager m = AppWidgetManager.getInstance(c);
		String now = look(c);
		SharedPreferences p = c.getSharedPreferences(SHOWN, Context.MODE_PRIVATE);
		for (String widget : Shared.Widgets.WIDGETS_ID) {
			if (now.equals(p.getString(widget, null)) || Shared.Widgets.WIDGETS_PRIVATE[index(widget)]) continue;
			int[] place = first(widget);
			RemoteViews v = views(c, new Choice(widget), f, place[0], place[1], 1);
			if (!given(m, receiver(c, widget), v)) return;
			p.edit().putString(widget, now).apply();
		}
	}

	/** What a preview depends on: it is given again once that changed. */
	static String look(Context c) {
		return Palette.theme(c) + " " + Say.of(c).locale + " " + VERSION;
	}

	/** Android 15 has the method; the library this app is compiled with stops at 14, so it is asked for by its name. */
	private static boolean given(AppWidgetManager m, ComponentName to, RemoteViews v) {
		try {
			return (Boolean) AppWidgetManager.class
				.getMethod("setWidgetPreview", ComponentName.class, int.class, RemoteViews.class)
				.invoke(m, to, AppWidgetProviderInfo.WIDGET_CATEGORY_HOME_SCREEN, v);
		} catch (ReflectiveOperationException e) {
			android.util.Log.w("Clavier", "previews of the widgets", e);
			return false;
		}
	}

	/** Raised when a drawing changes: the previews are then made again. */
	private static final int VERSION = 1; // system-api: what setWidgetPreview was last given

	/** Whether the launcher takes a widget from the application. */
	static boolean adds(Context c) {
		return AppWidgetManager.getInstance(c).isRequestPinAppWidgetSupported();
	}

	static void add(Context c, String widget) {
		AppWidgetManager.getInstance(c).requestPinAppWidget(receiver(c, widget), null, null);
	}
}
