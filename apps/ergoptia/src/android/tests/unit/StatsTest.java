package keyboard;

import android.content.SharedPreferences;
import android.text.InputType;
import android.view.View;
import android.view.ViewGroup;
import android.view.inputmethod.EditorInfo;
import android.widget.TextView;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.time.LocalDate;
import java.time.ZoneId;
import java.util.ArrayList;
import java.util.List;
import org.json.JSONArray;
import org.json.JSONObject;
import org.junit.Assert;
import org.junit.Before;
import org.junit.Test;
import org.robolectric.Robolectric;
import org.robolectric.RuntimeEnvironment;
import org.robolectric.shadows.ShadowLooper;

/** The typing statistics: the figures of the computers, never in a private field, and nothing of the text. */
public class StatsTest extends Bench {

	private static final long NOON = LocalDate.of(2026, 12, 29)
		.atTime(12, 0)
		.atZone(ZoneId.systemDefault())
		.toInstant()
		.toEpochMilli();
	private static final int DAY_MS = 24 * 60 * 60 * 1000;

	private Stats stats;

	@Before
	public void empty() {
		Stats.restart();
		Stats.forget(RuntimeEnvironment.getApplication());
		stats = counter();
	}

	private static Stats counter() {
		Stats s = new Stats(RuntimeEnvironment.getApplication());
		s.field(true);
		return s;
	}

	private static Stats.Day sum(int days, long now) {
		return Stats.sum(RuntimeEnvironment.getApplication(), days, now);
	}

	private static JSONObject json(Path file) throws Exception {
		return new JSONObject(new String(Files.readAllBytes(file), "UTF-8"));
	}

	private static Path corpus(String name) {
		return Paths.get(System.getProperty("ergopti.corpus"), "keystats", name);
	}

	// ----- The definitions of the computers -----

	@Test
	public void aWordIsThatOfTheComputers() throws Exception {
		JSONObject all = json(corpus("wpm_vectors.json"));
		Assert.assertEquals(all.getDouble("chars_per_word"), Stats.WORD, 0);
		JSONArray l = all.getJSONArray("vectors");
		Assert.assertTrue(l.length() > 0);
		for (int i = 0; i < l.length(); i++) {
			JSONObject v = l.getJSONObject(i);
			double word = v.optDouble("chars_per_word", Stats.WORD);
			Assert.assertEquals(
				v.getString("id"),
				v.getDouble("wpm"),
				Stats.speed(v.getInt("chars"), v.getDouble("ms"), word),
				.001
			);
		}
	}

	/** The numbers of a day, for the keys the computers replay: only typing, whose totals the case tells. */
	@Test
	public void aDayIsThatOfTheComputers() throws Exception {
		JSONArray all = json(corpus("aggregation_vectors.json")).getJSONArray("vectors");
		int replayed = 0;
		for (int i = 0; i < all.length(); i++) {
			JSONObject v = all.getJSONObject(i),
				expected = v.getJSONObject("expected"),
				days = expected.optJSONObject("app_day");
			JSONObject totals = days == null ? new JSONObject() : days.getJSONObject(days.keys().next());
			List<JSONObject> keys = new ArrayList<JSONObject>();
			boolean typing = totals.length() > 0 || expected.has("errors_bs_total");
			JSONArray batches = v.getJSONArray("events");
			for (int b = 0; b < batches.length(); b++) {
				typing &= batches.getJSONObject(b).getString("type").equals("typing");
				JSONArray events = batches.getJSONObject(b).optJSONArray("events");
				for (int k = 0; events != null && k < events.length(); k++) keys.add(events.getJSONObject(k));
			}
			if (!typing) continue;
			empty();
			long now = NOON,
				first = -1;
			for (JSONObject key : keys) {
				boolean erased = key.getString("char").equals("[BS]");
				if (key.getJSONObject("meta").optBoolean("s")) {
					stats.wrote(erased ? 0 : 1, erased ? 1 : 0, Stats.CORRECTION, now);
					continue;
				}
				now += key.getLong("delay");
				// The first delay of a case is that from a key before it, which a new counter has not heard.
				if (first < 0) first = key.getLong("delay");
				stats.key(erased, now);
			}
			String id = v.getString("id");
			Stats.Day d = sum(1, now);
			if (totals.has("chars")) Assert.assertEquals(id, totals.getInt("chars"), d.keys);
			if (totals.has("time_ms")) Assert.assertEquals(id, totals.getLong("time_ms") - Math.max(0, first), d.time);
			int produced = totals.optInt("hs_chars") + totals.optInt("llm_chars");
			if (produced > 0) Assert.assertEquals(id, produced, d.produced);
			if (totals.has("hs_input_chars")) Assert.assertEquals(id, totals.getInt("hs_input_chars"), d.replaced);
			if (expected.has("errors_bs_total")) Assert.assertEquals(id, expected.getInt("errors_bs_total"), d.errors);
			replayed++;
		}
		Assert.assertTrue("" + replayed, replayed > 6);
	}

