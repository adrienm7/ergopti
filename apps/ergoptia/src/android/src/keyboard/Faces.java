package keyboard;

import android.content.Context;
import android.content.pm.PackageManager;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import java.util.ArrayList;
import java.util.List;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/**
 * The drawing of each widget, from what Figures or Items says it shows: the launcher, the page of the app, the pictures of
 * its picker and the tests all get this one. It also writes the sentence that a screen reader says in its place.
 */
final class Faces {

	/** The size of a widget of so many cells, for the pictures of the picker and the page. */
	static final int[] CELLS = { 0, 74, 160, 248, 336 };
	private static final int DAYS = Figures.WEEK;

	private final Context c;
	private final Say say;
	private final Choice o;
	private final JSONObject d;
	private final StringBuilder spoken = new StringBuilder();
	private Face f;
	private Tones t;
	private float w, h, p;
	private String size;
	private int weekStart, columns;
	private float[] touched;
	private List<JSONObject> buttons;

	private Faces(Context c, Say say, Choice o, JSONObject d) {
		this.c = c;
		this.say = say;
		this.o = o;
		this.d = d;
	}

	/** A picture and its sentence. */
	static final class Shown {

		Bitmap picture;
		String spoken;
		/** The design it took, « 2x2 ». */
		String size;
		/** Where its texts stand, over so many of its own dp. */
		java.util.List<android.graphics.Rect> texts;
		float w, h;
		/** Where the buttons of a composed widget are, and how many stand side by side; null without any. */
		float[] touched;
		int columns;
		List<JSONObject> buttons;
	}

	/** Draws a widget over so many dp, at `dp` pixels each, its texts as large as the user wants them. */
	static Shown draw(Context c, Say say, Choice o, JSONObject d, Tones t, float w, float h, float dp, float text) {
		Faces it = new Faces(c, say, o, d);
		int design = design(o.widget, w, h, text);
		float scale = scale(design, w, h, text);
		Shown s = new Shown();
		s.size = Shared.Widgets.DESIGNS_SIZE[design];
		s.picture = Bitmap.createBitmap(
			Math.max(1, Math.round(w * dp)),
			Math.max(1, Math.round(h * dp)),
			Bitmap.Config.ARGB_8888
		);
		Canvas canvas = new Canvas(s.picture);
		canvas.scale(dp * scale, dp * scale);
		it.w = w / scale;
		it.h = h / scale;
		it.t = t;
		it.size = s.size;
		it.f = new Face(canvas, it.w, it.h, t, say.fromRight());
		it.p = it.f.pad;
		it.weekStart = d.optInt(WEEK_START, 1);
		it.f.ground();
		it.said(d.has(Composed.NAME) ? d.optString(Composed.NAME) : say.get("name." + o.widget));
		try {
			it.draw(d.getString(Figures.STATE));
		} catch (JSONException e) {
			throw new IllegalStateException(o.widget, e);
		}
		s.spoken = it.spoken.toString();
		s.texts = it.f.texts;
		s.touched = it.touched;
		s.columns = it.columns;
		s.buttons = it.buttons;
		s.w = it.w;
		s.h = it.h;
		return s;
	}

	/** The day the week begins with, beside what Figures says. */
	static final String WEEK_START = "weekStart";

	/** How large a design is drawn there: as the user wants its texts, or as its place allows. */
	private static float scale(int design, float w, float h, float text) {
		return Math.min(
			text,
			Math.min(w / Shared.Widgets.DESIGNS_WIDTH[design], h / Shared.Widgets.DESIGNS_HEIGHT[design])
		);
	}

	/** The design that says the most among those drawn nearly as large as any. */
	private static int design(String widget, float w, float h, float text) {
		java.util.List<String> all = java.util.Arrays.asList(Shared.Widgets.DESIGNS_SIZE);
		String[] sizes = Shared.Widgets.WIDGETS_SIZES[Widgets.index(widget)];
		float best = 0;
		for (String s : sizes) best = Math.max(best, scale(all.indexOf(s), w, h, text));
		int found = -1;
		for (String s : sizes)
			if (scale(all.indexOf(s), w, h, text) >= best * Shared.Widgets.LOOK_FULLER) found = all.indexOf(s);
		return found;
	}

	// ----- What the widget shows -----

	private int number(String of) throws JSONException {
		return d.getInt(of);
	}

	private String word(String of) throws JSONException {
		return d.getString(of);
	}

	// ----- Words -----

	private void said(String s) {
		if (!s.isEmpty()) spoken.append(spoken.length() == 0 ? "" : ", ").append(s);
	}

	private String icon() {
		return Items.icon(Shared.Widgets.WIDGETS_ICON[Widgets.index(o.widget)]);
	}

	private String name() {
		return say.get("name." + o.widget);
	}

	private String n(String field) throws JSONException {
		return say.number(number(field));
	}

	private String unit(String unit) {
		return say.get("unit." + unit);
	}

	private String week() {
		return say.get("text.days", "count", say.number(DAYS));
	}

	private String period() {
		return o.period == 365 ? say.get("text.year") : say.get("text.days", "count", say.number(o.period));
	}

	private boolean is(String... sizes) {
		for (String s : sizes) if (s.equals(size)) return true;
		return false;
	}

	private static Integer[] series(JSONArray a) throws JSONException {
		Integer[] v = new Integer[a.length()];
		for (int i = 0; i < v.length; i++) v[i] = a.isNull(i) ? null : (Integer) a.getInt(i);
		return v;
	}

	private static int[] ints(JSONArray a) throws JSONException {
		int[] v = new int[a.length()];
		for (int i = 0; i < v.length; i++) v[i] = a.getInt(i);
		return v;
	}

	/** A short name where a column has room for it, its letter elsewhere. */
	private int days() {
		return is("4x2") && !d.has("week") && !o.widget.equals("accuracy") ? Say.ABBREVIATED : Say.LETTER;
	}

	/** The names of the days that end today. */
	private String[] lately() throws JSONException {
		String[] s = new String[DAYS];
		int first = Figures.number(word("first"));
		for (int i = 0; i < DAYS; i++) s[i] = say.weekday(Math.floorMod(first + i + 3, DAYS), 1, days());
		return s;
	}

	private String[] weekdays() {
		String[] s = new String[DAYS];
		for (int i = 0; i < DAYS; i++) s[i] = say.weekday(i, weekStart, days());
		return s;
	}

	/** The name of a theme: that of the colors every widget may wear, or its own. */
	static String theme(Say say, String id) {
		return say.get((id.equals("light") || id.equals("dark") ? "option.color_" : "theme.") + id);
	}

	private String day(String date) {
		return say.date(Figures.number(date), "dMMMM");
	}

	// ----- The states -----

