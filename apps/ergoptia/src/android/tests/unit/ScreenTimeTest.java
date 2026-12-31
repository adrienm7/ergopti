package keyboard;

import ergopti.metrics.ScreenTime;
import ergopti.metrics.ScreenTime.*;
import java.time.LocalDateTime;
import java.time.ZoneId;
import java.util.*;
import org.junit.Assert;
import org.junit.Test;

/** The time in each application, rebuilt from what Android wrote down: every way of losing or counting twice. */
public class ScreenTimeTest {

	private static final ZoneId PARIS = ZoneId.of("Europe/Paris"),
		TOKYO = ZoneId.of("Asia/Tokyo"),
		NEW_YORK = ZoneId.of("America/New_York");
	private static final long MINUTE = 60000,
		HOUR = 60 * MINUTE;
	private static final int KEPT = 7;
	private static final Rules RULES = rules();

	private final List<Event> events = new ArrayList<>();

	private static Rules rules(String... hidden) {
		return new Rules(Collections.singleton("home"), new HashSet<>(Arrays.asList(hidden)), 1000, 12 * HOUR, KEPT);
	}

	private static long at(String time, ZoneId zone) {
		return LocalDateTime.parse(time).atZone(zone).toInstant().toEpochMilli();
	}

	/** A moment of 14 January 2027 in Paris, or of the date given. */
	private static long at(String time) {
		return at(time.length() > 8 ? time : "2027-01-14T" + time, PARIS);
	}

	private void phone(String time, int kind) {
		events.add(new Event(at(time), kind, null, null));
	}

	private void shows(String time, String app) {
		events.add(new Event(at(time), ScreenTime.SHOWN, app, "Main"));
	}

	private void leaves(String time, String app) {
		events.add(new Event(at(time), ScreenTime.LEFT, app, "Main"));
	}

	private Reading read(Cursor from, String now, Rules rules) {
		return ScreenTime.read(from, since(from, at(now), rules), at(now), PARIS, rules);
	}

	/** What Android answers: its events from the moment asked to now, in the order of their times. */
	private List<Event> since(Cursor from, long now, Rules rules) {
		long first = ScreenTime.start(from, now, PARIS, rules).from;
		List<Event> l = new ArrayList<>();
		for (Event e : events) if (e.at >= first && e.at <= now) l.add(e);
		Collections.sort(l, (a, b) -> Long.compare(a.at, b.at));
		return l;
	}

	private static Day last(Reading r) {
		return r.days.get(r.days.size() - 1);
	}

	/** « mail>web 5, web 3 »: the minutes of each row, and the application that followed. */
	private static String told(Day d) {
		List<String> l = new ArrayList<>();
		for (Row r : d.rows) l.add(r.app + (r.next == null ? "" : ">" + r.next) + " " + (r.to - r.from) / (double) MINUTE);
		return String.join(", ", l).replace(".0", "");
	}

	/** « unlock, passive_period 15 »: what the phone did, a period with its minutes. */
	private static String marks(Day d) {
		List<String> l = new ArrayList<>();
		for (Mark m : d.marks) l.add(m.action + (m.ms == 0 ? "" : " " + m.ms / MINUTE));
		return String.join(", ", l);
	}

	private String today(String now) {
		return told(last(read(null, now, RULES)));
	}

	@Test
	public void eachApplicationHasItsTimeAndTheOneThatFollowed() {
		shows("10:00", "mail");
		leaves("10:05", "mail");
		shows("10:05", "web");
		Assert.assertEquals("mail>web 5, web 3", today("10:08"));
	}

	@Test
	public void theHomeScreenIsAPassageThatCountsForNobody() {
		shows("10:00", "mail");
		leaves("10:05", "mail");
		shows("10:05", "home");
		leaves("10:06", "home");
		shows("10:06", "web");
		leaves("10:08", "web");
		shows("10:08", "home");
		leaves("10:09", "home");
		shows("10:09", "web");
		Assert.assertEquals("mail>web 5, web 2, web 1", today("10:10"));
	}

	@Test
	public void anotherScreenOfTheSameApplicationIsTheSameStay() {
		events.add(new Event(at("10:00"), ScreenTime.SHOWN, "mail", "List"));
		events.add(new Event(at("10:02"), ScreenTime.LEFT, "mail", "List"));
		events.add(new Event(at("10:02") + 80, ScreenTime.SHOWN, "mail", "Letter"));
		events.add(new Event(at("10:02") + 400, ScreenTime.HIDDEN, "mail", "List"));
		Assert.assertEquals("mail 5", today("10:05"));
	}

