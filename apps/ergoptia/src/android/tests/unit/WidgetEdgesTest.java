package keyboard;

import android.appwidget.AppWidgetManager;
import android.content.Intent;
import android.content.SharedPreferences;
import android.graphics.drawable.BitmapDrawable;
import android.os.Bundle;
import android.util.SizeF;
import android.view.View;
import android.view.ViewGroup;
import android.widget.FrameLayout;
import android.widget.ImageView;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.*;
import org.json.*;
import org.junit.*;
import org.robolectric.RuntimeEnvironment;
import org.robolectric.Shadows;
import org.robolectric.annotation.Config;
import org.robolectric.util.ReflectionHelpers;

/** The widgets at their limits: a day that is missing, a file that is wrong, a layout with few keys, no room. */
public class WidgetEdgesTest extends WidgetBench {

	private static final String TODAY = "2026-12-15",
		DAY_BEFORE = "2026-12-14";
	/** A day of typing: keys, erased, time, produced, replaced, then what each kind of help saved. */
	private static final String TYPED = "[1000,20,300000,50,10,20,10,10]";

	/** What the phone has at noon, from days and hours of the shape of the shared cases. */
	private Figures at(String days, String hours) throws Exception {
		return store(
			new JSONObject()
				.put("now", TODAY + "T12:00")
				.put("layout", "ergopti")
				.put("days", new JSONObject(days))
				.put("hours", new JSONObject(hours))
		);
	}

	private Figures typed(String date) throws Exception {
		return at("{\"" + date + "\":" + TYPED + "}", "{}");
	}

	private String state(Figures f, String widget) throws Exception {
		return f.of(widget, new Choice(widget)).getString(Figures.STATE);
	}

	private Faces.Shown draw(Choice o, JSONObject d, String size) throws Exception {
		int[] place = Widgets.place(size);
		d.put(Faces.WEEK_START, 1).put("day", Figures.number(TODAY));
		Faces.Shown s = Faces.draw(c, Say.of(c), o, d, Widgets.tones(c, o), place[0], place[1], 1, 1);
		Assert.assertEquals(o.widget, size, s.size);
		Assert.assertTrue(o.widget + " " + size + " is blank", colors(s.picture) > 4);
		return s;
	}

	private static String[] sizes(String widget) {
		return Shared.Widgets.WIDGETS_SIZES[Widgets.index(widget)];
	}

	private static Choice widget(String id) {
		return new Choice(id);
	}

	private interface Fails {
		void run() throws Exception;
	}

	private static void refuses(String what, Fails it) throws Exception {
		try {
			it.run();
		} catch (IllegalArgumentException e) {
			Assert.assertTrue(e.getMessage(), e.getMessage().contains(what));
			return;
		}
		Assert.fail(what + " is taken");
	}

	// ======= A name nobody knows =======

	@Test
	public void anUnknownNameStopsAtOnce() throws Exception {
		final Figures f = typed(TODAY);
		final Choice o = widget("number");
		o.metric = "plaid";
		refuses(
			"plaid",
			new Fails() {
				public void run() {
					f.of("number", o);
				}
			}
		);
		refuses(
			"plaid",
			new Fails() {
				public void run() {
					f.of("plaid", o);
				}
			}
		);
		refuses(
			"plaid",
			new Fails() {
				public void run() {
					Widgets.index("plaid");
				}
			}
		);
		refuses(
			"plaid",
			new Fails() {
				public void run() {
					Items.icon("plaid");
				}
			}
		);
		refuses(
			"plaid",
			new Fails() {
				public void run() {
					Items.of(c, widget("plaid"), Say.of(c), f);
				}
			}
		);
		refuses(
			"plaid",
			new Fails() {
				public void run() {
					Say.of(c).get("plaid");
				}
			}
		);
		refuses(
			"plaid",
			new Fails() {
				public void run() {
					Choice.values("plaid");
				}
			}
		);
		refuses(
			"plaid",
			new Fails() {
				public void run() {
					o.get("plaid");
				}
			}
		);
		refuses(
			"plaid",
			new Fails() {
				public void run() {
					o.set("color", "plaid");
				}
			}
		);
		refuses(
			"broken",
			new Fails() {
				public void run() {
					Choice.read("{broken");
				}
			}
		);
		refuses(
			"plaid",
			new Fails() {
				public void run() {
					Widgets.shortcut(c, "plaid");
				}
			}
		);
		refuses(
			"plaid",
			new Fails() {
				public void run() {
					Widgets.tried("plaid");
				}
			}
		);
		refuses(
			"each",
			new Fails() {
				public void run() {
					Widgets.opens(c, widget("shortcuts"), new JSONObject());
				}
			}
		);
	}

	// ======= Numbers =======