	private void draw(String state) throws JSONException {
		if (state.equals(Figures.READY)) {
			ready();
			return;
		}
		boolean off = state.equals(Figures.OFF),
			locked = state.equals(Figures.LOCKED);
		String what = d.optString("told", "state." + state),
			text = say.get(what),
			more = off
				? say.get("state.turn_on")
				: locked
					? say.get("state.locked_hint")
					: what.equals("state.empty")
						? say.get("state.empty_hint")
						: "";
		said(text);
		said(more);
		String icon = off ? Icons.QUIET : locked ? Icons.LOCK : icon();
		if (is("1x1")) {
			f.icon(icon, w / 2 - 11, h / 2 - 20, 22, off ? t.warm : t.dim);
			// A dash stands for a sentence too long for one square; the screen reader still says all of it.
			boolean fits = off || f.width(text, Face.SMALL, Face.MEDIUM) <= w - 8;
			f.text(off ? more : fits ? text : "–", w / 2, h / 2 + 18, Face.SMALL, t.ink, Face.MEDIUM, Face.CENTER, w - 8);
			return;
		}
		if (is("2x1", "4x1")) {
			f.badge(icon, p, h / 2 - 20, 40, t.tile, off ? t.warm : t.accent);
			float room = w - p - (p + 50);
			if (!off && f.width(more, Face.SMALL, Face.REGULAR) > room) {
				boolean one = f.width(text, 13, Face.BOLD) <= room;
				f.wrap(text, p + 50, h / 2 + (one ? 5 : -3), 13, t.ink, Face.BOLD, room, 2);
				return;
			}
			f.text(text, p + 50, h / 2 - (more.isEmpty() ? -5 : 2), 13, t.ink, Face.BOLD);
			f.text(more, p + 50, h / 2 + 15, Face.SMALL, off ? t.accentText : t.dim, off ? Face.BOLD : Face.REGULAR);
			return;
		}
		float y = f.head(icon, name(), "");
		y += f.wrap(text, p, y + 18, 16, t.ink, Face.BOLD, w - 2 * p, 2) + 18;
		if (!off) {
			f.wrap(more, p, y, 12.5f, t.dim, Face.REGULAR, w - 2 * p, (int) ((h - p - y) / 16) + 1);
			return;
		}
		float wide = Math.min(w - 2 * p, f.width(more, 13, Face.BOLD) + 32);
		f.tile(p, h - p - 30, wide, 30, 15, t.accent);
		f.text(more, p + wide / 2, h - p - 10.5f, 13, Tones.on(t.accent), Face.BOLD, Face.CENTER, wide - 16);
	}

	private void ready() throws JSONException {
		String i = o.widget;
		if (i.equals(Composed.WIDGET)) composed();
		else if (i.equals("speed_day")) speedDay();
		else if (i.equals("speed_trend")) speedTrend();
		else if (i.equals("goal")) goal();
		else if (i.equals("streak")) streak();
		else if (i.equals("best_speed")) one(n("speed"), unit("wpm"), day(word("date")), Icons.SPARK);
		else if (i.equals("accuracy")) accuracy();
		else if (i.equals("saved")) saved();
		else if (i.equals("words")) lastDays(unit("words"));
		else if (i.equals("typing_time")) lastDays(unit("minutes"));
		else if (i.equals("compare")) compare();
		else if (i.equals("records")) records();
		else if (i.equals("number")) number();
		else if (i.equals("dashboard")) dashboard();
		else if (i.equals("keys_heat")) heat();
		else if (i.equals("hands")) hands();
		else if (i.equals("hours")) hours();
		else if (i.equals("weekdays")) best();
		else if (i.equals("year")) year();
		else if (i.equals("languages") || i.equals("apps")) ranked();
		else if (i.equals("layout")) layout();
		else if (i.equals("find_key")) find();
		else if (i.equals("tip")) tip();
		else if (i.equals("exercise")) exercise();
		else if (i.equals("hotstring")) hotstring();
		else if (i.equals("note")) note();
		else if (i.equals("clips")) clips();
		else if (i.equals("themes")) themes();
		else if (d.has(Items.LABELS)) tiles();
		else button();
	}

	private void composed() throws JSONException {
		Mosaic m = new Mosaic(f, say, d, size);
		m.draw(c);
		for (String s : m.told) said(s);
		touched = m.touched;
		columns = m.columns;
		buttons = m.buttons;
	}

	// ----- The typing -----

	/** A change against what was before, where there is one. */
	private void change(float x, float y, String against) throws JSONException {
		if (d.isNull("change")) return;
		int n = number("change");
		String s = say.signed(n, true);
		said(s + " " + say.get(against));
		if (x + f.width(s, Face.SMALL, Face.BOLD) + 26 > w - p) return;
		x += f.pill(s, x, y, Integer.signum(n)) + 7;
		if (w - p - x > 90) f.text(say.get(against), x, y + 13.5f, Face.SMALL, t.dim, Face.REGULAR);
	}

	private void speedDay() throws JSONException {
		Integer[] v = series(d.getJSONArray("series"));
		int from = number("from");
		String best = say.get("text.best_hour", "hour", say.hour(number("best"))),
			today = say.get("text.today");
		said(n("speed") + " " + unit("wpm_long"));
		said(best);
		if (is("2x1")) {
			f.figure(n("speed"), unit("wpm"), p, h / 2 + 2, 26, w - 2 * p);
			f.line(v, p, h / 2 + 6, w - 2 * p, h / 2 - 12);
			return;
		}
		if (is("4x1")) {
			f.icon(icon(), p, p, 14, t.accent);
			f.text(today, p + 20, p + 11.5f, Face.LABEL, t.dim, Face.MEDIUM, Face.START, w * .42f - p - 20);
			f.figure(n("speed"), unit("wpm"), p, h - p, 28, w * .42f - p - 6);
			f.line(v, w * .42f, 10, w * .58f - p, h - 20);
			return;
		}
		boolean wide = is("4x2");
		float y = f.head(icon(), wide ? name() : today, wide ? best : "");
		float n = f.figure(n("speed"), unit("wpm"), p, y + 31, 36, w - 2 * p);
		if (wide) change(p + n + f.width(unit("wpm"), Face.LABEL, Face.MEDIUM) + 18, y + 13, "text.versus_yesterday");
		f.line(v, p, y + 38, w - 2 * p, h - y - 38 - p - 10);
		ends(say.hour(from), v.length > 1 ? say.hour(from + v.length - 1) : "");
	}

	/** What the first and the last point of a line are, below it. */
	private void ends(String first, String last) {
		f.text(first, p, h - p + 3, 10.5f, t.dim, Face.REGULAR, Face.START, w / 2 - p);
		f.text(last, w - p, h - p + 3, 10.5f, t.dim, Face.REGULAR, Face.END, w / 2 - p);
	}

	private void speedTrend() throws JSONException {
		Integer[] v = series(d.getJSONArray("series"));
		said(period());
		said(n("speed") + " " + unit("wpm_long"));
		float y = f.head(icon(), is("2x2") ? period() : name(), is("2x2") ? "" : period());
		float n = f.figure(n("speed"), unit("wpm"), p, y + 31, 36, w - 2 * p);
		change(p + n + f.width(unit("wpm"), Face.LABEL, Face.MEDIUM) + 18, y + 13, "text.versus_before");
		int today = d.optInt("day");
		String first = o.period == 365 ? say.date(today - 334, "MMMyyyy") : say.date(today - o.period + 1, "dMMM"),
			last = o.period == 365 ? say.date(today, "MMMyyyy") : say.get("text.today");
		if (!is("4x4")) {
			f.line(v, p, y + 38, w - 2 * p, h - y - 38 - p - 10);
			ends(first, last);
			return;
		}
		float low = h - 112;
		f.line(v, p, y + 38, w - 2 * p, low - y - 38 - 24);
		f.text(first, p, low - 10, 10.5f, t.dim, Face.REGULAR, Face.START, w / 2 - p);
		f.text(last, w - p, low - 10, 10.5f, t.dim, Face.REGULAR, Face.END, w / 2 - p);
		JSONArray each = d.getJSONArray("periods");
		float wide = (w - 2 * p - 12) / 3;
		for (int i = 0; i < 3; i++) {
			int days = Shared.Widgets.OPTIONS_PERIOD[i];
			String about = days == 365 ? say.get("text.year") : say.get("text.days", "count", say.number(days)),
				value = each.isNull(i) ? "–" : say.number(each.getInt(i));
			box(p + i * (wide + 6), low, wide, h - p - low, about, value, unit("wpm"));
			said(about + " : " + value);
		}
	}

