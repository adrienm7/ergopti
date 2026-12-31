package keyboard;

import android.appwidget.AppWidgetManager;
import android.content.Context;
import android.content.SharedPreferences;
import android.graphics.Bitmap;
import android.view.View;
import android.view.ViewGroup;
import android.widget.FrameLayout;
import java.nio.charset.StandardCharsets;
import java.nio.file.*;
import java.util.*;
import org.json.*;
import org.junit.*;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.RuntimeEnvironment;
import org.robolectric.Shadows;
import org.robolectric.annotation.Config;
import org.robolectric.annotation.GraphicsMode;

/** The home screen of a phone that is not there: what it has stored, and the widgets put on it. */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 34)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
public abstract class WidgetBench {

	static final Path CASES = Paths.get(
		System.getProperty("ergopti.packages"),
		"features/touch-keyboard/tests/common/unit/widget_vectors.json"
	);

	Context c;
	long now;

	static JSONObject cases() throws Exception {
		return new JSONObject(new String(Files.readAllBytes(CASES), StandardCharsets.UTF_8));
	}

	@Before
	public void begin() {
		c = RuntimeEnvironment.getApplication();
		now = System.currentTimeMillis();
		Stats.restart();
	}

	@After
	public void end() {
		Stats.restart();
	}

	static String line(JSONArray numbers) throws Exception {
		return numbers.join(",");
	}

	/** Writes a store of the cases in the files of the app, as an earlier typing would have, and reads it back. */
	Figures store(JSONObject s) throws Exception {
		SharedPreferences.Editor days = c.getSharedPreferences(Stats.FILE, 0).edit().clear(),
			hours = c.getSharedPreferences(Stats.HOURS, 0).edit().clear(),
			totals = c.getSharedPreferences(Tally.FILE, 0).edit().clear();
		JSONObject d = s.optJSONObject("days");
		if (d != null) for (Iterator<String> i = d.keys(); i.hasNext(); ) {
			String date = i.next();
			days.putString(date, line(d.getJSONArray(date)));
		}
		JSONObject h = s.optJSONObject("hours");
		if (h != null) for (Iterator<String> i = h.keys(); i.hasNext(); ) {
			String date = i.next();
			StringBuilder b = new StringBuilder();
			JSONObject of = h.getJSONObject(date);
			for (Iterator<String> k = of.keys(); k.hasNext(); ) {
				String hour = k.next();
				b.append(hour)
					.append(':')
					.append(line(of.getJSONArray(hour)))
					.append(';');
			}
			hours.putString(date, b.toString());
		}
		for (String kind : new String[] { Tally.LANGUAGES, Tally.APPS }) put(totals, kind + "/", s.optJSONObject(kind));
		JSONObject keys = s.optJSONObject("keys");
		if (keys != null) for (Iterator<String> i = keys.keys(); i.hasNext(); ) {
			String layout = i.next();
			put(totals, Tally.KEYS + "/" + layout + "/", keys.getJSONObject(layout));
		}
		days.commit();
		hours.commit();
		totals.commit();
		Stats.restart();
		Store.prefs(c)
			.edit()
			.putBoolean(Stats.ON, s.optBoolean("on", true))
			.putString("layout", s.getString("layout"))
			.commit();
		String[] at = s.getString("now").split("[-T:]");
		now = new GregorianCalendar(
			Integer.parseInt(at[0]),
			Integer.parseInt(at[1]) - 1,
			Integer.parseInt(at[2]),
			Integer.parseInt(at[3]),
			Integer.parseInt(at[4])
		).getTimeInMillis();
		Figures f = Figures.of(c, now);
		// The country of the machine that runs this says another first day.
		f.weekStart = s.optInt("weekStart", 1);
		return f;
	}

	static void put(SharedPreferences.Editor e, String before, JSONObject totals) throws Exception {
		if (totals == null) return;
		for (Iterator<String> i = totals.keys(); i.hasNext(); ) {
			String name = i.next();
			e.putInt(before + name, totals.getInt(name));
		}
	}

	Figures busy() throws Exception {
		return store(cases().getJSONObject("stores").getJSONObject("busy"));
	}

	interface Look {
		void at(Choice o, JSONObject d, Faces.Shown s, String size);
	}

	/** Draws every widget in each of its sizes. */
	int each(Figures f, Look look) throws Exception {
		int n = 0;
		Say say = Say.of(c);
		for (String widget : Shared.Widgets.WIDGETS_ID)
			for (String size : Shared.Widgets.WIDGETS_SIZES[Widgets.index(widget)]) {
				Choice o = new Choice(widget);
				JSONObject d = Widgets.shows(c, o, say, f);
				int[] place = Widgets.place(size);
				look.at(o, d, Faces.draw(c, say, o, d, Widgets.tones(c, o), place[0], place[1], 1, 1), size);
				n++;
			}
		return n;
	}

	static int colors(Bitmap b) {
		Set<Integer> all = new HashSet<Integer>();
		for (int x = 0; x < b.getWidth(); x += 2) for (int y = 0; y < b.getHeight(); y += 2) all.add(b.getPixel(x, y));
		return all.size();
	}

	/** Puts a widget on the home screen of the test, with the choices the app would keep. */
	int put(String widget) {
		AppWidgetManager m = AppWidgetManager.getInstance(c);
		int id = Shadows.shadowOf(m).createWidget(provider(widget), R.layout.widget);
		return id;
	}

	static Class<? extends Widget> provider(String widget) {
		try {
			return Class.forName("keyboard.widgets." + widget).asSubclass(Widget.class);
		} catch (ClassNotFoundException e) {
			throw new AssertionError(e);
		}
	}

	static int cells(View v) {
		int n = v.getId() == R.id.widget_cell && v.hasOnClickListeners() ? 1 : 0;
		if (v instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) v).getChildCount(); i++) n += cells(
			((ViewGroup) v).getChildAt(i)
		);
		return n;
	}

	static void all(View v, List<View> in) {
		in.add(v);
		if (v instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) v).getChildCount(); i++) all(
			((ViewGroup) v).getChildAt(i),
			in
		);
	}

	static org.robolectric.android.controller.ActivityController<Notepad> pad(String what) {
		return org.robolectric.Robolectric.buildActivity(Notepad.class, new android.content.Intent(what)).setup();
	}

	static Clips.Clip clip(String text, boolean pinned, boolean sensitive, String name) {
		Clips.Clip k = new Clips.Clip();
		k.text = text;
		k.at = System.currentTimeMillis();
		k.pinned = pinned;
		k.sensitive = sensitive;
		k.name = name;
		return k;
	}

	/** Keeps these in the file of the clipboard, as the keyboard would. */
	void keep(Clips.Clip... some) throws Exception {
		Clips.file(c).delete();
		Clips all = new Clips(c, null);
		all.all.addAll(Arrays.asList(some));
		all.save();
		java.util.concurrent.FutureTask<Void> written = new java.util.concurrent.FutureTask<Void>(
			new Runnable() {
				public void run() {}
			},
			null
		);
		Clips.later(written);
		written.get();
	}
}