	/** The clock went back, or the file holds more than a year: neither day is one of the last. */
	@Test
	public void aDayOutsideTheYearIsLeftOut() {
		Figures f = new Figures();
		f.today = Figures.number(TODAY);
		Stats.Day d = new Stats.Day();
		for (String date : new String[] { "2026-12-16", "2024-12-15", TODAY }) {
			f.day(date, d);
			f.hours(date, new Stats.Day[Figures.HOURS]);
		}
		int days = 0,
			hours = 0;
		for (Stats.Day one : f.days) if (one != null) days++;
		for (Stats.Day[] one : f.hours) if (one != null) hours++;
		Assert.assertEquals(1, days);
		Assert.assertEquals(1, hours);
		Assert.assertSame(d, f.days[0]);
	}

	@Test
	public void aWholeYearInARowIsAsLongAsItGoes() throws Exception {
		JSONObject days = new JSONObject();
		int today = Figures.number(TODAY);
		for (int i = 0; i < 365; i++) days.put(Figures.date(today - i), new JSONArray(TYPED));
		JSONObject d = at(days.toString(), "{}").of("streak", widget("streak"));
		Assert.assertEquals(365, d.getInt("days"));
		Assert.assertEquals(365, d.getInt("record"));
	}

	@Test
	public void withoutTypingInItsTimeAWidgetIsEmpty() throws Exception {
		Figures old = typed("2026-09-01");
		for (String widget : new String[] { "accuracy", "saved", "compare", "weekdays", "speed_day" })
			Assert.assertEquals(widget, Figures.EMPTY, state(old, widget));
		Assert.assertEquals("nothing the week before", Figures.EMPTY, state(typed(TODAY), "compare"));
		Assert.assertEquals("nothing this week", Figures.EMPTY, state(typed("2026-12-05"), "compare"));
		Assert.assertEquals(
			"a text that came without a key",
			Figures.EMPTY,
			state(at("{\"" + TODAY + "\":[0,0,0,40,0,0,0,40]}", "{}"), "goal")
		);
	}

	@Test
	public void nothingIsComparedWithNothing() throws Exception {
		String quick = "[10,0,0,0,0,0,0,0]",
			erased = "[10,5,60000,0,0,0,0,0]";
		JSONObject d = at("{\"" + TODAY + "\":" + quick + ",\"2026-12-05\":" + erased + "}", "{}").of(
			"compare",
			widget("compare")
		);
		Assert.assertTrue("no time, no speed", d.getJSONArray("speed").isNull(0));
		Assert.assertTrue(d.getJSONArray("speed").isNull(2));
		Assert.assertEquals("every word was erased", 0, d.getJSONArray("words").getInt(1));
		Assert.assertTrue(d.getJSONArray("words").isNull(2));
		Faces.Shown s = draw(widget("compare"), d, "4x2");
		Assert.assertTrue(s.spoken, s.spoken.contains("–"));
	}

	@Test
	public void theHoursNeedASpeedAndADay() throws Exception {
		String hours = "{\"" + TODAY + "\":{\"8\":[0,0,600000,0,0,0,0,0],\"9\":[500,5,120000,0,0,0,0,0]}}";
		JSONObject d = at("{\"" + TODAY + "\":" + TYPED + "}", hours).of("speed_day", widget("speed_day"));
		Assert.assertEquals("an hour without a key has no speed", 9, d.getInt("from"));
		Assert.assertEquals(1, d.getJSONArray("series").length());
		Faces.Shown one = draw(widget("speed_day"), d, "4x2");
		Assert.assertTrue(one.spoken, one.spoken.contains(Say.of(c).hour(9)));
		Assert.assertEquals(
			"the hours of a day whose total was lost",
			Figures.EMPTY,
			state(at("{\"" + DAY_BEFORE + "\":" + TYPED + "}", hours), "speed_day")
		);
	}

	@Test
	public void theDayOfLastYearIsNotInTheSameMonthOfThisOne() throws Exception {
		Choice o = widget("speed_trend").set("period", "365");
		JSONObject d = at("{\"" + TODAY + "\":" + TYPED + ",\"2025-12-16\":" + TYPED + "}", "{}").of("speed_trend", o);
		JSONArray months = d.getJSONArray("series");
		Assert.assertEquals(12, months.length());
		for (int i = 0; i < 11; i++) Assert.assertTrue("month " + i, months.isNull(i));
		Assert.assertFalse(months.isNull(11));
	}

	@Test
	public void theHoursTooOldAreErased() throws Exception {
		SharedPreferences p = c.getSharedPreferences(Stats.HOURS, 0);
		String hour = "9:500,5,120000,0,0,0,0,0;";
		p.edit().putString("2026-01-01", hour).putString("2026-01-02", hour).putString(TODAY, hour).commit();
		Stats.restart();
		Assert.assertEquals(
			Collections.singleton(TODAY),
			Stats.hours(c, new GregorianCalendar(2026, GregorianCalendar.DECEMBER, 15, 12, 0).getTimeInMillis()).keySet()
		);
		Assert.assertEquals(Collections.singleton(TODAY), p.getAll().keySet());
	}