	@Test
	public void theSpeedOfTheMomentIsThatOfTheComputers() throws Exception {
		JSONArray all = json(
			Paths.get(
				System.getProperty("ergopti.packages"),
				"services/metrics/tests/common/unit/live_wpm_produced_text_vectors.json"
			)
		).getJSONArray("cases");
		Assert.assertTrue(all.length() > 0);
		for (int i = 0; i < all.length(); i++) {
			JSONObject v = all.getJSONObject(i);
			empty();
			JSONArray steps = v.getJSONArray("steps");
			for (int s = 0; s < steps.length(); s++) {
				JSONObject step = steps.getJSONObject(s);
				long at = NOON + step.getLong("at");
				for (int n = step.optInt("typed"); n > 0; n--) stats.key(false, at);
				if (step.has("produced")) stats.wrote(step.getInt("produced"), step.getInt("deletes"), Stats.CORRECTION, at);
			}
			Assert.assertEquals(v.getString("id"), v.getInt("wpm"), stats.speed(NOON + v.getLong("read_at")));
		}
	}

	@Test
	public void theSpeedOfTheMomentForgetsWhatIsOld() {
		// A long burst, more than the arrays hold at first: 10 keys each second are 120 words per minute.
		long now = NOON;
		for (int i = 0; i < 400; i++) stats.key(false, (now += 100));
		Assert.assertEquals(121, stats.speed(now), 1);
		Assert.assertEquals(0, stats.speed(now + Shared.Statistics.TIMINGS_IDLE + 1));
		stats.key(false, now + DAY_MS);
		Assert.assertEquals("one character is no speed", 0, stats.speed(now + DAY_MS));
	}

	// ----- The days -----

	@Test
	public void aPauseAndAClockSetBackAddNoTime() {
		stats.key(false, NOON);
		stats.key(false, NOON + 300);
		stats.key(false, NOON + 300 + Shared.Statistics.TIMINGS_PAUSE + 1);
		stats.key(true, NOON - 5000);
		stats.key(false, NOON - 4900);
		Stats.Day d = sum(1, NOON);
		Assert.assertEquals(400, d.time);
		Assert.assertEquals(5, d.keys);
		Assert.assertEquals(1, d.errors);
	}

	@Test
	public void eachDayHasItsOwnNumbersAndTheOldOnesGo() {
		int longest = Shared.Statistics.PERIODS_DAYS[Shared.Statistics.PERIODS_DAYS.length - 1];
		stats.key(false, NOON - (long) longest * DAY_MS);
		stats.key(false, NOON - DAY_MS);
		stats.key(false, NOON);
		stats.key(false, NOON + 100);
		stats.save();
		Assert.assertEquals(2, sum(1, NOON).keys);
		Assert.assertEquals(3, sum(7, NOON).keys);
		SharedPreferences file = RuntimeEnvironment.getApplication().getSharedPreferences(Stats.FILE, 0);
		Assert.assertEquals(3, file.getAll().size());
		Stats.restart();
		Assert.assertEquals("read from the file again", 3, sum(longest, NOON).keys);
		Assert.assertEquals("the oldest is erased", 2, file.getAll().size());
	}