	/** A tile with a name, a figure and what it is. */
	private void box(float x, float y, float wide, float high, String name, String value, String unit) {
		f.tile(x, y, wide, high, 14, t.tile);
		f.text(name, x + 11, y + 20, Face.SMALL, t.dim, Face.MEDIUM, Face.START, wide - 16);
		float at = unit.isEmpty() ? y + high - 14 : y + high - 28;
		f.text(value, x + 11, at, Math.min(30, high * .34f), t.ink, Face.BOLD, Face.START, wide - 16);
		f.text(unit, x + 11, y + high - 11, Face.SMALL, t.dim, Face.REGULAR, Face.START, wide - 16);
	}

	/** The share in the middle of its ring. */
	private void ring(float x, float y, float r, float wide, int percent, float size) {
		f.ring(x, y, r, wide, percent / 100f);
		f.text(say.percent(percent), x, y + size * .36f, size, t.ink, Face.BOLD, Face.CENTER, 2 * (r - wide) + 4);
	}

	private void goal() throws JSONException {
		int percent = number("percent");
		String of = say.get("text.of", "goal", n("goal")),
			left = say.get("text.to_go", "count", n("left"));
		said(n("words") + " " + unit("words") + " " + of);
		said(say.percent(percent));
		if (is("1x1")) {
			float r = Math.min(w, h) / 2 - 10;
			ring(w / 2, h / 2, r, 7, percent, 17);
			return;
		}
		if (is("4x1")) {
			f.icon(Icons.FLAG, p, p, 14, t.accent);
			float right = f.text(say.percent(percent), w - p, p + 11.5f, 12.5f, t.ink, Face.BOLD, Face.END, 60);
			f.text(
				n("words") + " " + unit("words") + " " + of,
				p + 20,
				p + 11.5f,
				12.5f,
				t.ink,
				Face.BOLD,
				Face.START,
				w - 2 * p - 28 - right
			);
			f.gauge(p, h - p - 13, w - 2 * p, 12, percent / 100f);
			return;
		}
		if (is("4x2")) {
			float r = Math.min(h / 2 - p - 6, 56),
				x = p + 2 * r + 28;
			ring(p + r + 8, h / 2, r, 13, percent, 22);
			f.text(name(), x, p + 12, Face.LABEL, t.dim, Face.MEDIUM);
			f.figure(n("words"), of, x, p + 46, 32, w - x - p);
			f.text(number("left") > 0 ? left : say.get("option.streak_goal"), x, p + 65, 12.5f, t.dim, Face.REGULAR);
			f.week(values(d.getJSONArray("week")), x - 4, h - p - 37, w - x - p + 4, weekdays(), number("today"));
			return;
		}
		float y = f.head(Icons.FLAG, name(), ""),
			r = Math.min((h - y - p) / 2 - 4, w / 2 - p - 6);
		f.ring(w / 2, y + r + 6, r, 11, percent / 100f);
		f.text(n("words"), w / 2, y + r + 11, 21, t.ink, Face.BOLD, Face.CENTER, 2 * r - 24);
		f.text(of, w / 2, y + r + 26, 11, t.dim, Face.REGULAR, Face.CENTER, 2 * r - 30);
	}

	private static Object[] values(JSONArray a) {
		Object[] v = new Object[a.length()];
		for (int i = 0; i < v.length; i++) v[i] = a.opt(i);
		return v;
	}

	private void streak() throws JSONException {
		String record = say.get("text.record", "value", n("record"));
		said(n("days") + " " + unit("days"));
		said(record);
		if (is("1x1", "2x1")) {
			one(n("days"), unit("days"), is("2x1") ? record : "", Icons.BOLT);
			return;
		}
		Object[] week = values(d.getJSONArray("week"));
		if (is("4x1")) {
			f.icon(Icons.BOLT, p, h / 2 - 13, 26, t.warm);
			f.figure(n("days"), unit("days"), p + 36, h / 2 + 3, 28, w * .4f - p - 36);
			f.text(record, p + 36, h / 2 + 20, Face.SMALL, t.dim, Face.REGULAR, Face.START, w * .4f - p - 36);
			f.week(week, w * .4f, h / 2 - 19, w * .6f - p, weekdays(), number("today"));
			return;
		}
		float y = f.head(Icons.BOLT, name(), "");
		f.figure(n("days"), unit("days"), p, y + 34, 38, w - 2 * p);
		f.text(record, p, y + 51, Face.SMALL, t.dim, Face.REGULAR);
		f.week(week, p - 3, h - p - 33, w - 2 * p + 6, weekdays(), number("today"));
	}

	/** One figure, on the three smallest designs. */
	private void one(String value, String unit, String about, String icon) {
		if (o.widget.equals("best_speed")) {
			said(value + " " + unit("wpm_long"));
			said(about);
		}
		if (is("1x1")) {
			f.icon(icon, w / 2 - 9, h / 2 - 28, 18, t.warm);
			f.text(value, w / 2, h / 2 + 13, 23, t.ink, Face.BOLD, Face.CENTER, w - 10);
			f.text(unit, w / 2, h / 2 + 27, 10.5f, t.dim, Face.REGULAR, Face.CENTER, w - 8);
		} else if (is("2x1")) {
			f.badge(icon, p, h / 2 - 20, 40, t.tile, t.warm);
			f.figure(value, unit, p + 50, h / 2 + 4, 26, w - 2 * p - 50);
			f.text(about, p + 50, h / 2 + 20, Face.SMALL, t.dim, Face.REGULAR);
		} else {
			float y = f.head(icon, name(), "");
			f.text(value, p, y + 46, 52, t.ink, Face.BOLD);
			f.text(unit, p, y + 64, Face.LABEL, t.dim, Face.REGULAR);
			f.tile(p, h - p - 24, w - 2 * p, 24, 12, t.tile);
			f.text(about, w / 2, h - p - 8, Face.LABEL, t.ink, Face.BOLD, Face.CENTER, w - 2 * p - 12);
		}
	}

	private void accuracy() throws JSONException {
		int n = number("accuracy");
		String of = say.get("text.not_corrected"),
			wrong = say.get("text.corrected", "count", n("erased"));
		said(say.percent(n) + " " + of);
		said(week());
		if (is("1x1")) {
			ring(w / 2, h / 2, Math.min(w, h) / 2 - 10, 7, n, 17);
			return;
		}
		float y = f.head(icon(), name(), is("4x2") ? week() : "");
		float room = is("4x2") ? w * .45f - p : w - 2 * p;
		f.text(say.percent(n), p, y + 38, 40, t.ink, Face.BOLD, Face.START, room);
		f.wrap(of, p, y + 56, Face.SMALL, t.dim, Face.REGULAR, room, 2);
		if (is("2x2")) {
			f.gauge(p, h - p - 9, w - 2 * p, 9, n / 100f);
			return;
		}
		f.text(wrong, p, h - p, Face.SMALL, t.dim, Face.REGULAR, Face.START, room);
		said(wrong);
		Integer[] v = series(d.getJSONArray("series"));
		int low = 100;
		for (Integer one : v) if (one != null) low = Math.min(low, one);
		// From just under the worst day: otherwise every bar would look the same, and the label tells the last one.
		for (int i = 0; i < v.length; i++) if (v[i] != null) v[i] = v[i] - low + 1;
		f.bars(v, w * .48f, y, w * .52f - p, h - y - p + 2, number("today"), lately(), .35f);
	}

	private static final String[] PARTS = { "text.hotstrings", "text.completion", "text.corrections" };

