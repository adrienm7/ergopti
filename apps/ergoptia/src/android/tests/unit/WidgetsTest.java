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

/** The widgets of the home screen: every number by the shared cases, every state, every size, and what a touch does. */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 34)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
public class WidgetsTest {

	private static final Path CASES = Paths.get(
		System.getProperty("ergopti.packages"),
		"features/touch-keyboard/tests/common/unit/widget_vectors.json"
	);
	private Context c;
	private long now;

	private static JSONObject cases() throws Exception {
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

	// ======= Numbers =======

	private static String line(JSONArray numbers) throws Exception {
		return numbers.join(",");
	}

	/** Writes a store of the cases in the files of the app, as an earlier typing would have, and reads it back. */
	private Figures store(JSONObject s) throws Exception {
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

	private static void put(SharedPreferences.Editor e, String before, JSONObject totals) throws Exception {
		if (totals == null) return;
		for (Iterator<String> i = totals.keys(); i.hasNext(); ) {
			String name = i.next();
			e.putInt(before + name, totals.getInt(name));
		}
	}

	/** The same JSON, whatever the order of its keys: a tree of plain values. */
	private static Object plain(Object v) throws Exception {
		if (v instanceof JSONObject) {
			Map<String, Object> m = new TreeMap<String, Object>();
			for (Iterator<String> i = ((JSONObject) v).keys(); i.hasNext(); ) {
				String k = i.next();
				m.put(k, plain(((JSONObject) v).get(k)));
			}
			return m;
		}
		if (v instanceof JSONArray) {
			List<Object> l = new ArrayList<Object>();
			for (int i = 0; i < ((JSONArray) v).length(); i++) l.add(plain(((JSONArray) v).get(i)));
			return l;
		}
		return v == JSONObject.NULL ? null : v.toString();
	}

	private static Choice choice(String widget, JSONObject options) throws Exception {
		Choice o = new Choice(widget);
		for (Iterator<String> i = options.keys(); i.hasNext(); ) {
			String k = i.next();
			o.set(k, options.getString(k));
		}
		return o;
	}

	@Test
	public void everyNumberIsThatOfTheSharedCases() throws Exception {
		JSONObject all = cases();
		JSONArray list = all.getJSONArray("cases");
		List<String> wrong = new ArrayList<String>();
		for (int i = 0; i < list.length(); i++) {
			JSONObject it = list.getJSONObject(i);
			String widget = it.getString("widget");
			Figures f = store(all.getJSONObject("stores").getJSONObject(it.getString("store")));
			Object got = plain(f.of(widget, choice(widget, it.getJSONObject("options")))),
				want = plain(it.getJSONObject("expect"));
			if (!want.equals(got)) wrong.add(
				it.getString("store") + " " + widget + it.get("options") + "\n  " + want + "\n  " + got
			);
		}
		Assert.assertTrue(list.length() > 80);
		Assert.assertEquals("", String.join("\n", wrong));
	}

	@Test
	public void everyColorIsThatOfTheSharedCases() throws Exception {
		JSONArray list = cases().getJSONArray("tones");
		for (int i = 0; i < list.length(); i++) {
			JSONObject t = list.getJSONObject(i),
				want = t.getJSONObject("expect");
			Tones got = Tones.of(
				color(t, "back"),
				color(t, "top"),
				color(t, "key"),
				color(t, "ink"),
				color(t, "accent"),
				t.getInt("transparency")
			);
			String name = t.getString("name") + " " + t.getInt("transparency");
			Assert.assertEquals(name, want.getInt("opacity"), got.opacity);
			near(name + " top", color(want, "top"), got.top);
			near(name + " back", color(want, "back"), got.back);
			near(name + " tile", color(want, "tile"), got.tile);
			near(name + " track", color(want, "track"), got.track);
			near(name + " ink", color(want, "ink"), got.ink);
			near(name + " dim", color(want, "dim"), got.dim);
			near(name + " accentText", color(want, "accentText"), got.accentText);
			near(name + " accent", color(want, "accent"), got.accent);
			near(name + " warm", color(want, "warm"), got.warm);
		}
		Assert.assertTrue(list.length() > 0);
	}

	private static int color(JSONObject o, String name) throws Exception {
		return android.graphics.Color.parseColor(o.getString(name));
	}

	private static void near(String name, int want, int got) {
		for (int shift = 0; shift < 24; shift += 8) Assert.assertEquals(
			name + String.format(" #%06x #%06x", want & 0xffffff, got & 0xffffff),
			(want >> shift) & 255,
			(got >> shift) & 255,
			2
		);
	}

	@Test
	public void aDayHasItsNumberAndItsDate() throws Exception {
		JSONArray list = cases().getJSONArray("days_since_1970");
		for (int i = 0; i < list.length(); i++) {
			JSONObject d = list.getJSONObject(i);
			Assert.assertEquals(d.getInt("day"), Figures.number(d.getString("date")));
			Assert.assertEquals(d.getString("date"), Figures.date(d.getInt("day")));
		}
	}

	// ======= Drawing =======

	private Figures busy() throws Exception {
		return store(cases().getJSONObject("stores").getJSONObject("busy"));
	}

	private interface Look {
		void at(Choice o, JSONObject d, Faces.Shown s, String size);
	}

	/** Draws every widget in each of its sizes. */
	private int each(Figures f, Look look) throws Exception {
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

	private static int colors(Bitmap b) {
		Set<Integer> all = new HashSet<Integer>();
		for (int x = 0; x < b.getWidth(); x += 2) for (int y = 0; y < b.getHeight(); y += 2) all.add(b.getPixel(x, y));
		return all.size();
	}

	@Test
	public void everySizeIsDrawnAsLargeAsAskedAndSaysItself() throws Exception {
		Widgets.note(c, "Acheter du pain");
		int n = each(
			busy(),
			new Look() {
				public void at(Choice o, JSONObject d, Faces.Shown s, String size) {
					String name = o.widget + " " + size;
					int[] place = Widgets.place(size);
					Assert.assertEquals(name, size, s.size);
					Assert.assertEquals(name, place[0], s.picture.getWidth());
					Assert.assertEquals(name, place[1], s.picture.getHeight());
					Assert.assertTrue(name + " is blank", colors(s.picture) > 8);
					Assert.assertTrue(name + " says " + s.spoken, s.spoken.startsWith(Say.of(c).get("name." + o.widget)));
					Assert.assertFalse(name + " says " + s.spoken, s.spoken.contains("null") || s.spoken.contains("{"));
				}
			}
		);
		int sizes = 0;
		for (String[] of : Shared.Widgets.WIDGETS_SIZES) sizes += of.length;
		Assert.assertEquals(sizes, n);
		Assert.assertTrue(sizes >= 90);
	}

	/** Two texts that touch, or one that leaves the widget, in a language and for the size of text of a user. */
	private void apart(String where, Figures f, float text, List<String> wrong) throws Exception {
		Say say = Say.of(c);
		for (String widget : Shared.Widgets.WIDGETS_ID)
			for (String size : Shared.Widgets.WIDGETS_SIZES[Widgets.index(widget)]) {
				Choice o = new Choice(widget);
				int[] place = Widgets.place(size);
				Faces.Shown s = Faces.draw(
					c,
					say,
					o,
					Widgets.shows(c, o, say, f),
					Widgets.tones(c, o),
					place[0],
					place[1],
					1,
					text
				);
				String name = where + " " + widget + " " + size + " as " + s.size;
				for (int i = 0; i < s.texts.size(); i++) {
					android.graphics.Rect a = s.texts.get(i);
					if (a.isEmpty()) continue;
					if (a.left < 0 || a.top < 0 || a.right > s.w + 1 || a.bottom > s.h - 1) wrong.add(name + " leaves by " + a);
					for (int k = 0; k < i; k++) {
						android.graphics.Rect b = new android.graphics.Rect(s.texts.get(k));
						b.inset(1, 1);
						if (!b.isEmpty() && android.graphics.Rect.intersects(a, b)) wrong.add(name + " " + a + " over " + b);
					}
				}
			}
	}

	@Test
	public void noTextTouchesAnotherInAnyLanguageOrSize() throws Exception {
		List<String> wrong = new ArrayList<String>();
		for (String language : new String[] { "fr-rFR", "de-rDE", "ru-rRU", "pl-rPL", "ar-rEG", "ja-rJP" }) {
			RuntimeEnvironment.setQualifiers(language);
			for (float text : new float[] { 1, 1.3f, 2 }) apart(language + " " + text, busy(), text, wrong);
		}
		Assert.assertEquals("", String.join("\n", wrong));
	}

	@Test
	public void withoutStatisticsAWidgetSaysSoAndNeverAZero() throws Exception {
		final Figures f = store(cases().getJSONObject("stores").getJSONObject("off"));
		final String off = Say.of(c).get("state.off");
		each(
			f,
			new Look() {
				public void at(Choice o, JSONObject d, Faces.Shown s, String size) {
					if (!Example.has(o.widget)) return;
					Assert.assertEquals(o.widget, Figures.OFF, d.optString(Figures.STATE));
					Assert.assertTrue(o.widget + ": " + s.spoken, s.spoken.contains(off));
					Assert.assertFalse(o.widget + ": " + s.spoken, s.spoken.matches(".*\\d.*"));
				}
			}
		);
	}

	@Test
	public void aPrivateWidgetHidesWhatItShowsWhileThePhoneIsLocked() throws Exception {
		Widgets.note(c, "secret");
		android.app.KeyguardManager k = (android.app.KeyguardManager) c.getSystemService(Context.KEYGUARD_SERVICE);
		Shadows.shadowOf(k).setIsDeviceLocked(true);
		int hidden = 0;
		Figures f = busy();
		for (String widget : Shared.Widgets.WIDGETS_ID) {
			JSONObject d = Widgets.shows(c, new Choice(widget), Say.of(c), f);
			boolean secret = Shared.Widgets.WIDGETS_PRIVATE[Widgets.index(widget)];
			Assert.assertEquals(widget, secret, d.getString(Figures.STATE).equals(Figures.LOCKED));
			if (!secret) continue;
			hidden++;
			Assert.assertFalse(d.toString(), d.toString().contains("secret") || d.has("text") || d.has(Items.LABELS));
		}
		Assert.assertTrue(hidden >= 3);
	}

	// ======= On the home screen =======

	/** Puts a widget on the home screen of the test, with the choices the app would keep. */
	private int put(String widget) {
		AppWidgetManager m = AppWidgetManager.getInstance(c);
		int id = Shadows.shadowOf(m).createWidget(provider(widget), R.layout.widget);
		return id;
	}

	private static Class<? extends Widget> provider(String widget) {
		try {
			return Class.forName("keyboard.widgets." + widget).asSubclass(Widget.class);
		} catch (ClassNotFoundException e) {
			throw new AssertionError(e);
		}
	}

	private static int cells(View v) {
		int n = v.getId() == R.id.widget_cell && v.hasOnClickListeners() ? 1 : 0;
		if (v instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) v).getChildCount(); i++) n += cells(
			((ViewGroup) v).getChildAt(i)
		);
		return n;
	}

	@Test
	public void androidShowsEachWidgetAndEachTileIsTouched() throws Exception {
		Figures f = busy();
		for (String widget : Shared.Widgets.WIDGETS_ID)
			for (String size : Shared.Widgets.WIDGETS_SIZES[Widgets.index(widget)]) {
				int[] place = Widgets.place(size);
				Choice o = new Choice(widget);
				View v = Widgets.views(c, o, f, place[0], place[1], 1).apply(c, new FrameLayout(c));
				String name = widget + " " + size;
				Assert.assertTrue(name, v.hasOnClickListeners());
				Assert.assertTrue(name, v.getContentDescription().length() > 0);
				JSONArray acts = Widgets.shows(c, o, Say.of(c), f).optJSONArray(Items.ACTS);
				Assert.assertEquals(name, acts == null ? 0 : Math.min(acts.length(), Faces.room(widget, size)), cells(v));
			}
	}

	@Test
	public void totalsAreOnlyCountedWhileAWidgetShowsThem() {
		Assert.assertFalse(Widgets.counts(c, Tally.LANGUAGES));
		Tally t = new Tally(c);
		t.language("fr");
		t.save();
		Assert.assertEquals(0, Tally.read(c, Tally.LANGUAGES, "").size());
		int id = put("languages");
		Assert.assertTrue(t.counts());
		t.language("fr");
		t.save();
		Assert.assertEquals(Integer.valueOf(1), Tally.read(c, Tally.LANGUAGES, "").get("fr"));
		new Widget().onDeleted(c, new int[] { id });
		Assert.assertFalse(t.counts());
		Assert.assertEquals("erased with the last widget", 0, Tally.read(c, Tally.LANGUAGES, "").size());
	}

	private static void type(Tally t) {
		t.counts();
		t.key("ergopti", "KeyE");
		t.language("fr");
		t.app("com.android.settings");
	}

	private int total(String kind) {
		return Tally.read(c, kind, kind.equals(Tally.KEYS) ? "ergopti" : "").size();
	}

	@Test
	public void eachTotalGoesWithTheLastWidgetThatShowsIt() {
		String[][] all = {
			{ "keys_heat", Tally.KEYS },
			{ "hands", Tally.KEYS },
			{ "languages", Tally.LANGUAGES },
			{ "apps", Tally.APPS },
		};
		for (String[] of : all) {
			Tally t = new Tally(c);
			int first = put(of[0]),
				last = put(of[0]);
			type(t);
			t.save();
			for (String kind : new String[] { Tally.KEYS, Tally.LANGUAGES, Tally.APPS })
				Assert.assertEquals(of[0] + " " + kind, kind.equals(of[1]) ? 1 : 0, total(kind));
			new Widget().onDeleted(c, new int[] { first });
			Assert.assertEquals("another still shows it", 1, total(of[1]));
			type(t);
			new Widget().onDeleted(c, new int[] { last });
			Assert.assertEquals(0, total(of[1]));
			t.save();
			Assert.assertEquals("what waited to be saved goes too", 0, total(of[1]));
		}
	}

	@Test
	public void aTouchCopiesOrWears() {
		new Widget().onReceive(c, new android.content.Intent(Widgets.COPY).putExtra(Widgets.WITH, "→"));
		android.content.ClipboardManager k = (android.content.ClipboardManager) c.getSystemService(
			Context.CLIPBOARD_SERVICE
		);
		Assert.assertEquals("→", k.getPrimaryClip().getItemAt(0).getText().toString());
		new Widget().onReceive(c, new android.content.Intent(Widgets.THEME).putExtra(Widgets.WITH, "dark"));
		Assert.assertEquals("dark", Palette.theme(Store.prefs(c)));
		new Widget().onReceive(c, new android.content.Intent(Widgets.THEME).putExtra(Widgets.WITH, ""));
		int next = (Arrays.asList(Shared.Widgets.THEMES).indexOf("dark") + 1) % Shared.Widgets.THEMES.length;
		Assert.assertEquals(Shared.Widgets.THEMES[next], Palette.theme(Store.prefs(c)));
		new Widget().onReceive(c, new android.content.Intent(Widgets.LAYOUT).putExtra(Widgets.WITH, "ergopti"));
		Assert.assertEquals("ergopti", Store.layout(c).id);
	}

	@Test
	public void theDayIsOnlyWaitedForWhileAWidgetIsThere() {
		android.app.AlarmManager m = (android.app.AlarmManager) c.getSystemService(Context.ALARM_SERVICE);
		Widgets.tomorrow(c);
		Assert.assertNull(Shadows.shadowOf(m).peekNextScheduledAlarm());
		int id = put("goal");
		org.robolectric.shadows.ShadowAlarmManager.ScheduledAlarm a = Shadows.shadowOf(m).peekNextScheduledAlarm();
		Assert.assertEquals("the phone is not woken", android.app.AlarmManager.RTC, a.type);
		new Widget().onDeleted(c, new int[] { id });
		Assert.assertNull(Shadows.shadowOf(m).peekNextScheduledAlarm());
	}

	// ======= The page of the app =======

	private static void all(View v, List<View> in) {
		in.add(v);
		if (v instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) v).getChildCount(); i++) all(
			((ViewGroup) v).getChildAt(i),
			in
		);
	}

	private static Reglages page() {
		return org.robolectric.Robolectric.buildActivity(
			Reglages.class,
			new android.content.Intent().putExtra(Reglages.PAGE, Reglages.WIDGETS)
		)
			.setup()
			.get();
	}

	@Test
	public void thePageShowsEveryWidgetAndAddsIt() {
		Shadows.shadowOf(AppWidgetManager.getInstance(c)).setRequestPinAppWidgetSupported(true);
		List<View> views = new ArrayList<View>();
		all(page().getWindow().getDecorView(), views);
		Say say = Say.of(c);
		for (String widget : Shared.Widgets.WIDGETS_ID) {
			String name = say.get("name." + widget);
			int pictures = 0,
				adds = 0;
			for (View v : views) {
				String s = "" + v.getContentDescription();
				if (v instanceof android.widget.ImageView && s.startsWith(name)) pictures++;
				if (s.equals(say.get("page.add") + ", " + name)) adds++;
			}
			Assert.assertTrue(widget, pictures > 0);
			Assert.assertEquals(widget, 1, adds);
		}
	}

	@Test
	public void theExampleSaysThatItIsOne() {
		List<View> views = new ArrayList<View>();
		Store.prefs(c).edit().putBoolean(Stats.ON, true).commit();
		all(page().getWindow().getDecorView(), views);
		int said = 0,
			counted = 0;
		for (View v : views)
			if (
				v instanceof android.widget.TextView &&
				("" + ((android.widget.TextView) v).getText()).equals(Say.of(c).get("page.example"))
			) said++;
		for (String widget : Shared.Widgets.WIDGETS_ID) if (Example.has(widget)) counted++;
		Assert.assertEquals("nothing was typed: every number is an example", counted, said);
	}

	@Test
	public void aChoiceIsKeptForTheWidgetsAlreadyThere() {
		int id = put("goal");
		Assert.assertEquals(Shared.Widgets.DEFAULTS_GOAL, Widgets.choice(c, id, "goal").goal);
		Widgets.model(c, Widgets.model(c, "goal").set("goal", "1000"));
		Assert.assertEquals(1000, Widgets.choice(c, id, "goal").goal);
		Assert.assertEquals("a widget added later too", 1000, Widgets.model(c, "goal").goal);
	}

	@Test
	public void aStoredChoiceNobodyKnowsTakesItsDefault() {
		Choice o = Choice.read("{\"widget\":\"goal\",\"goal\":\"7\",\"color\":\"plaid\"}");
		Assert.assertEquals(Shared.Widgets.DEFAULTS_GOAL, o.goal);
		Assert.assertEquals(Shared.Widgets.DEFAULTS_COLOR, o.color);
	}

	// ======= The note =======

	private static org.robolectric.android.controller.ActivityController<Notepad> pad(String what) {
		return org.robolectric.Robolectric.buildActivity(Notepad.class, new android.content.Intent(what)).setup();
	}

	@Test
	public void theNoteIsWrittenOverTheHomeScreen() {
		Widgets.note(c, "lait");
		Notepad a = pad(Notepad.WRITE).get();
		android.app.AlertDialog d = (android.app.AlertDialog) org.robolectric.shadows.ShadowDialog.getLatestDialog();
		List<View> views = new ArrayList<View>();
		all(d.getWindow().getDecorView(), views);
		for (View v : views)
			if (v instanceof android.widget.EditText) {
				Assert.assertEquals("lait", ((android.widget.EditText) v).getText().toString());
				((android.widget.EditText) v).setText(" lait et pain ");
			}
		d.getButton(android.content.DialogInterface.BUTTON_POSITIVE).performClick();
		Shadows.shadowOf(android.os.Looper.getMainLooper()).idle();
		Assert.assertEquals("lait et pain", Widgets.note(c));
		Assert.assertTrue(a.isFinishing());
	}

	@Test
	public void whatIsSaidGoesUnderTheNote() {
		Widgets.note(c, "lait");
		Shadows.shadowOf(c.getPackageManager()).addActivityIfNotPresent(new android.content.ComponentName("x", "x.Y"));
		Notepad a = pad(Notepad.DICTATE).get();
		org.robolectric.shadows.ShadowActivity s = Shadows.shadowOf(a);
		android.content.Intent asked = s.getNextStartedActivityForResult().intent;
		Assert.assertEquals(android.speech.RecognizerIntent.ACTION_RECOGNIZE_SPEECH, asked.getAction());
		s.receiveResult(
			asked,
			android.app.Activity.RESULT_OK,
			new android.content.Intent().putStringArrayListExtra(
				android.speech.RecognizerIntent.EXTRA_RESULTS,
				new ArrayList<String>(Arrays.asList("pain"))
			)
		);
		Assert.assertEquals("lait\npain", Widgets.note(c));
		Assert.assertTrue(a.isFinishing());
	}

	@Test
	public void withoutAVoiceEngineTheNoteStaysAsItIs() {
		Widgets.note(c, "lait");
		Shadows.shadowOf((android.app.Application) c).checkActivities(true);
		Notepad a = pad(Notepad.DICTATE).get();
		Assert.assertEquals(Dictee.NONE, org.robolectric.shadows.ShadowToast.getTextOfLatestToast());
		Assert.assertTrue(a.isFinishing());
		Assert.assertEquals("lait", Widgets.note(c));
	}

	@Test
	public void theListOfKeyboardsLeavesNothingBehind() {
		Notepad a = pad(Notepad.CHOOSE).get();
		a.onWindowFocusChanged(false);
		Assert.assertFalse("the list is in front", a.isFinishing());
		a.onWindowFocusChanged(true);
		a.onWindowFocusChanged(true);
		Assert.assertTrue(a.isFinishing());
		Assert.assertTrue("nobody asked", pad("android.intent.action.MAIN").get().isFinishing());
	}

	// ======= What was kept elsewhere =======

	private static Clips.Clip clip(String text, boolean pinned, boolean sensitive, String name) {
		Clips.Clip k = new Clips.Clip();
		k.text = text;
		k.at = System.currentTimeMillis();
		k.pinned = pinned;
		k.sensitive = sensitive;
		k.name = name;
		return k;
	}

	@Test
	public void onlyThePinnedClipsAreShownAndNoneThatIsSensitive() throws Exception {
		Choice o = new Choice("clips");
		Assert.assertEquals("state.no_clips", Widgets.shows(c, o, Say.of(c), busy()).getString("told"));
		Clips all = new Clips(c, null);
		all.all.addAll(
			Arrays.asList(
				clip("12 rue Haute", true, false, "Bureau"),
				clip("password", true, true, ""),
				clip("passing", false, false, "")
			)
		);
		all.save();
		java.util.concurrent.FutureTask<Void> written = new java.util.concurrent.FutureTask<Void>(
			new Runnable() {
				public void run() {}
			},
			null
		);
		Clips.later(written);
		written.get();
		JSONObject d = Widgets.shows(c, o, Say.of(c), busy());
		Assert.assertEquals("[\"Bureau\"]", d.getJSONArray(Items.LABELS).toString());
		Assert.assertEquals("[\"12 rue Haute\"]", d.getJSONArray(Items.ACTS).toString());
		Files.write(Clips.file(c).toPath(), "{broken".getBytes(StandardCharsets.UTF_8));
		Assert.assertEquals(
			"an unreadable file",
			"state.no_clips",
			Widgets.shows(c, o, Say.of(c), busy()).getString("told")
		);
	}

	@Test
	public void theLearnedWordsAreThoseOfTheFile() throws Exception {
		Choice o = new Choice("learned");
		String none = Widgets.shows(c, o, Say.of(c), busy()).getString("about");
		Assert.assertTrue(none, none.startsWith("0 "));
		Learned l = Learned.reading(c).get();
		l.add("ergopti", 3);
		l.add("bépo", 3);
		l.save();
		String two = Widgets.shows(c, o, Say.of(c), busy()).getString("about");
		Assert.assertTrue(two, two.startsWith("2 "));
	}

	@Test
	public void eachTipOpensThePageItSpeaksOf() throws Exception {
		Choice o = new Choice("tip");
		Figures f = busy();
		Set<Integer> pages = new HashSet<Integer>();
		for (int day = 0; day < Shared.Widgets.TIPS_ID.length; day++) {
			JSONObject d = Items.of(c, o, Say.of(c), Figures.of(c, now + day * 86400000L));
			int at = Arrays.asList(Shared.Widgets.TIPS_ID).indexOf(d.getString("id"));
			Assert.assertTrue(d.toString(), at >= 0);
			pages.add(at);
		}
		Assert.assertEquals("every tip has its day", Shared.Widgets.TIPS_ID.length, pages.size());
		for (String size : new String[] { "2x2", "4x2" }) {
			int[] place = Widgets.place(size);
			View v = Widgets.views(c, o, f, place[0], place[1], 1).apply(c, new FrameLayout(c));
			v.performClick();
			android.content.Intent i = Shadows.shadowOf((android.app.Application) c).getNextStartedActivity();
			Assert.assertEquals(size, Reglages.class.getName(), i.getComponent().getClassName());
			Assert.assertNotEquals(size, Reglages.STATS, i.getIntExtra(Reglages.PAGE, -1));
		}
	}

	@Test
	public void theWeekBeginsAsTheCountryOfTheTextsSays() {
		String[][] all = {
			{ "fr-rFR", "1" },
			{ "en-rUS", "7" },
			{ "ar-rEG", "6" },
		};
		for (String[] of : all) {
			RuntimeEnvironment.setQualifiers(of[0]);
			Assert.assertEquals(of[0], Integer.parseInt(of[1]), Figures.of(c, now).weekStart);
		}
	}

	/** Android 8: no list of sizes, no word of Android on a copy, and a picture for each way the phone is held. */
	@Test
	@Config(sdk = 26)
	public void theOldestAndroidShowsThemToo() throws Exception {
		int id = put("symbols");
		android.os.Bundle b = new android.os.Bundle();
		b.putInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 160);
		b.putInt(AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH, 330);
		b.putInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 74);
		b.putInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, 160);
		AppWidgetManager m = AppWidgetManager.getInstance(c);
		m.updateAppWidgetOptions(id, b);
		new Widget().onReceive(c, new android.content.Intent(android.content.Intent.ACTION_LOCALE_CHANGED));
		Assert.assertTrue(cells(Shadows.shadowOf(m).getViewFor(id)) > 0);
		new Widget().onReceive(c, new android.content.Intent(Widgets.COPY).putExtra(Widgets.WITH, "→"));
		Assert.assertEquals(Say.of(c).get("state.copied"), org.robolectric.shadows.ShadowToast.getTextOfLatestToast());
	}

	@Test
	public void theLauncherAsksForTheChoices() {
		Notepad a = org.robolectric.Robolectric.buildActivity(
			Notepad.class,
			new android.content.Intent(AppWidgetManager.ACTION_APPWIDGET_CONFIGURE).putExtra(
				AppWidgetManager.EXTRA_APPWIDGET_ID,
				7
			)
		)
			.setup()
			.get();
		org.robolectric.shadows.ShadowActivity s = Shadows.shadowOf(a);
		Assert.assertEquals("else the launcher takes the widget away", android.app.Activity.RESULT_OK, s.getResultCode());
		Assert.assertEquals(7, s.getResultIntent().getIntExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, 0));
		Assert.assertEquals(Reglages.WIDGETS, s.getNextStartedActivity().getIntExtra(Reglages.PAGE, 0));
	}
}