	@Test
	public void aFullTotalIsHalvedWithItsNeighborsAlone() {
		put("keys_heat");
		put("languages");
		put("apps");
		int most = Shared.Widgets.LIMITS_KEYS_MOST;
		c.getSharedPreferences(Tally.FILE, 0)
			.edit()
			.putInt("keys/ergopti/KeyE", most)
			.putInt("keys/ergopti/KeyA", 10)
			.putInt("keys/bepo/KeyE", 10)
			.commit();
		Tally t = new Tally(c);
		t.key("ergopti", "KeyE");
		t.language("");
		t.app("");
		t.save();
		Map<String, Integer> of = Tally.read(c, Tally.KEYS, "ergopti");
		Assert.assertEquals(Integer.valueOf((most + 1) / 2), of.get("KeyE"));
		Assert.assertEquals(Integer.valueOf(5), of.get("KeyA"));
		Assert.assertEquals(Integer.valueOf(10), Tally.read(c, Tally.KEYS, "bepo").get("KeyE"));
		Assert.assertEquals("a language nobody named", 0, Tally.read(c, Tally.LANGUAGES, "").size());
		Assert.assertEquals("an application nobody named", 0, Tally.read(c, Tally.APPS, "").size());
	}

	/** A gray between black and white, on which neither ink reads well enough: the nearer end is the best there is. */
	@Test
	public void aGrayThemeTakesTheEndThatReadsBest() {
		int gray = 0xff808080;
		Tones t = Tones.of(gray, gray, gray, gray, gray, 100);
		Assert.assertEquals(Palette.BLACK, t.ink);
		Assert.assertEquals("nothing shines through", 100, t.opacity);
	}

	// ======= Drawing =======

	@Test
	public void eachStateIsDrawnInEachSizeAndSaysWhatToDo() throws Exception {
		Say say = Say.of(c);
		String[][] states = {
			{ Figures.OFF, "state.turn_on" },
			{ Figures.LOCKED, "state.locked_hint" },
			{ Figures.EMPTY, "state.empty_hint" },
		};
		for (String widget : Shared.Widgets.WIDGETS_ID)
			for (String size : sizes(widget)) {
				for (String[] state : states) {
					Faces.Shown s = draw(widget(widget), new JSONObject().put(Figures.STATE, state[0]), size);
					Assert.assertTrue(s.spoken, s.spoken.contains(say.get("state." + state[0])));
					Assert.assertTrue(s.spoken, s.spoken.endsWith(say.get(state[1])));
				}
				// Another reason, short or long, without anything to do about it.
				for (String told : new String[] { "text.today", "state.no_clips" })
					Assert.assertTrue(
						draw(
							widget(widget),
							new JSONObject().put(Figures.STATE, Figures.EMPTY).put("told", told),
							size
						).spoken.endsWith(say.get(told))
					);
			}
	}

	@Test
	public void eachMetricIsNamedInEachSize() throws Exception {
		Figures f = busy();
		for (String metric : Shared.Widgets.OPTIONS_METRIC)
			for (String size : sizes("number")) {
				Choice o = widget("number").set("metric", metric);
				JSONObject d = f.of("number", o);
				String s = draw(o, d, size).spoken;
				Assert.assertTrue(metric + ": " + s, s.contains(Say.of(c).number(d.getInt("value"))));
			}
	}

	@Test
	public void aChangeWithoutRoomIsStillSaid() throws Exception {
		Choice o = widget("speed_trend");
		JSONObject d = busy().of("speed_trend", o);
		for (int change : new int[] { 0, 12, -12, 1234567890 }) {
			String s = draw(o, d.put("change", change), "2x2").spoken;
			Assert.assertTrue(s, s.contains(Say.of(c).signed(change, true)));
		}
	}

	@Test
	public void aFigureTooWideForItsUnitIsStillSaidWithIt() throws Exception {
		Choice o = widget("speed_trend");
		String s = draw(o, busy().of("speed_trend", o).put("speed", 1234567890), "2x2").spoken;
		Assert.assertTrue(s, s.contains(Say.of(c).get("unit.wpm_long")));
	}

	/** Typed two weeks ago alone: the week has no speed, and says so. */
	@Test
	public void aTimeWithoutTypingHasADash() throws Exception {
		Choice o = widget("speed_trend").set("period", "30");
		String s = draw(o, typed("2026-12-01").of("speed_trend", o), "4x4").spoken;
		Assert.assertTrue(s, s.contains(Say.of(c).get("text.days", "count", "7") + " : –"));
	}

	@Test
	public void nothingSavedNamesNoHelp() throws Exception {
		JSONObject d = at("{\"" + TODAY + "\":[1000,20,300000,0,0,0,0,0]}", "{}").of("saved", widget("saved"));
		for (String size : sizes("saved")) {
			String s = draw(widget("saved"), d, size).spoken;
			Assert.assertFalse(s, s.contains("%"));
		}
	}