	@Test
	public void theFileHoldsNumbersAndDatesOnly() {
		stats.key(false, NOON);
		stats.wrote(12, 3, Stats.HOTSTRING, NOON);
		stats.save();
		for (java.util.Map.Entry<String, ?> e : RuntimeEnvironment.getApplication()
			.getSharedPreferences(Stats.FILE, 0)
			.getAll()
			.entrySet()) {
			Assert.assertTrue(e.getKey(), e.getKey().matches("\\d{4}-\\d\\d-\\d\\d"));
			Assert.assertTrue("" + e.getValue(), ("" + e.getValue()).matches("\\d+(,\\d+){7}"));
		}
	}

	@Test
	public void whatTheKeyboardWroteCountsForWhoWroteIt() {
		stats.key(false, NOON);
		stats.wrote(12, 3, Stats.HOTSTRING, NOON);
		stats.wrote(5, 0, Stats.COMPLETION, NOON);
		stats.save();
		Stats.Day hour = Stats.hours(RuntimeEnvironment.getApplication(), NOON).lastEntry().getValue()[12];
		for (Stats.Day d : new Stats.Day[] { sum(1, NOON), hour }) {
			Assert.assertEquals(9, d.saved[Stats.HOTSTRING]);
			Assert.assertEquals(5, d.saved[Stats.COMPLETION]);
			Assert.assertEquals(0, d.saved[Stats.CORRECTION]);
			Assert.assertEquals("the parts make the whole", d.gain(), 14);
		}
	}

	@Test
	public void aDayOfAnEarlierVersionKeepsItsNumbers() {
		Stats.Day d = Stats.Day.read("100,4,60000,20,5");
		Assert.assertEquals(100, d.keys);
		Assert.assertEquals("100,4,60000,20,5,0,0,0", d.write());
	}

	@Test
	public void erasedWhileTheKeyboardIsOpen() {
		stats.key(false, NOON);
		stats.save();
		stats.key(false, NOON + 100);
		Stats.forget(RuntimeEnvironment.getApplication());
		stats.save();
		Assert.assertTrue(RuntimeEnvironment.getApplication().getSharedPreferences(Stats.FILE, 0).getAll().isEmpty());
		stats.key(false, NOON + 200);
		Assert.assertEquals(1, sum(1, NOON).keys);
	}

	// ----- On the keyboard -----

	private void open(boolean bar) throws Exception {
		RuntimeEnvironment.setQualifiers("+w390dp-h860dp-night-480dpi");
		Store.prefs(RuntimeEnvironment.getApplication())
			.edit()
			.putBoolean(Stats.ON, true)
			.putBoolean(Stats.BAR, bar)
			.putBoolean("caps", false)
			.putString(Clavier.CORRECT, "off")
			.commit();
		start(1170);
		ready();
		enter(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_MULTI_LINE, 0);
		Stats.forget(k);
	}

	private void enter(int type, int options) {
		k.onFinishInputView(true);
		k.onFinishInput();
		k.f.e.clear();
		k.i.inputType = type;
		k.i.imeOptions = options;
		k.onStartInput(k.i, false);
		k.onStartInputView(k.i, false);
	}

	private void keys(String text) {
		for (int i = 0; i < text.length(); i++) {
			k.value(text.substring(i, i + 1));
			ShadowLooper.idleMainLooper(100, java.util.concurrent.TimeUnit.MILLISECONDS);
		}
	}

	private Stats.Day today() {
		return Stats.sum(k, 1, k.now());
	}

	/** Whatever the keyboard writes by itself: keys + produced − replaced is what stands on the page. */
	private void balanced(int erased) {
		Stats.Day d = today();
		Assert.assertEquals(k.f.e.toString(), k.f.e.length() + erased, d.keys - d.errors + d.produced - d.replaced);
	}

	@Test
	public void keysErrorsAndLines() throws Exception {
		open(false);
		keys("bon");
		k.back();
		keys("n");
		k.enter();
		Stats.Day d = today();
		Assert.assertEquals(6, d.keys);
		Assert.assertEquals(1, d.errors);
		Assert.assertEquals(0, d.produced);
		Assert.assertEquals("bon\n", k.f.e.toString());
		k.word();
		k.tab();
		Assert.assertEquals(8, today().keys);
		Assert.assertEquals(2, today().errors);
	}