	private void saved() throws JSONException {
		int[] parts = ints(d.getJSONArray("parts")),
			shares = ints(d.getJSONArray("shares"));
		String time = say.get("text.time_saved", "count", n("minutes"));
		said(n("saved") + " " + unit("keys"));
		said(time);
		said(period());
		if (is("2x1")) {
			f.figure(n("saved"), unit("keys"), p, h / 2 + 3, 26, w - 2 * p);
			f.text(time, p, h / 2 + 20, Face.SMALL, t.dim, Face.REGULAR);
			return;
		}
		float y = f.head(icon(), name(), is("4x2") ? period() : "");
		f.figure(n("saved"), unit("keys"), p, y + 32, 36, w - 2 * p);
		f.text(time, p, y + 50, Face.LABEL, t.dim, Face.REGULAR);
		int most = 0;
		for (int i = 0; i < parts.length; i++) {
			if (parts[i] > parts[most]) most = i;
			if (parts[i] > 0) said(say.get(PARTS[i]) + " " + say.percent(shares[i]));
		}
		if (is("2x2")) {
			f.split(parts, p, h - p - 27, w - 2 * p, 10);
			if (parts[most] > 0) f.text(
				say.get(PARTS[most]) + " " + say.percent(shares[most]),
				p,
				h - p,
				Face.SMALL,
				t.ink,
				Face.BOLD
			);
			return;
		}
		f.split(parts, p, h - p - 33, w - 2 * p, 12);
		legend(PARTS, shares);
	}

	/** What each color of a whole is, side by side; in equal columns when that is too long for the line. */
	private void legend(String[] names, int[] shares) {
		float gap = 14,
			whole = -gap;
		float[] wide = new float[names.length];
		for (int i = 0; i < names.length; i++) {
			wide[i] =
				16 + gap + f.width(say.get(names[i]), 11, Face.MEDIUM) + f.width(say.percent(shares[i]), 11, Face.REGULAR);
			whole += wide[i];
		}
		if (whole > w - 2 * p) java.util.Arrays.fill(wide, (w - 2 * p + gap) / names.length);
		float x = p;
		for (int i = 0; i < names.length; i++) {
			f.tile(x, h - p - 8, 8, 8, 2.5f, t.series[i]);
			String share = say.percent(shares[i]);
			float room = wide[i] - 15 - gap - f.width(share, 11, Face.REGULAR),
				name = f.text(say.get(names[i]), x + 12, h - p, 11, t.ink, Face.MEDIUM, Face.START, room);
			f.text(share, x + 16 + name, h - p, 11, t.dim, Face.REGULAR);
			x += wide[i];
		}
	}

	private void lastDays(String unit) throws JSONException {
		String today = say.get("text.today"),
			all = week() + " : " + n("total") + " " + unit;
		said(today + " : " + n("value") + " " + unit);
		said(all);
		if (is("2x1")) {
			f.figure(n("value"), unit, p, h / 2 + 3, 26, w - 2 * p);
			f.text(name(), p, h / 2 + 20, Face.SMALL, t.dim, Face.REGULAR);
			return;
		}
		float y = f.head(icon(), name(), is("4x2") ? week() : "");
		float n = f.figure(n("value"), unit, p, y + 31, 34, is("4x2") ? w * .5f - p : w - 2 * p);
		if (is("4x2")) f.text(n("total") + " " + unit, w - p, y + 31, 12.5f, t.dim, Face.REGULAR, Face.END, w * .45f - p);
		f.bars(series(d.getJSONArray("series")), p, y + 42, w - 2 * p, h - y - 42 - p + 3, DAYS - 1, lately(), 0);
	}

	private static final String[][] COMPARED = {
		{ "speed", "text.speed" },
		{ "words", "unit.words" },
		{ "accuracy", "name.accuracy" },
	};

	private void compare() throws JSONException {
		float y = f.head(icon(), is("2x2") ? week() : name(), "") + 4;
		for (int i = 0; i < COMPARED.length; i++) {
			JSONArray v = d.getJSONArray(COMPARED[i][0]);
			boolean points = i == 2;
			String label = say.first(COMPARED[i][1]),
				now = text(v, 0, points),
				before = say.get("text.before", "value", text(v, 1, points)),
				change = v.isNull(2) ? "" : say.signed(v.getInt(2), !points);
			// A small text needs more contrast than the mark of a chart: a fall keeps the ink, its sign says it.
			int color = v.optInt(2) > 0 ? t.accentText : t.ink;
			said(label + " : " + now);
			said(before);
			if (is("2x2")) {
				float row = (h - y - p) / 3,
					q = y + i * row;
				f.text(label, p, q + 11, Face.SMALL, t.dim, Face.REGULAR);
				float right = f.text(change, w - p, q + 28, Face.LABEL, color, Face.BOLD, Face.END, 56);
				f.text(now, p, q + 28, 17, t.ink, Face.BOLD, Face.START, w - 2 * p - right - 6);
				continue;
			}
			float wide = (w - 2 * p - 12) / 3,
				x = p + i * (wide + 6);
			f.tile(x, y, wide, h - y - p, 14, t.tile);
			f.text(label, x + 11, y + 19, Face.SMALL, t.dim, Face.MEDIUM, Face.START, wide - 16);
			f.text(now, x + 11, y + 46, 24, t.ink, Face.BOLD, Face.START, wide - 16);
			f.text(before, x + 11, y + 63, 11, t.dim, Face.REGULAR, Face.START, wide - 16);
			f.text(change, x + 11, h - p - 11, 13, color, Face.BOLD, Face.START, wide - 16);
		}
	}

	private String text(JSONArray v, int i, boolean percent) throws JSONException {
		return v.isNull(i) ? "–" : percent ? say.percent(v.getInt(i)) : say.number(v.getInt(i));
	}

	private void records() throws JSONException {
		float y = f.head(icon(), name(), "") + 4;
		JSONArray speed = d.isNull("speed") ? null : d.getJSONArray("speed"),
			words = d.isNull("words") ? null : d.getJSONArray("words");
		String[][] all = {
			{
				Icons.SPARK,
				speed == null ? "–" : say.number(speed.getInt(0)),
				unit("wpm"),
				speed == null ? "" : day(speed.getString(1)),
			},
			{
				Icons.TYPE,
				words == null ? "–" : say.number(words.getInt(0)),
				say.get("text.in_a_day"),
				words == null ? "" : day(words.getString(1)),
			},
			{ Icons.BOLT, n("streak"), say.get("name.streak"), "" },
		};
		for (int i = 0; i < all.length; i++) {
			said(all[i][1] + " " + all[i][2]);
			said(all[i][3]);
			if (is("2x2")) {
				float q = y + (i * (h - y - p)) / 3;
				f.icon(all[i][0], p, q + 5, 17, t.warm);
				f.text(all[i][1], p + 26, q + 15, 17, t.ink, Face.BOLD);
				f.text(all[i][2], p + 26, q + 28, 10.5f, t.dim, Face.REGULAR);
				continue;
			}
			float wide = (w - 2 * p - 12) / 3,
				x = p + i * (wide + 6);
			f.tile(x, y, wide, h - y - p, 14, t.tile);
			f.icon(all[i][0], x + 11, y + 10, 17, t.warm);
			f.text(all[i][1], x + 11, y + 54, 25, t.ink, Face.BOLD, Face.START, wide - 16);
			f.text(all[i][2], x + 11, y + 71, 11, t.dim, Face.REGULAR, Face.START, wide - 16);
			f.text(all[i][3], x + 11, h - p - 9, 11, t.ink, Face.BOLD, Face.START, wide - 16);
		}
	}