	@Test
	public void aDayWithoutTypingYetHasDashesOnTheDashboard() throws Exception {
		JSONObject d = typed(DAY_BEFORE).of("dashboard", widget("dashboard"));
		for (String size : sizes("dashboard")) {
			String s = draw(widget("dashboard"), d, size).spoken;
			Assert.assertTrue(s, s.contains(Say.of(c).get("name.accuracy") + " : –"));
		}
		JSONObject goal = typed(DAY_BEFORE).of("goal", widget("goal"));
		for (String size : sizes("goal"))
			Assert.assertTrue(draw(widget("goal"), goal, size).spoken.contains(Say.of(c).percent(0)));
	}

	@Test
	public void aGoalReachedSaysItsNameInPlaceOfWhatIsLeft() throws Exception {
		Choice o = widget("goal");
		for (String[] day : new String[][] {
			{ DAY_BEFORE, "left" },
			{ TODAY, "reached" },
		}) {
			o.goal = day[1].equals("reached") ? 200 : 5000;
			JSONObject d = typed(day[0]).of("goal", o);
			Assert.assertEquals(day[1], day[1].equals("left"), d.getInt("left") > 0);
			for (String size : sizes("goal")) draw(o, d, size);
		}
	}

	@Test
	public void aTrendNeedsADayOfItsPeriod() throws Exception {
		Choice o = widget("speed_trend");
		o.period = 7;
		Assert.assertEquals(Figures.READY, typed(TODAY).of(o.widget, o).getString(Figures.STATE));
		Assert.assertEquals(Figures.EMPTY, typed("2026-11-02").of(o.widget, o).getString(Figures.STATE));
	}

	@Test
	public void aRecordThatIsMissingIsADash() throws Exception {
		JSONObject d = typed(TODAY).of("records", widget("records"));
		for (String size : sizes("records")) {
			d.put("words", new JSONArray().put(200).put(TODAY));
			Assert.assertTrue(draw(widget("records"), d, size).spoken.contains(Say.of(c).number(200)));
			d.put("words", JSONObject.NULL);
			Assert.assertFalse(draw(widget("records"), d, size).spoken.contains(Say.of(c).number(200)));
		}
	}

	@Test
	public void anInstalledApplicationHasItsName() throws Exception {
		Figures f = typed(TODAY);
		String name = c.getPackageManager().getApplicationLabel(c.getApplicationInfo()).toString();
		f.apps.put(c.getPackageName(), 3);
		f.apps.put("org.example.gone", 1);
		String s = draw(widget("apps"), f.of("apps", widget("apps")), "4x2").spoken;
		Assert.assertTrue(s, s.contains(name));
		Assert.assertTrue(s, s.contains("gone"));
	}

	@Test
	public void theNoteAndTheTextsBreakWhereTheyMust() throws Exception {
		Choice o = widget("note");
		JSONObject d = new JSONObject().put(Figures.STATE, Figures.READY);
		StringBuilder word = new StringBuilder(),
			text = new StringBuilder();
		for (int i = 0; i < 60; i++) {
			word.append("mot");
			text.append("mot ");
		}
		int one = draw(o, d.put("text", "pain"), "2x2").texts.size(),
			many = draw(o, d.put("text", text.toString()), "2x2").texts.size(),
			whole = draw(o, d.put("text", word.toString()), "2x2").texts.size();
		Assert.assertTrue("over several lines", many > one + 2);
		Assert.assertEquals("a word is never broken in two", one, whole);
	}

	// ======= Layouts of all kinds =======

	/** Imports a layout and wears it: the four levels of each key, null where it writes nothing. */
	private void wear(String rows) throws Exception {
		JSONObject r = new JSONObject(rows);
		for (String[] row : new String[][] { Shared.Shapes.ROWS_DIGITS, Shared.Shapes.ROWS_UPPER })
			for (String code : row) if (!r.has(code)) r.put(code, new JSONArray("[null,null,null,null]"));
		String id = Store.importLayout(
			c,
			"Essai",
			new JSONObject()
				.put("name", "Essai")
				.put("rows", r)
				.put("dead", new JSONObject())
				.toString()
				.getBytes(StandardCharsets.UTF_8)
		);
		Store.prefs(c).edit().putString("layout", id).commit();
	}

	private JSONObject shows(String widget) {
		return Widgets.shows(c, widget(widget), Say.of(c), figures());
	}

	private Figures figures() {
		return Figures.of(c, System.currentTimeMillis());
	}