	@Test
	public void aHotstringCountsItsText() throws Exception {
		open(false);
		keys("a");
		k.value(Hotstrings.MAGIC);
		Stats.Day d = today();
		Assert.assertEquals(2, d.keys);
		Assert.assertTrue(d.produced > 0);
		Assert.assertTrue(k.f.e.length() > 2);
		balanced(0);
		Assert.assertEquals("a hotstring wrote it", d.gain(), d.saved[Stats.HOTSTRING]);
		int before = d.produced;
		k.back();
		Assert.assertEquals("what comes back is no typing", before, today().produced);
		Assert.assertEquals(1, today().errors);
	}

	/** Puts a widget on the home screen, as its receiver would. */
	private void widget(String id) {
		android.appwidget.AppWidgetManager m = android.appwidget.AppWidgetManager.getInstance(k);
		try {
			org.robolectric.Shadows.shadowOf(m).createWidget(
				Class.forName("keyboard.widgets." + id).asSubclass(Widget.class),
				R.layout.widget
			);
		} catch (ClassNotFoundException e) {
			throw new AssertionError(e);
		}
	}

	@Test
	public void theKeysAndTheLanguagesAreCountedForTheWidgetsThatShowThem() throws Exception {
		open(false);
		keys("ete");
		k.onFinishInputView(true);
		Assert.assertTrue("no widget asks", Tally.read(k, Tally.KEYS, Store.layout(k).id).isEmpty());
		widget("keys_heat");
		widget("languages");
		k.onStartInputView(k.i, false);
		keys("ete");
		k.onFinishInputView(true);
		java.util.Map<String, Integer> of = Tally.read(k, Tally.KEYS, Store.layout(k).id);
		Assert.assertEquals(Integer.valueOf(2), of.get(Store.layout(k).code("e")));
		Assert.assertEquals(Integer.valueOf(1), of.get(Store.layout(k).code("t")));
		int languages = 0;
		for (int n : Tally.read(k, Tally.LANGUAGES, "").values()) languages += n;
		Assert.assertEquals(3, languages);
		Assert.assertTrue("no widget shows the applications", Tally.read(k, Tally.APPS, "").isEmpty());
		k.onStartInputView(k.i, false);
		// A text no key writes counts for its language only.
		k.value("ete");
		k.onFinishInputView(true);
		Assert.assertEquals(of, Tally.read(k, Tally.KEYS, Store.layout(k).id));
		k.onStartInputView(k.i, false);
		enter(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD, 0);
		keys("ete");
		k.onFinishInputView(true);
		Assert.assertEquals("never in a password", of, Tally.read(k, Tally.KEYS, Store.layout(k).id));
	}

	@Test
	public void theWidgetOfTheApplicationsCountsNothingElse() throws Exception {
		open(false);
		widget("apps");
		k.i.packageName = "org.example.mail";
		enter(InputType.TYPE_CLASS_TEXT, 0);
		keys("ete");
		k.onFinishInputView(true);
		java.util.Map<String, Integer> apps = Tally.read(k, Tally.APPS, "");
		Assert.assertEquals(java.util.Collections.singletonMap("org.example.mail", 3), apps);
		Assert.assertTrue(Tally.read(k, Tally.LANGUAGES, "").isEmpty());
		Assert.assertTrue(Tally.read(k, Tally.KEYS, Store.layout(k).id).isEmpty());
	}

	@Test
	public void theLanguageCountedIsThatOfTheSentence() throws Exception {
		open(false);
		widget("languages");
		k.onStartInputView(k.i, false);
		k.f.e.append("I think they ");
		keys("were");
		k.onFinishInputView(true);
		java.util.Map<String, Integer> of = Tally.read(k, Tally.LANGUAGES, "");
		Assert.assertEquals(of.toString(), Integer.valueOf(4), of.get("en"));
	}

	@Test
	public void aWidgetIsDrawnAgainOnceTheKeyboardIsClosed() throws Exception {
		open(false);
		widget("words");
		android.appwidget.AppWidgetManager m = android.appwidget.AppWidgetManager.getInstance(k);
		int id = Widgets.live(k).keySet().iterator().next();
		String before = "" + org.robolectric.Shadows.shadowOf(m).getViewFor(id).getContentDescription();
		keys("un deux trois ");
		k.onFinishInputView(true);
		ShadowLooper.idleMainLooper();
		String after = "" + org.robolectric.Shadows.shadowOf(m).getViewFor(id).getContentDescription();
		Assert.assertNotEquals(before, after);
		Assert.assertTrue(after, after.contains("3"));
	}