	/** What a number is, and its unit. */
	/** The name of a figure, and its unit; a share has none. */
	static String[] metric(Say say, String id) {
		if (id.equals("speed")) return new String[] { "text.speed", say.get("unit.wpm_long") };
		if (id.equals("words")) return new String[] { "name.words", say.get("unit.words") };
		if (id.equals("time")) return new String[] { "name.typing_time", say.get("unit.minutes") };
		if (id.equals("accuracy")) return new String[] { "name.accuracy", "" };
		if (id.equals("saved")) return new String[] { "name.saved", say.get("unit.keys") };
		return new String[] { "name.streak", say.get("unit.days") };
	}

	private void number() throws JSONException {
		String[] about = metric(say, word("metric"));
		String name = say.get(about[0]),
			unit = about[1],
			value = about[1].isEmpty() ? say.percent(number("value")) : n("value");
		said(name + " : " + value + " " + unit);
		if (is("1x1")) {
			f.text(value, w / 2, h / 2 + 8, 30, t.ink, Face.BOLD, Face.CENTER, w - 10);
			f.text(
				unit.isEmpty() ? name : about[0].equals("text.speed") ? unit("wpm") : unit,
				w / 2,
				h / 2 + 23,
				10.5f,
				t.dim,
				Face.REGULAR,
				Face.CENTER,
				w - 8
			);
		} else if (is("2x1", "4x1")) {
			float size = is("4x1") ? 52 : 40,
				wide = f.text(value, p + 2, h / 2 + size * .35f, size, t.ink, Face.BOLD, Face.START, w * .55f);
			float room = w - 2 * p - wide - 12;
			f.text(name, w - p, h / 2 - 2, Face.LABEL, t.ink, Face.BOLD, Face.END, room);
			f.text(
				unit.isEmpty() ? say.get("text.today") : unit,
				w - p,
				h / 2 + 15,
				Face.SMALL,
				t.dim,
				Face.REGULAR,
				Face.END,
				room
			);
		} else {
			f.text(name, w / 2, p + 13, 12.5f, t.dim, Face.MEDIUM, Face.CENTER, w - 2 * p);
			f.text(value, w / 2, h / 2 + 30, 86, t.ink, Face.BOLD, Face.CENTER, w - 2 * p);
			f.text(unit, w / 2, h - p - 2, 12.5f, t.dim, Face.REGULAR, Face.CENTER, w - 2 * p);
		}
	}

	private void dashboard() throws JSONException {
		float y = f.head(icon(), say.get("text.today"), say.date(d.optInt("day"), "EEEEdMMMM")) + 4,
			gap = 7;
		String speed = d.isNull("speed") ? "–" : n("speed"),
			exact = d.isNull("accuracy") ? "–" : say.percent(number("accuracy")),
			accuracy = say.get("name.accuracy");
		said(speed + " " + unit("wpm_long"));
		said(n("words") + " " + unit("words"));
		said(accuracy + " : " + exact);
		said(n("streak") + " " + unit("days"));
		if (is("4x2")) {
			float wide = (w - 2 * p - 3 * gap) / 4,
				high = h - y - p;
			String[][] all = {
				{ Icons.CHART, speed, unit("wpm") },
				{ Icons.TYPE, n("words"), unit("words") },
				{ Icons.DONE, exact, accuracy },
				{ Icons.BOLT, n("streak"), unit("days") },
			};
			for (int i = 0; i < all.length; i++) {
				float x = p + i * (wide + gap);
				f.tile(x, y, wide, high, 14, t.tile);
				f.icon(all[i][0], x + 9, y + 10, 17, t.accent);
				f.text(all[i][1], x + 9, y + high - 25, 22, t.ink, Face.BOLD, Face.START, wide - 13);
				f.text(all[i][2], x + 9, y + high - 10, 11, t.dim, Face.REGULAR, Face.START, wide - 13);
			}
			return;
		}
		float wide = (w - 2 * p - gap) / 2,
			high = (h - y - p - 2 * gap) / 3,
			right = p + wide + gap;
		f.tile(p, y, w - 2 * p, high, 14, t.tile);
		f.text(say.get("text.speed"), p + 12, y + 20, Face.LABEL, t.dim, Face.MEDIUM, Face.START, w * .36f);
		f.figure(speed, unit("wpm"), p + 12, y + high - 14, 32, w * .36f);
		if (d.has("series")) f.line(series(d.getJSONArray("series")), w * .46f, y + 8, w * .54f - p - 10, high - 16);
		float row = y + high + gap,
			r = Math.min(high / 2 - 14, 27);
		f.tile(p, row, wide, high, 14, t.tile);
		ring(p + r + 14, row + high / 2, r, 7, number("percent"), 13);
		float x = p + 2 * r + 26;
		f.text(n("words"), x, row + high / 2 + 1, 18, t.ink, Face.BOLD, Face.START, p + wide - x - 6);
		f.text(
			say.get("text.of", "goal", n("goal")),
			x,
			row + high / 2 + 16,
			11,
			t.dim,
			Face.REGULAR,
			Face.START,
			p + wide - x - 6
		);
		box(right, row, wide, high, say.get("name.streak"), n("streak"), "");
		box(p, row + high + gap, wide, high, accuracy, exact, "");
		box(right, row + high + gap, wide, high, say.get("name.saved"), n("saved"), "");
	}

	// ----- The habits -----

	private static final String[][] ROWS = {
		Shared.Shapes.ROWS_UPPER,
		Shared.Shapes.ROWS_HOME,
		Shared.Shapes.ROWS_LOWER,
	};
	/** How far each row starts, in keys. */
	private static final float[] STAGGER = Shared.Widgets.LOOK_STAGGER;

	/** Colors a key and says what is written on it; null leaves it out. */
	private abstract static class Keycap {

		abstract int color(String code);

		String text(Layout l, String code, String usual) {
			return usual;
		}
	}

	/** The three rows of letters of the layout in use, never mirrored. */
	private void keys(Layout l, int level, float x, float y, float wide, float high, Keycap cap) {
		int most = 0;
		for (String[] row : ROWS) {
			int n = 0;
			for (String code : row) if (l.rows.containsKey(code)) n++;
			most = Math.max(most, n);
		}
		boolean mirrored = f.mirrored;
		f.mirrored = false;
		float unit = wide / (most + STAGGER[1]),
			row = high / ROWS.length,
			gap = Math.min(2, unit * .07f);
		for (int j = 0; j < ROWS.length; j++) {
			float at = x + STAGGER[j] * unit;
			for (String code : ROWS[j]) {
				if (!l.rows.containsKey(code)) continue;
				String v = l.at(code, level);
				String s = v == null ? "" : l.show(v);
				if (level == 0 && s.length() == 1) s = Hotstrings.upper(s);
				f.key(cap.text(l, code, s), at + gap, y + j * row + gap, unit - 2 * gap, row - 2 * gap, cap.color(code));
				at += unit;
			}
		}
		f.mirrored = mirrored;
	}

	private String letter(Layout l, String code) {
		String v = l.at(code, 0);
		return v == null ? "" : Hotstrings.upper(l.show(v));
	}