	@Test
	public void aLayoutWithFewKeysIsDrawnWithThoseItHas() throws Exception {
		wear("{\"KeyA\":[\"a\",\"A\",\"æ\",null],\"KeyS\":[\"a\",null,null,null],\"KeyD\":[\"ch\",\"CH\",null,null]}");
		for (String layer : Shared.Widgets.OPTIONS_LAYER)
			for (String size : sizes("layout")) {
				Choice o = widget("layout").set("layer", layer);
				Assert.assertTrue(draw(o, new JSONObject().put(Figures.STATE, Figures.READY), size).spoken.contains("Essai"));
			}
		Assert.assertEquals("the plainest key of a letter", "KeyA", Store.layout(c).code("a"));
		java.util.Set<String> asked = new java.util.HashSet<String>();
		Figures f = figures();
		for (int day = 0; day < 4; day++, f.today++) asked.add(
			Widgets.shows(c, widget("find_key"), Say.of(c), f).getString("code")
		);
		Assert.assertEquals(
			"each key that writes has its day, whatever the day of the test",
			new java.util.HashSet<String>(java.util.Arrays.asList("KeyA", "KeyS", "KeyD")),
			asked
		);
		String s = draw(
			widget("keys_heat"),
			new JSONObject("{\"state\":\"ready\",\"heat\":{\"KeyP\":1000},\"top\":[[\"KeyP\",1000]]}"),
			"4x4"
		).spoken;
		Assert.assertFalse("a key that writes nothing any more: " + s, s.contains("null"));
	}

	@Test
	public void aLayoutWithoutALetterAsksForNone() throws Exception {
		wear("{\"KeyA\":[\"1\",\"2\",null,null],\"KeyD\":[\"3\",null,null,null]}");
		Assert.assertEquals("state.empty", shows("find_key").getString("told"));
		Assert.assertEquals("state.empty", shows("exercise").getString("told"));
	}

	@Test
	public void anotherAlphabetTrainsItsOwnLetters() throws Exception {
		wear(
			"{\"KeyA\":[\"ф\",\"Ф\",null,null],\"KeyS\":[\"ы\",\"Ы\",null,null],\"KeyD\":[\"7\",null,null,null],\"KeyF\":[\"ch\",null,null,null]}"
		);
		Practice p = org.robolectric.Robolectric.buildActivity(Practice.class).setup().get();
		List<String> words = ReflectionHelpers.getField(p, "words");
		Assert.assertEquals(1, words.size());
		char[] letters = words.get(0).toCharArray();
		Arrays.sort(letters);
		Assert.assertEquals("фы", new String(letters));
	}

	@Test
	public void aBoardOfBigKeysLeavesNoWordOut() {
		Layout l = Store.layout(c, "board-morse-two");
		Assert.assertEquals(Shared.Practice.WORDS[0], Practice.today(l, 0).get(0));
	}

	// ======= What was kept elsewhere =======

	@Test
	public void noHotstringIsShownWhenAllAreOff() {
		SharedPreferences.Editor e = Store.prefs(c).edit();
		for (String family : Shared.Widgets.HOTSTRINGS_FAMILY) e.putBoolean("family_" + family, false);
		e.commit();
		Assert.assertEquals("state.empty", shows("hotstring").optString("told"));
	}

	@Test
	public void anEmojiUsedHereIsShownOnce() throws Exception {
		String usual = EmojiUses.USUAL.split(" ")[3];
		Store.prefs(c)
			.edit()
			.putString(EmojiUses.COUNTS, usual + " 9 " + System.currentTimeMillis() / 86400000d)
			.commit();
		JSONArray all = Items.of(c, widget("emojis").set("emojis", "mine"), Say.of(c), figures()).getJSONArray(Items.ACTS);
		Assert.assertEquals(usual, all.getString(0));
		Set<String> each = new HashSet<String>();
		for (int i = 0; i < all.length(); i++) each.add(all.getString(i));
		Assert.assertEquals(all.length(), each.size());
	}

	private void pins(int n) throws Exception {
		Clips.Clip[] all = new Clips.Clip[n + 1];
		for (int i = 0; i < n; i++) all[i] = clip("copie " + i, true, false, i == 0 ? "Bureau" : "");
		all[n] = clip("  ", true, false, "");
		keep(all);
	}

	@Test
	public void theClipsHaveNoMoreTilesThanTheirPlace() throws Exception {
		pins(Shared.Widgets.LIMITS_CLIPS + 3);
		JSONObject d = shows("clips");
		Assert.assertEquals(Shared.Widgets.LIMITS_CLIPS, d.getJSONArray(Items.ACTS).length());
		Assert.assertTrue(d.toString(), d.getJSONArray(Items.LABELS).toString().contains("copie 2"));
		for (int n : new int[] { 1, 3, 9 }) {
			pins(n);
			for (String size : sizes("clips")) {
				int[] place = Widgets.place(size);
				draw(widget("clips"), shows("clips"), size);
				View v = view(widget("clips"), place[0], place[1], 1);
				Assert.assertEquals(size + " " + n, Math.min(n, Faces.room("clips", size)), cells(v));
			}
		}
	}