	@Test
	public void aSuggestionCountsAndACopyDoesNot() throws Exception {
		open(false);
		keys("bonjo");
		Tip word = null;
		for (Tip t : v.tips) if (t.label.equals("bonjour")) word = t;
		Assert.assertNotNull("" + v.tips, word);
		k.takes(word);
		Assert.assertEquals(5, today().keys);
		balanced(0);
		Assert.assertEquals("a suggestion wrote it", today().gain(), today().saved[Stats.COMPLETION]);
		Assert.assertTrue(today().gain() > 0);
		int produced = today().produced;
		k.paste("copied");
		k.instead(0, "copied");
		Assert.assertEquals(produced, today().produced);
		Assert.assertEquals(5, today().keys);
	}

	@Test
	public void aDeadKeyWaitsForItsLetter() throws Exception {
		open(false);
		String dead = ((Layout) g("layout")).dead.keySet().iterator().next();
		// The mark is a sign that no key writes.
		k.value("\u0001" + dead);
		Assert.assertEquals(0, today().keys);
		k.value("e");
		Assert.assertEquals(1, today().keys);
		balanced(0);
	}

	@Test
	public void neverInAPasswordNorAPrivateField() throws Exception {
		open(true);
		keys("ab");
		int text = InputType.TYPE_CLASS_TEXT;
		int[][] fields = {
			{ text | InputType.TYPE_TEXT_VARIATION_PASSWORD, 0 },
			{ text | InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD, 0 },
			{ text | InputType.TYPE_TEXT_VARIATION_WEB_PASSWORD, 0 },
			{ InputType.TYPE_CLASS_NUMBER | InputType.TYPE_NUMBER_VARIATION_PASSWORD, 0 },
			{ text, EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING },
		};
		for (int[] f : fields) {
			enter(f[0], f[1]);
			keys("12");
			k.back();
			k.enter();
			Assert.assertEquals(2, today().keys);
			Assert.assertEquals(0, today().errors);
			Assert.assertEquals("no speed there", KeyboardView.NO_SPEED, g("speed"));
		}
		long time = today().time;
		enter(text, 0);
		keys("c");
		Assert.assertEquals(3, today().keys);
		Assert.assertEquals("nor the time spent there", time, today().time);
	}

	@Test
	public void onAtFirstAndOffFromTheSettings() throws Exception {
		open(false);
		Store.prefs(k).edit().remove(Stats.ON).commit();
		ShadowLooper.idleMainLooper();
		keys("ab");
		Assert.assertEquals(2, today().keys);
		Assert.assertEquals("the bar waits to be asked", KeyboardView.NO_SPEED, g("speed"));
		Store.prefs(k).edit().putBoolean(Stats.ON, false).commit();
		ShadowLooper.idleMainLooper();
		keys("ab");
		Assert.assertEquals(2, today().keys);
	}

	@Test
	public void theBarShowsTheSpeedUntilTheKeysStop() throws Exception {
		open(true);
		lay();
		shot(fr, "speed_none");
		android.graphics.RectF box = new android.graphics.RectF((android.graphics.RectF) g("speedBox"));
		Assert.assertFalse(box.isEmpty());
		keys("bonjour a tous");
		int speed = (Integer) g("speed");
		Assert.assertTrue("" + speed, speed > 60);
		shot(fr, "speed");
		Assert.assertEquals("it never moves", box, g("speedBox"));
		for (android.graphics.RectF r : (List<android.graphics.RectF>) g("tipBoxes"))
			Assert.assertFalse(android.graphics.RectF.intersects(r, box));
		String read = "";
		for (int i = 0; ; i++) {
			android.view.accessibility.AccessibilityNodeInfo n = v
				.getAccessibilityNodeProvider()
				.createAccessibilityNodeInfo(i);
			if (n == null) break;
			if (n.isClickable()) continue;
			read += n.getContentDescription();
			Assert.assertFalse(
				v
					.getAccessibilityNodeProvider()
					.performAction(i, android.view.accessibility.AccessibilityNodeInfo.ACTION_CLICK, null)
			);
		}
		Assert.assertEquals(speed + " mots par minute", read);
		ShadowLooper.idleMainLooper(Shared.Statistics.TIMINGS_IDLE + 200, java.util.concurrent.TimeUnit.MILLISECONDS);
		Assert.assertEquals(0, g("speed"));
		Store.prefs(k).edit().putBoolean(Stats.BAR, false).commit();
		ShadowLooper.idleMainLooper();
		keys("a");
		shot(fr, "speed_off");
		Assert.assertTrue(((android.graphics.RectF) g("speedBox")).isEmpty());
	}