	private void heat() throws JSONException {
		Layout l = Store.layout(c);
		final JSONObject heat = d.getJSONObject("heat");
		JSONArray top = d.getJSONArray("top");
		float y = f.head(icon(), name(), l.name);
		boolean tall = is("4x4");
		keys(
			l,
			0,
			p - 3,
			y + 2,
			w - 2 * p + 6,
			tall ? h * .42f : h - y - p + 2,
			new Keycap() {
				int color(String code) {
					return f.heat(heat.optInt(code) / 1000f);
				}
			}
		);
		final List<String[]> all = new ArrayList<String[]>();
		for (int i = 0; i < top.length(); i++) {
			String[] one = { letter(l, top.getJSONArray(i).getString(0)), say.permille(top.getJSONArray(i).getInt(1)) };
			all.add(one);
			if (i < 3) said(one[0] + " " + one[1]);
		}
		if (!tall) return;
		float low = y + 14 + h * .42f;
		f.cells(
			all.size(),
			3,
			p,
			low,
			w - 2 * p,
			h - low - p,
			new Face.Cell() {
				void draw(int i, float x, float y, float wide, float high) {
					f.text(all.get(i)[0], x + 11, y + high / 2 + 8, 23, t.accentText, Face.BOLD, Face.START, wide * .35f);
					f.text(all.get(i)[1], x + wide - 10, y + high / 2 + 5, 12.5f, t.ink, Face.BOLD, Face.END, wide * .5f);
				}
			}
		);
	}

	private void hands() throws JSONException {
		int[] two = ints(d.getJSONArray("hands"));
		String left = say.get("text.left"),
			right = say.get("text.right"),
			a = say.percent(two[0]),
			b = say.percent(two[1]);
		said(left + " " + a);
		said(right + " " + b);
		// The left hand stays on the left in every language.
		f.mirrored = false;
		if (is("2x1")) {
			f.text(left, p, h / 2 - 8, Face.SMALL, t.dim, Face.REGULAR, Face.START, w / 2 - p);
			f.text(right, w - p, h / 2 - 8, Face.SMALL, t.dim, Face.REGULAR, Face.END, w / 2 - p);
			f.split(two, p, h / 2 - 2, w - 2 * p, 9);
			f.text(a, p, h / 2 + 23, 14, t.ink, Face.BOLD);
			f.text(b, w - p, h / 2 + 23, 14, t.ink, Face.BOLD, Face.END, w / 2);
			return;
		}
		if (is("2x2")) {
			float y = f.head(icon(), name(), "");
			f.text(a, p, y + 36, 28, t.ink, Face.BOLD, Face.START, w / 2 - p - 4);
			f.text(b, w - p, y + 36, 28, t.ink, Face.BOLD, Face.END, w / 2 - p - 4);
			f.text(left, p, y + 53, Face.SMALL, t.dim, Face.REGULAR, Face.START, w / 2 - p - 4);
			f.text(right, w - p, y + 53, Face.SMALL, t.dim, Face.REGULAR, Face.END, w / 2 - p - 4);
			f.split(two, p, h - p - 13, w - 2 * p, 12);
			return;
		}
		float y = f.head(icon(), name(), "");
		int[] fingers = ints(d.getJSONArray("fingers"));
		int most = 1;
		for (int n : fingers) most = Math.max(most, n);
		float wide = (w - 2 * p - 18) / fingers.length,
			high = h - y - p - 18;
		for (int i = 0; i < fingers.length; i++) {
			float x = p + i * wide + (i > 3 ? 18 : 0),
				tall = Math.max(3, ((high - 16) * fingers[i]) / most);
			f.tile(x + 4, y + high - tall, wide - 8, tall, 8, i < 4 ? t.accent : t.warm);
			f.text(
				say.number(fingers[i]),
				x + wide / 2,
				y + high - tall - 5,
				Face.SMALL,
				t.ink,
				Face.BOLD,
				Face.CENTER,
				wide
			);
		}
		f.text(left + " " + a, p + wide * 2, h - p + 1, Face.LABEL, t.ink, Face.BOLD, Face.CENTER, wide * 4);
		f.text(right + " " + b, p + wide * 6 + 18, h - p + 1, Face.LABEL, t.ink, Face.BOLD, Face.CENTER, wide * 4);
	}

	private void hours() throws JSONException {
		int best = number("best");
		String days = say.get("text.days", "count", say.number(Shared.Widgets.LIMITS_HOURS_DAYS)),
			busy = say.get("text.busiest");
		said(busy + " : " + say.hour(best));
		said(days);
		float y = f.head(icon(), name(), is("4x2") ? days : "");
		float n = f.text(say.hour(best), p, y + 28, 30, t.ink, Face.BOLD);
		if (is("4x2")) f.text(busy, p + n + 8, y + 28, 12.5f, t.dim, Face.REGULAR);
		else f.text(busy, p, y + 45, Face.SMALL, t.dim, Face.REGULAR);
		float top = y + (is("4x2") ? 38 : 52);
		f.bars(series(d.getJSONArray("series")), p, top, w - 2 * p, h - top - p - 11, best, null, 0);
		int marks = is("4x2") ? 4 : 2;
		for (int i = 0; i < marks; i++) f.text(
			say.hour((i * 24) / marks),
			p + ((w - 2 * p) * i) / marks,
			h - p + 3,
			10.5f,
			t.dim,
			Face.REGULAR,
			Face.START,
			(w - 2 * p) / marks - 4
		);
	}

	private void best() throws JSONException {
		int best = number("best");
		Integer[] v = series(d.getJSONArray("series"));
		String day = say.weekday(best, weekStart, Say.WHOLE),
			mean = say.get("text.average", "count", say.number(v[best]));
		said(day);
		said(mean);
		float y = f.head(icon(), name(), "");
		f.text(day, p, y + 28, 28, t.ink, Face.BOLD, Face.START, is("4x2") ? w * .48f : w - 2 * p);
		if (is("4x2")) f.text(mean, w - p, y + 28, 12.5f, t.dim, Face.REGULAR, Face.END, w * .45f - p);
		f.bars(v, p, y + 40, w - 2 * p, h - y - 40 - p + 3, best, weekdays(), 0);
	}

	private void year() throws JSONException {
		String levels = word("levels");
		boolean small = is("2x2");
		int shown = DAYS * (small ? Shared.Widgets.LIMITS_WEEKS_SHORT : Shared.Widgets.LIMITS_WEEKS),
			first = Figures.number(word("from")) + levels.length() - shown;
		levels = levels.substring(levels.length() - shown);
		int typed = 0;
		for (char level : levels.toCharArray()) if (level > '0') typed++;
		said(say.number(typed) + " " + unit("days"));
		float y = f.head(icon(), name(), "");
		if (small) {
			f.squares(levels, p, y + 14, w - 2 * p, h - y - 14 - p);
			months(first, y + 8, w - 2 * p, h - y - 14 - p, Shared.Widgets.LIMITS_WEEKS_SHORT);
			return;
		}
		float high = Math.min(h - y - 52 - p, ((w - 2 * p) / Shared.Widgets.LIMITS_WEEKS) * DAYS),
			low = h - p - high;
		f.figure(say.number(typed), unit("days"), p, y + 29, 32, w * .5f);
		String less = say.get("text.less"),
			more = say.get("text.more");
		float x = w - p - f.width(more, 10.5f, Face.REGULAR);
		f.text(more, w - p, y + 29, 10.5f, t.dim, Face.REGULAR, Face.END, 60);
		for (int i = t.levels.length - 1; i >= 0; i--) f.tile((x -= 13) - 2, y + 20, 10, 10, 3, t.levels[i]);
		f.text(less, x - 7, y + 29, 10.5f, t.dim, Face.REGULAR, Face.END, 60);
		months(first, low - 5, w - 2 * p, high, Shared.Widgets.LIMITS_WEEKS);
		f.squares(levels, p, low, w - 2 * p, high);
	}