	/** On the narrowest square the text takes the room of the mark that says it is copied. */
	@Test
	public void aNarrowClipHasAllItsLine() throws Exception {
		Clips.Clip k = clip("une copie bien trop longue pour tenir", true, false, "");
		keep(k);
		int most = 0;
		Faces.Shown s = Faces.draw(
			c,
			Say.of(c),
			widget("clips"),
			shows("clips"),
			Widgets.tones(c, widget("clips")),
			140,
			148,
			1,
			1
		);
		for (android.graphics.Rect r : s.texts) if (r.top > 40) most = Math.max(most, r.width());
		Assert.assertTrue("" + most, most > 85 && most <= 100);
	}

	// ======= On the home screen =======

	private View view(Choice o, float w, float h, int among) {
		return Widgets.views(c, o, figures(), w, h, among).apply(c, new FrameLayout(c));
	}

	private Intent touched(Choice o) {
		int[] place = Widgets.first(o.widget);
		view(o, place[0], place[1], 1).performClick();
		Shadows.shadowOf(android.os.Looper.getMainLooper()).idle();
		return Shadows.shadowOf((android.app.Application) c).getNextStartedActivity();
	}

	@Test
	public void aTouchOnAWidgetThatIsOffOpensTheStatistics() {
		Store.prefs(c).edit().putBoolean(Stats.ON, false).commit();
		Assert.assertEquals(Reglages.STATS, touched(widget("goal")).getIntExtra(Reglages.PAGE, -1));
	}

	@Test
	public void aTouchOnALockedWidgetDrawsItAgain() {
		Widgets.note(c, "secret");
		lock(true);
		Assert.assertNull(touched(widget("note")));
		List<Intent> sent = Shadows.shadowOf((android.app.Application) c).getBroadcastIntents();
		Assert.assertEquals(Widgets.DAY, sent.get(sent.size() - 1).getAction());
	}

	private void lock(boolean on) {
		Shadows.shadowOf((android.app.KeyguardManager) c.getSystemService("keyguard")).setIsDeviceLocked(on);
	}

	private String said(int id) {
		return "" + Shadows.shadowOf(AppWidgetManager.getInstance(c)).getViewFor(id).getContentDescription();
	}

	@Test
	public void aPrivateWidgetWaitsForThePhoneToBeUnlocked() {
		int id = put("note"),
			other = put("keyboards");
		Widgets.note(c, "lait");
		Assert.assertTrue(said(id), said(id).contains("lait"));
		lock(true);
		Widgets.note(c, "pain");
		Assert.assertTrue("it keeps what it had", said(id).contains("lait"));
		lock(false);
		new Widget().onReceive(c, new Intent(Widgets.DAY));
		Assert.assertTrue("the next day draws it", said(id).contains("pain"));
		Assert.assertTrue(said(other), said(other).startsWith(Say.of(c).get("name.keyboards")));
	}

	@Test
	public void theChoicesOfOneKindLeaveTheOthersAlone() {
		int goal = put("goal"),
			other = put("dashboard");
		Widgets.model(c, Widgets.model(c, "goal").set("goal", "1000"));
		Assert.assertEquals(1000, Widgets.choice(c, goal, "goal").goal);
		Assert.assertEquals(Shared.Widgets.DEFAULTS_GOAL, Widgets.choice(c, other, "dashboard").goal);
		Widgets.file(c).edit().putString("goal", new Choice("goal").write()).commit();
		Widgets.added(c, "goal", new int[] { goal });
		Assert.assertEquals("one that is there keeps its choices", 1000, Widgets.choice(c, goal, "goal").goal);
		Assert.assertEquals(
			"one Android never told of",
			Shared.Widgets.DEFAULTS_GOAL,
			Widgets.choice(c, goal + other + 1, "goal").goal
		);
	}

	private void sized(int id, Bundle b) {
		AppWidgetManager.getInstance(c).updateAppWidgetOptions(id, b);
		new Widget().onReceive(c, new Intent(Widgets.DAY));
	}

	/** Android 12 and later give each size the widget may have, and take a drawing for each. */
	@Test
	public void eachSizeOfTheLauncherHasItsDrawing() {
		int id = put("symbols");
		Bundle b = new Bundle();
		b.putParcelableArrayList(
			AppWidgetManager.OPTION_APPWIDGET_SIZES,
			new ArrayList<SizeF>(Arrays.asList(new SizeF(160, 160), new SizeF(336, 160)))
		);
		sized(id, b);
		int tiles = cells(Shadows.shadowOf(AppWidgetManager.getInstance(c)).getViewFor(id));
		Assert.assertTrue("" + tiles, tiles == 9 || tiles == 12);
		b.putParcelableArrayList(AppWidgetManager.OPTION_APPWIDGET_SIZES, new ArrayList<SizeF>());
		sized(id, b);
		Assert.assertEquals(
			"no size yet: that of its first place",
			9,
			cells(Shadows.shadowOf(AppWidgetManager.getInstance(c)).getViewFor(id))
		);
	}