	@Test
	public void keptWhenTheKeyboardCloses() throws Exception {
		open(false);
		keys("abc");
		k.onFinishInputView(true);
		Stats.restart();
		Assert.assertEquals(3, today().keys);
	}

	/** With a physical keyboard alone, the view that saves them may never open. */
	@Test
	public void keptWhenAPhysicalKeyboardLeavesTheField() throws Exception {
		open(false);
		k.struck("a");
		Assert.assertFalse("the application erases by itself", k.erased());
		Assert.assertFalse("and writes its line", k.entered());
		k.onFinishInput();
		Stats.restart();
		Assert.assertEquals(3, today().keys);
		Assert.assertEquals(1, today().errors);
		k.erased();
		Assert.assertEquals("no field, no count", 3, today().keys);
	}

	// ----- The page -----

	private static void read(View v, StringBuilder to) {
		if (v instanceof TextView) to.append(((TextView) v).getText()).append('\n');
		if (v instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) v).getChildCount(); i++) read(
			((ViewGroup) v).getChildAt(i),
			to
		);
	}

	private static View find(View v, String text) {
		if (v instanceof TextView && text.contentEquals(((TextView) v).getText())) return v;
		if (v instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) v).getChildCount(); i++) {
			View found = find(((ViewGroup) v).getChildAt(i), text);
			if (found != null) return found;
		}
		return null;
	}

	@Test
	public void thePageShowsThemAndErasesThem() {
		long now = System.currentTimeMillis();
		for (int i = 0; i < 1234; i++) stats.key(i % 10 == 0, now);
		Reglages a = Robolectric.buildActivity(
			Reglages.class,
			new android.content.Intent().putExtra(Reglages.PAGE, Reglages.STATS)
		)
			.setup()
			.get();
		View page = a.findViewById(android.R.id.content);
		StringBuilder b = new StringBuilder();
		read(page, b);
		for (String name : Shared.Statistics.PERIODS_NAME) Assert.assertTrue(name, b.indexOf(name) >= 0);
		for (String how : Shared.Statistics.FIGURES_HOW) Assert.assertTrue(how, b.indexOf(how) >= 0);
		Assert.assertTrue("" + b, b.indexOf("1\u202f234\n") >= 0);
		Assert.assertTrue("" + b, b.indexOf("124 (10 %)\n") >= 0);
		find(page, "Effacer les statistiques").performClick();
		b.setLength(0);
		read(a.findViewById(android.R.id.content), b);
		Assert.assertTrue("" + b, b.indexOf("1\u202f234") < 0 && b.indexOf("0 (0 %)") >= 0);
	}

	@Test
	public void theFiguresAsTheyAreRead() {
		Stats.Day d = new Stats.Day();
		List<String> names = java.util.Arrays.asList(Shared.Statistics.FIGURES_ID);
		int time = names.indexOf("time"),
			speed = names.indexOf("speed");
		Assert.assertEquals("0 min", StatsPage.value(d, time));
		Assert.assertEquals("0 mots par minute", StatsPage.value(d, speed));
		d.time = 59999;
		Assert.assertEquals("< 1 min", StatsPage.value(d, time));
		d.time = 5 * 60000;
		d.keys = 1000;
		d.produced = 60;
		d.replaced = 10;
		Assert.assertEquals("5 min", StatsPage.value(d, time));
		Assert.assertEquals("42 mots par minute", StatsPage.value(d, speed));
		d.time = 65 * 60000;
		Assert.assertEquals("1 h 5 min", StatsPage.value(d, time));
	}
}