	/** The name of each month above its first whole week. */
	private void months(int first, float y, float wide, float high, int weeks) {
		float step = Math.min((wide + 2) / weeks, (high + 2) / DAYS),
			left = p + (wide - step * weeks) / 2,
			free = -1;
		for (int i = 0; i < weeks; i++) {
			int day = first + i * DAYS;
			if (Figures.parts(day)[2] > DAYS) continue;
			String s = say.date(day, "MMM");
			float x = left + i * step,
				n = f.width(s, 10, Face.REGULAR);
			if (x < free || x + n > p + wide) continue;
			f.text(s, x, y, 10, t.dim, Face.REGULAR, Face.START, 60);
			free = x + n + 4;
		}
	}

	private void ranked() throws JSONException {
		boolean apps = o.widget.equals("apps");
		JSONArray names = d.getJSONArray("names");
		int[] shares = ints(d.getJSONArray("shares"));
		int rest = number("rest"),
			n = shares.length + (rest > 0 ? 1 : 0);
		String[] name = new String[n];
		int[] share = java.util.Arrays.copyOf(shares, n);
		if (rest > 0) share[n - 1] = rest;
		for (int i = 0; i < n; i++) {
			name[i] =
				i == shares.length ? say.get("text.others") : apps ? app(names.getString(i)) : say.language(names.getString(i));
			said(name[i] + " " + say.percent(share[i]));
		}
		if (is("2x1")) {
			f.text(name[0] + " " + say.percent(share[0]), p, h / 2 - 7, 13, t.ink, Face.BOLD);
			f.split(share, p, h / 2 + 1, w - 2 * p, 9);
			StringBuilder more = new StringBuilder();
			for (int i = 1; i < n; i++) more
				.append(i > 1 ? ", " : "")
				.append(name[i])
				.append(' ')
				.append(say.percent(share[i]));
			f.text(more.toString(), p, h / 2 + 25, 10.5f, t.dim, Face.REGULAR);
			return;
		}
		float y = f.head(icon(), name(), "") + 2;
		if (is("2x2") || apps) {
			int shown = Math.min(n, 4);
			float row = Math.min(32, (h - y - p + 4) / shown);
			for (int i = 0; i < shown; i++) f.rank(
				name[i],
				say.percent(share[i]),
				share[i],
				100,
				p,
				y + i * row,
				w - 2 * p,
				row
			);
			return;
		}
		f.split(share, p, y + 6, w - 2 * p, 18);
		float wide = (w - 2 * p) / n;
		for (int i = 0; i < n; i++) {
			float x = p + i * wide;
			f.tile(x, h - p - 44, 9, 9, 3, t.series[i]);
			f.text(name[i], x + 14, h - p - 35.5f, Face.LABEL, t.dim, Face.REGULAR, Face.START, wide - 18);
			f.text(say.percent(share[i]), x, h - p - 5, 25, t.ink, Face.BOLD, Face.START, wide - 6);
		}
	}

	/** The name of an application, or its identifier once it is gone. */
	private String app(String id) {
		PackageManager m = c.getPackageManager();
		try {
			return m.getApplicationLabel(m.getApplicationInfo(id, 0)).toString();
		} catch (PackageManager.NameNotFoundException e) {
			return id.substring(id.lastIndexOf('.') + 1);
		}
	}

	// ----- To learn -----

	private final Keycap plain = new Keycap() {
		int color(String code) {
			return t.tile;
		}
	};

	private void layout() {
		Layout l = Store.layout(c);
		int level = java.util.Arrays.asList(Shared.Widgets.OPTIONS_LAYER).indexOf(o.layer);
		said(l.name);
		String shown = level == 0 ? say.get("option.layer_base") : level == 1 ? "Shift" : "AltGr";
		float y = f.head(icon(), l.name, shown);
		if (!is("4x4")) {
			keys(l, level, p - 3, y + 2, w - 2 * p + 6, h - y - p + 3, plain);
			return;
		}
		float high = (h - y - p - 24) / 2;
		keys(l, level, p - 3, y + 2, w - 2 * p + 6, high, plain);
		f.text(level == 2 ? "Shift" : "AltGr", p, y + high + 19, Face.LABEL, t.dim, Face.MEDIUM);
		keys(l, level == 2 ? 1 : 2, p - 3, y + high + 26, w - 2 * p + 6, high, plain);
	}

	private void find() throws JSONException {
		Layout l = Store.layout(c);
		final String code = word("code");
		final boolean small = is("2x2");
		String s = letter(l, code),
			ask = say.get("text.where");
		said(ask);
		said(s);
		float y = f.head(icon(), ask, "");
		Keycap cap = new Keycap() {
			int color(String c) {
				return c.equals(code) ? t.warm : t.tile;
			}

			String text(Layout l, String c, String usual) {
				return small ? "" : usual;
			}
		};
		if (small) {
			f.text(s, p, y + 34, 36, t.ink, Face.BOLD);
			keys(l, 0, p - 3, y + 44, w - 2 * p + 6, h - y - p - 42, cap);
			return;
		}
		f.tile(p, y + 5, 70, h - y - 5 - p, 16, t.tile);
		f.text(s, p + 35, (y + 5 + h - p) / 2 + 15, 42, t.ink, Face.BOLD, Face.CENTER, 60);
		float x = f.mirrored ? p - 3 : p + 76;
		keys(l, 0, x, y + 5, w - 2 * p - 74, h - y - 5 - p, cap);
	}

	private void tip() throws JSONException {
		String s = say.get("tip." + word("id"));
		said(s);
		if (is("4x1")) {
			f.badge(Icons.BULB, p, h / 2 - 20, 40, t.tile, t.warm);
			f.wrap(s, p + 52, h / 2 - 2, 13.5f, t.ink, Face.MEDIUM, w - 2 * p - 52, 2);
			return;
		}
		float y = f.head(Icons.BULB, name(), "");
		boolean wide = is("4x2");
		f.wrap(s, p, y + 18, wide ? 17 : 15, t.ink, Face.MEDIUM, w - 2 * p, wide ? 2 : 5);
		if (!wide) return;
		String go = say.get("text.try");
		float n = f.width(go, 12.5f, Face.BOLD) + 30;
		f.tile(p, h - p - 27, n, 27, 13.5f, t.accent);
		f.text(go, p + n / 2, h - p - 9, 12.5f, Tones.on(t.accent), Face.BOLD, Face.CENTER, n);
	}

	/** A round button that goes on, pointing the way the text is read. */
	private void go(float x, float y, float r) {
		f.tile(x - r, y - r, 2 * r, 2 * r, r, t.accent);
		f.icon(f.mirrored ? Icons.LEFT : Icons.RIGHT, x - r * .6f, y - r * .6f, r * 1.2f, Tones.on(t.accent));
	}

	private void exercise() throws JSONException {
		String about = say.get("text.exercise", "count", say.number(Shared.Widgets.LIMITS_EXERCISE_WORDS));
		said(about);
		if (is("2x1", "4x1")) {
			float r = is("2x1") ? 17 : 20;
			f.text(
				is("2x1") ? say.get("shortcut.exercise") : name(),
				p,
				h / 2 - (is("2x1") ? 8 : 3),
				15,
				t.ink,
				Face.BOLD,
				Face.START,
				w - 2 * p - 2 * r - 8
			);
			f.wrap(
				about,
				p,
				h / 2 + (is("2x1") ? 7 : 14),
				Face.SMALL,
				t.dim,
				Face.REGULAR,
				w - 2 * p - 2 * r - 8,
				is("2x1") ? 2 : 1
			);
			go(w - p - r, h / 2, r);
			return;
		}
		float y = f.head(icon(), say.get("shortcut.exercise"), "");
		f.text(word("word"), p, y + 30, 26, t.ink, Face.BOLD);
		f.wrap(about, p, y + 52, Face.LABEL, t.dim, Face.REGULAR, w - 2 * p - 34, 3);
		go(w - p - 19, h - p - 19, 19);
	}