	@Test
	public void theApplicationLeftBesideAnotherComesBack() {
		shows("10:00", "mail");
		shows("10:05", "web");
		leaves("10:08", "web");
		Assert.assertEquals("mail>web 5, web>mail 3, mail 2", today("10:10"));
	}

	@Test
	public void theScreenOffStopsTheTimeAndIsNoPassage() {
		shows("10:00", "mail");
		leaves("10:05", "mail");
		phone("10:05", ScreenTime.SCREEN_OFF);
		phone("10:20", ScreenTime.SCREEN_ON);
		phone("10:21", ScreenTime.UNLOCKED);
		shows("10:21", "web");
		Day d = last(read(null, "10:25", RULES));
		Assert.assertEquals("mail 5, web 4", told(d));
		Assert.assertEquals("wake, passive_period 15, unlock", marks(d));
	}

	@Test
	public void aStayWhoseEndWasNotWrittenStopsWithTheScreen() {
		shows("10:00", "mail");
		phone("10:05", ScreenTime.SCREEN_OFF);
		phone("10:20", ScreenTime.SCREEN_ON);
		shows("10:21", "web");
		leaves("10:22", "web");
		Assert.assertEquals("mail 5, web 1", today("10:40"));
	}

	@Test
	public void aHiddenApplicationKeepsNeitherTimeNorName() {
		shows("10:00", "mail");
		leaves("10:05", "mail");
		shows("10:05", "diary");
		leaves("10:30", "diary");
		shows("10:30", "web");
		Assert.assertEquals("mail 5, web 10", told(last(read(null, "10:40", rules("diary")))));
	}

	@Test
	public void aReadingTwiceCountsNothingTwiceAndAKilledKeyboardMissesNothing() {
		shows("09:00", "mail");
		leaves("09:30", "mail");
		shows("09:30", "web");
		Reading early = read(null, "09:40", RULES);
		Assert.assertEquals("mail>web 30, web 10", told(last(early)));
		leaves("10:00", "web");
		shows("10:00", "maps");
		for (int i = 0; i < 2; i++) {
			Reading late = read(early.cursor, "10:15", RULES);
			Assert.assertEquals(1, late.days.size());
			Assert.assertEquals("mail>web 30, web>maps 30, maps 15", told(last(late)));
			early = late;
		}
	}

	@Test
	public void midnightCutsAStayInTwo() {
		Reading before = read(null, "2027-01-13T12:00", RULES);
		shows("2027-01-13T23:50", "mail");
		leaves("00:20", "mail");
		Reading r = read(before.cursor, "08:00", RULES);
		Assert.assertEquals(2, r.days.size());
		Assert.assertEquals("2027-01-13", r.days.get(0).date.toString());
		Assert.assertEquals("mail 10", told(r.days.get(0)));
		Assert.assertEquals("mail 20", told(r.days.get(1)));
		// The part before midnight is known of the cursor alone, through the store too.
		Cursor stored = new Cursor(r.cursor.day, r.cursor.from, State.read(r.cursor.state.write()));
		Assert.assertEquals("mail 20", told(last(read(stored, "08:00", RULES))));
	}

	@Test
	public void theNightWithTheScreenOffIsSharedBetweenItsDays() {
		phone("2027-01-13T23:00", ScreenTime.SCREEN_OFF);
		phone("07:00", ScreenTime.SCREEN_ON);
		Reading r = read(null, "08:00", RULES);
		Assert.assertEquals("passive_period 60", marks(r.days.get(r.days.size() - 2)));
		Assert.assertEquals("wake, passive_period 420", marks(last(r)));
		Assert.assertEquals("off", r.cursor.state.write());
	}

	@Test
	public void aFirstReadingTakesTheDaysAndroidStillHas() {
		shows("2027-01-10T10:00", "mail");
		leaves("2027-01-10T10:07", "mail");
		Reading r = read(null, "08:00", RULES);
		Assert.assertEquals(KEPT + 1, r.days.size());
		Assert.assertEquals("mail 7", told(r.days.get(3)));
		Assert.assertFalse("nothing was known before: no hole", r.gap);
	}

	@Test
	public void aHoleLongerThanAndroidKeepsIsSaidAndCountsNothing() {
		shows("2027-01-02T10:00", "mail");
		Reading old = read(null, "2027-01-02T10:05", RULES);
		Reading r = read(old.cursor, "10:00", RULES);
		Assert.assertTrue(r.gap);
		for (Day d : r.days) Assert.assertEquals(d.date.toString(), "", told(d));
		Assert.assertEquals("2027-01-07", r.days.get(0).date.toString());
	}