	@Test
	public void aSizeThatMissesASideIsNotUsed() {
		int id = put("symbols");
		String[] sides = {
			AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH,
			AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT,
			AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH,
			AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT,
		};
		for (String missing : sides) {
			Bundle b = new Bundle();
			for (String side : sides) b.putInt(side, side.equals(missing) ? 0 : 330);
			sized(id, b);
			Assert.assertEquals(missing, 9, cells(Shadows.shadowOf(AppWidgetManager.getInstance(c)).getViewFor(id)));
		}
	}

	private static void pictures(View v, List<ImageView> in) {
		if (v instanceof ImageView) in.add((ImageView) v);
		if (v instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) v).getChildCount(); i++) pictures(
			((ViewGroup) v).getChildAt(i),
			in
		);
	}

	@Test
	public void theNightHasItsOwnPictureAndAllOfThemFit() {
		Object[][] all = {
			{ "system", "light", "", 2 },
			{ "dark", "light", "dark", 1 },
			{ "theme", "light", "", 1 },
			{ "theme", "light", "dark", 2 },
			{ "theme", "auto", "", 2 },
			{ "theme", "dynamic", "", 2 },
		};
		for (Object[] of : all) {
			Store.prefs(c)
				.edit()
				.putString("theme", (String) of[1])
				.putString(Palette.NIGHT, (String) of[2])
				.commit();
			List<ImageView> l = new ArrayList<ImageView>();
			int among = 4;
			pictures(view(widget("symbols").set("color", (String) of[0]), 336, 336, among), l);
			String name = of[0] + " " + of[1] + " " + of[2];
			long bytes = 0;
			Set<Integer> shades = new HashSet<Integer>();
			for (ImageView v : l)
				if (v.getDrawable() != null) {
					android.graphics.Bitmap b = ((BitmapDrawable) v.getDrawable()).getBitmap();
					bytes += (long) b.getWidth() * b.getHeight();
					shades.add(b.getPixel(b.getWidth() / 2, 1));
				}
			Assert.assertEquals(name, of[3], shades.size());
			android.util.DisplayMetrics m = c.getResources().getDisplayMetrics();
			Assert.assertTrue(name, bytes * among <= 1.5 * m.widthPixels * m.heightPixels);
		}
	}

	@Test
	@Config(qualifiers = "+night")
	public void aWidgetLikeThePhoneIsDarkAtNight() {
		Choice o = widget("goal").set("color", "system");
		Tones dark = Tones.of(Palette.of(c, "dark"), o.transparency);
		Assert.assertEquals(dark.back, Widgets.tones(c, o).back);
		RuntimeEnvironment.setQualifiers("+notnight");
		Assert.assertEquals(Tones.of(Palette.of(c, "light"), o.transparency).back, Widgets.tones(c, o).back);
	}

	/** Each tip opens the page where it is tried, and each shortcut its own. */
	@Test
	public void eachPageThatTheDataNamesIsOpened() throws Exception {
		Set<Integer> pages = new HashSet<Integer>();
		for (String id : Shared.Widgets.TIPS_ID) {
			Widgets.opens(c, widget("tip"), new JSONObject().put("id", id)).send();
			pages.add(next().getIntExtra(Reglages.PAGE, -1));
		}
		Assert.assertEquals(
			new HashSet<Integer>(
				Arrays.asList(Reglages.TYPING, Reglages.SUGGESTIONS, Reglages.CLIPS, Reglages.THEME, Reglages.SIZE)
			),
			pages
		);
		Widgets.shortcut(c, "settings").send();
		Assert.assertEquals(Reglages.MENU, next().getIntExtra(Reglages.PAGE, -1));
		Widgets.shortcut(c, "dictation").send();
		Assert.assertEquals(Notepad.DICTATE, next().getAction());
	}

	private Intent next() {
		Shadows.shadowOf(android.os.Looper.getMainLooper()).idle();
		return Shadows.shadowOf((android.app.Application) c).getNextStartedActivity();
	}

	private void onFifteen() {
		int real = android.os.Build.VERSION.SDK_INT;
		org.robolectric.shadows.ShadowLog.clear();
		ReflectionHelpers.setStaticField(android.os.Build.VERSION.class, "SDK_INT", 35);
		try {
			Widgets.previews(c, figures());
		} finally {
			ReflectionHelpers.setStaticField(android.os.Build.VERSION.class, "SDK_INT", real);
		}
	}

	@Test
	public void aPreviewAlreadyGivenIsNotGivenAgain() {
		SharedPreferences.Editor e = c.getSharedPreferences("shown", 0).edit();
		for (String widget : Shared.Widgets.WIDGETS_ID)
			if (!Shared.Widgets.WIDGETS_PRIVATE[Widgets.index(widget)]) e.putString(widget, Widgets.look(c));
		e.commit();
		onFifteen();
		Assert.assertEquals(0, org.robolectric.shadows.ShadowLog.getLogsForTag("Clavier").size());
		Store.prefs(c).edit().putString("theme", "dark").commit();
		onFifteen();
		Assert.assertEquals("other colors", 1, org.robolectric.shadows.ShadowLog.getLogsForTag("Clavier").size());
	}

	/** Android 15 asks for the pictures of its picker; the machine of the tests has none, and the page still opens. */
	@Test
	public void aRefusedPreviewIsGivenTheNextTime() {
		SharedPreferences p = c.getSharedPreferences("shown", 0);
		Widgets.previews(c, figures());
		Assert.assertTrue("Android 14 has no such pictures", p.getAll().isEmpty());
		onFifteen();
		Assert.assertTrue("nothing was given: nothing is noted", p.getAll().isEmpty());
		Assert.assertEquals(
			"one refusal ends the round",
			1,
			org.robolectric.shadows.ShadowLog.getLogsForTag("Clavier").size()
		);
	}

	@Test
	public void thePageAsksTheLauncherForTheWidget() {
		Shadows.shadowOf(AppWidgetManager.getInstance(c)).setRequestPinAppWidgetSupported(true);
		Reglages page = org.robolectric.Robolectric.buildActivity(
			Reglages.class,
			new Intent().putExtra(Reglages.PAGE, Reglages.WIDGETS)
		)
			.setup()
			.get();
		List<View> views = new ArrayList<View>();
		all(page.getWindow().getDecorView(), views);
		String add = Say.of(c).get("page.add") + ", " + Say.of(c).get("name.goal");
		int before = AppWidgetManager.getInstance(c).getAppWidgetIds(Widgets.receiver(c, "goal")).length;
		for (View v : views) if (add.equals("" + v.getContentDescription())) v.performClick();
		Assert.assertEquals(
			before + 1,
			AppWidgetManager.getInstance(c).getAppWidgetIds(Widgets.receiver(c, "goal")).length
		);
	}

	// ======= The languages =======

	@Test
	public void aLanguageUnderAnotherNameOrWithoutTextsIsRead() {
		RuntimeEnvironment.setQualifiers("no");
		String norwegian = Say.of(c).get("text.today");
		RuntimeEnvironment.setQualifiers("nb");
		Assert.assertEquals(norwegian, Say.of(c).get("text.today"));
		RuntimeEnvironment.setQualifiers("en");
		String english = Say.of(c).get("text.today");
		Assert.assertNotEquals(norwegian, english);
		RuntimeEnvironment.setQualifiers("is");
		Assert.assertEquals("no text in Icelandic", english, Say.of(c).get("text.today"));
	}

	// ======= The note =======

	private void answers(int code, Intent data) {
		Widgets.note(c, "");
		org.robolectric.shadows.ShadowActivity s = Shadows.shadowOf(pad(Notepad.DICTATE).get());
		s.receiveResult(s.getNextStartedActivityForResult().intent, code, data);
	}

	private static Intent heard(String... words) {
		return new Intent().putStringArrayListExtra(
			android.speech.RecognizerIntent.EXTRA_RESULTS,
			new ArrayList<String>(Arrays.asList(words))
		);
	}

	@Test
	public void onlyWhatWasHeardIsNoted() {
		int ok = android.app.Activity.RESULT_OK;
		answers(ok, heard("pain"));
		Assert.assertEquals("pain", Widgets.note(c));
		answers(android.app.Activity.RESULT_CANCELED, heard("pain"));
		Assert.assertEquals("given up", "", Widgets.note(c));
		answers(ok, null);
		answers(ok, new Intent());
		answers(ok, heard());
		Assert.assertEquals("nothing heard", "", Widgets.note(c));
		Notepad a = pad(Notepad.DICTATE).get();
		a.onActivityResult(-1, ok, heard("pain"));
		Assert.assertEquals("the answer to another question", "", Widgets.note(c));
	}

	@Test
	public void aScreenThatTurnsDoesNotListenTwice() {
		org.robolectric.android.controller.ActivityController<Notepad> a = pad(Notepad.DICTATE);
		Assert.assertNotNull(Shadows.shadowOf(a.get()).getNextStartedActivityForResult());
		a.get().onWindowFocusChanged(true);
		Assert.assertFalse("the voice still answers", a.get().isFinishing());
		Notepad again = org.robolectric.Robolectric.buildActivity(Notepad.class, new Intent(Notepad.DICTATE))
			.create(new Bundle())
			.get();
		Assert.assertNull(Shadows.shadowOf(again).getNextStartedActivityForResult());
	}

	/** Before Android 12 the launcher asks as it adds the widget, which goes on alone. */
	@Test
	@Config(sdk = 26)
	public void anOldLauncherAddsWithoutOpeningThePage() {
		Notepad a = org.robolectric.Robolectric.buildActivity(
			Notepad.class,
			new Intent(AppWidgetManager.ACTION_APPWIDGET_CONFIGURE)
		)
			.setup()
			.get();
		Assert.assertEquals(android.app.Activity.RESULT_OK, Shadows.shadowOf(a).getResultCode());
		Assert.assertNull(Shadows.shadowOf(a).getNextStartedActivity());
		Assert.assertTrue(a.isFinishing());
	}
}