	private void hotstring() throws JSONException {
		String key = word("trigger"),
			text = word("text"),
			less = say.get(
				"text.instead",
				"few",
				say.number(key.codePointCount(0, key.length())),
				"many",
				say.number(text.codePointCount(0, text.length()) + 1)
			);
		said(key + " → " + text);
		said(less);
		// Both are written from the left, whatever the language of the phone.
		if (is("2x1", "4x1")) {
			boolean wide = is("4x1");
			if (wide) f.icon(Icons.BOLT, p, h / 2 - 10, 20, t.warm);
			float x = p + (wide ? 30 : 0);
			if (!wide) {
				keycap(key, x, h / 2 - 27, 14);
				f.text(text, x, h / 2 + 20, 16, t.accentText, Face.BOLD);
				return;
			}
			x += keycap(key, x, h / 2 - 17, 19) + 10;
			f.icon(f.mirrored ? Icons.LEFT : Icons.RIGHT, x, h / 2 - 9, 18, t.dim);
			f.text(text, x + 28, h / 2 + 7, 20, t.accentText, Face.BOLD);
			return;
		}
		boolean wide = is("4x2");
		float y = f.head(Icons.BOLT, name(), wide ? less : "");
		keycap(key, p, y + 6, wide ? 24 : 20);
		if (wide) f.wrap(text, p, h - p - 6, 28, t.accentText, Face.BOLD, w - 2 * p, 1);
		else {
			f.text(text, p, h - p - 20, 22, t.accentText, Face.BOLD);
			f.text(less, p, h - p, Face.SMALL, t.dim, Face.REGULAR);
		}
	}

	private float keycap(String s, float x, float y, float size) {
		float wide = f.width(s, size, Face.BOLD) + size;
		f.tile(x, y, wide, size * 1.7f, size * .45f, t.track);
		f.text(s, x + wide / 2, y + size * 1.2f, size, t.ink, Face.BOLD, Face.CENTER, wide);
		return wide;
	}

	// ----- One touch -----

	private static final int EDGE = Shared.Widgets.LOOK_MARGIN;

	/** The columns of a design whose tiles each do something: the places that are touched follow them. */
	static int columns(String size, int n) {
		return size.equals("2x2") ? (n <= 4 ? 2 : 3) : size.equals("4x1") ? n : n <= 8 ? 4 : 6;
	}

	/** How many tiles a design holds. */
	static int room(String widget, String size) {
		if (widget.equals("clips")) return size.equals("2x2") ? 3 : size.equals("4x2") ? 4 : 6;
		if (widget.equals("layouts") || widget.equals("shortcuts")) return 4;
		if (widget.equals("themes")) return size.equals("4x1") ? 5 : 8;
		return size.equals("2x2") ? 9 : size.equals("4x1") ? 6 : 12;
	}

	private void tiles() throws JSONException {
		final JSONArray labels = d.getJSONArray(Items.LABELS),
			icons = d.optJSONArray(Items.ICONS);
		final int on = d.optInt("on", -1),
			n = Math.min(labels.length(), room(o.widget, size));
		final boolean emoji = o.widget.equals("emojis");
		f.cells(
			n,
			columns(size, n),
			EDGE,
			EDGE,
			w - 2 * EDGE,
			h - 2 * EDGE,
			new Face.Cell() {
				void draw(int i, float x, float y, float wide, float high) {
					String s = labels.optString(i);
					if (icons == null) {
						float size = Math.min(wide, high) * (emoji ? .58f : .5f);
						f.text(s, x + wide / 2, y + high / 2 + size * .36f, size, t.ink, Face.MEDIUM, Face.CENTER, wide);
						return;
					}
					boolean chosen = i == on;
					if (chosen) f.tile(x, y, wide, high, 12, t.accent);
					int ink = chosen ? Tones.on(t.accent) : t.ink;
					f.icon(
						Items.icon(chosen ? "DONE" : icons.optString(i)),
						x + wide / 2 - 10,
						y + high / 2 - 20,
						20,
						chosen ? ink : t.accent
					);
					f.text(s, x + wide / 2, y + high / 2 + 15, Face.SMALL, ink, Face.MEDIUM, Face.CENTER, wide - 8);
				}
			}
		);
	}

	private void themes() throws JSONException {
		final JSONArray ids = d.getJSONArray(Items.ACTS);
		final int on = d.optInt("on", -1),
			n = Math.min(ids.length(), room(o.widget, size));
		f.cells(
			n,
			columns(size, n),
			EDGE,
			EDGE,
			w - 2 * EDGE,
			h - 2 * EDGE,
			new Face.Cell() {
				void draw(int i, float x, float y, float wide, float high) {
					Palette q = Palette.of(c, ids.optString(i));
					if (i == on) f.tile(x - 2, y - 2, wide + 4, high + 4, 13, t.ink);
					f.tile(x, y, wide, high, 12, q.back);
					float key = (wide - 16) / 3;
					for (int k = 0; k < 3; k++) f.tile(x + 9 + k * key, y + 8, key - 2, high - 31, 4, k == 2 ? q.accent : q.key);
					f.text(
						theme(say, ids.optString(i)),
						x + wide / 2,
						y + high - 8,
						10.5f,
						q.contrastOnBack(),
						Face.BOLD,
						Face.CENTER,
						wide - 8
					);
				}
			}
		);
	}

	private void clips() throws JSONException {
		final JSONArray labels = d.getJSONArray(Items.LABELS);
		int n = Math.min(labels.length(), room(o.widget, size));
		float y = f.head(icon(), name(), "") + 2;
		int columns = is("4x2") && n > 2 ? 2 : 1;
		f.cells(
			n,
			columns,
			p - 3,
			y,
			w - 2 * p + 6,
			h - y - p + 3,
			new Face.Cell() {
				void draw(int i, float x, float y, float wide, float high) {
					boolean copies = wide > 130;
					float room = wide - (copies ? 38 : 18);
					String s = f.cut(labels.optString(i), 12.5f, Face.MEDIUM, room);
					f.text(s, x + 10, y + high / 2 + 4.5f, 12.5f, t.ink, Face.MEDIUM, Face.START, room);
					if (copies) f.icon(Icons.COPY, x + wide - 24, y + high / 2 - 7, 14, t.dim);
				}
			}
		);
	}

	private void note() throws JSONException {
		String s = word("text");
		said(s);
		float y = f.head(icon(), name(), "");
		f.wrap(s, p, y + 17, 15, t.ink, Face.MEDIUM, w - 2 * p, (int) ((h - y - p) / 19.5f));
	}

	/** One thing to do: its icon and its name, and what it does where there is room. */
	private void button() throws JSONException {
		String about = d.optString("about");
		if (o.widget.equals("learned")) said(about);
		if (is("1x1")) {
			f.icon(icon(), w / 2 - 12, h / 2 - 21, 24, t.accent);
			f.text(
				o.widget.equals("learned") ? about : name(),
				w / 2,
				h / 2 + 19,
				10.5f,
				t.ink,
				Face.MEDIUM,
				Face.CENTER,
				w - 8
			);
			return;
		}
		f.badge(icon(), p, h / 2 - 20, 40, t.accent, Tones.on(t.accent));
		f.text(name(), p + 50, h / 2 + (about.isEmpty() ? 5 : -2), 13, t.ink, Face.BOLD);
		f.text(about, p + 50, h / 2 + 14, Face.SMALL, t.dim, Face.REGULAR);
	}
}