	@Test
	public void aStopOfThePhoneEndsTheStay() {
		shows("10:00", "mail");
		phone("10:30", ScreenTime.SHUTDOWN);
		phone("11:00", ScreenTime.STARTUP);
		shows("11:01", "web");
		Day d = last(read(null, "11:05", RULES));
		Assert.assertEquals("mail 30, web 4", told(d));
		Assert.assertEquals("passive_period 30", marks(d));
	}

	@Test
	public void aPowerCutKeepsWhatIsSureOnly() {
		shows("10:00", "mail");
		leaves("10:10", "mail");
		shows("10:10", "web");
		events.add(new Event(at("10:15"), ScreenTime.UNLOCKED, null, null));
		phone("11:00", ScreenTime.STARTUP);
		shows("11:01", "maps");
		Assert.assertEquals("mail>web 10, web 5, maps 4", today("11:05"));
	}

	@Test
	public void noApplicationStaysInFrontForHalfADayWithoutAnyEvent() {
		shows("00:10", "mail");
		phone("00:12", ScreenTime.UNLOCKED);
		Assert.assertEquals("mail 2", today("13:00"));
		shows("13:00", "web");
		Assert.assertEquals("mail 2, web 5", today("13:05"));
		Assert.assertEquals("a film is believed", "film 180", film());
	}

	private String film() {
		events.clear();
		shows("14:00", "film");
		return today("17:00");
	}

	@Test
	public void aClockPutBackNeverCountsMoreThanWhatPassed() {
		shows("10:00", "mail");
		leaves("10:30", "mail");
		// It is 10:30, then 9:40.
		shows("09:40", "web");
		leaves("09:50", "web");
		long total = 0;
		for (Row r : last(read(null, "10:35", RULES)).rows) total += r.to - r.from;
		Assert.assertEquals(40 * MINUTE, total);
	}

	@Test
	public void anEventOutOfOrderNeverGoesBack() {
		List<Event> wrong = Arrays.asList(
			new Event(at("10:00"), ScreenTime.SHOWN, "mail", "Main"),
			new Event(at("10:10"), ScreenTime.LEFT, "mail", "Main"),
			new Event(at("09:50"), ScreenTime.SHOWN, "web", "Main")
		);
		Assert.assertEquals("mail>web 10, web 5", told(last(ScreenTime.read(null, wrong, at("10:15"), PARIS, RULES))));
	}

	@Test
	public void aClockPutBackBeforeTheDayOpensAnotherPartOfThatDay() {
		Reading ahead = read(null, "2027-03-01T10:00", RULES);
		Cursor c = ScreenTime.start(ahead.cursor, at("10:00"), PARIS, RULES);
		Assert.assertEquals("2027-01-14", c.day.toString());
		Assert.assertEquals(at("10:00"), c.from);
		shows("10:02", "mail");
		Reading r = read(c, "10:05", RULES);
		Assert.assertEquals("mail 3", told(last(r)));
		Assert.assertFalse(r.gap);
	}

	@Test
	public void aJourneyEastOrWestCutsTheDayAtTheMidnightOfTheNewPlace() {
		Cursor paris = read(null, "09:00", RULES).cursor;
		shows("16:30", "mail");
		leaves("17:00", "mail");
		List<Event> all = since(paris, at("18:00"), RULES);
		Reading east = ScreenTime.read(paris, all, at("18:00"), TOKYO, RULES);
		Assert.assertEquals(2, east.days.size());
		Assert.assertEquals("", told(east.days.get(0)));
		Assert.assertEquals("2027-01-15", last(east).date.toString());
		Assert.assertEquals("mail 30", told(last(east)));
		Reading west = ScreenTime.read(paris, all, at("2027-01-15T03:00"), NEW_YORK, RULES);
		Assert.assertEquals("it is still the 14th there", 1, west.days.size());
		Assert.assertEquals("mail 30", told(last(west)));
	}

	@Test
	public void theDayOfTwentyThreeHoursEndsAtItsMidnight() {
		shows("2027-03-28T23:50", "mail");
		leaves("2027-03-29T00:10", "mail");
		Reading r = read(null, "2027-03-29T01:00", RULES);
		Assert.assertEquals("mail 10", told(last(r)));
		Assert.assertEquals("mail 10", told(r.days.get(r.days.size() - 2)));
	}
}
