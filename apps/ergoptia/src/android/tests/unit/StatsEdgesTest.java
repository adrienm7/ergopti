package keyboard;

import static org.junit.Assert.*;

import android.content.*;
import java.time.*;
import java.util.*;
import org.junit.*;
import org.robolectric.RuntimeEnvironment;

/** The figures of the typing at their limits: old days, midnight, a clock set back, a field that is not counted. */
public class StatsEdgesTest extends Bench {

	private static final long NOON = LocalDate.of(2026, 12, 29)
			.atTime(12, 0)
			.atZone(ZoneId.systemDefault())
			.toInstant()
			.toEpochMilli(),
		DAY_MS = 24 * 60 * 60 * 1000;
	private final Context c = RuntimeEnvironment.getApplication();
	private Stats stats;

	@Before
	public void empty() {
		Stats.restart();
		Stats.forget(c);
		stats = new Stats(c);
		stats.field(true);
	}

	private Map<String, ?> kept() {
		return c.getSharedPreferences(Stats.FILE, Context.MODE_PRIVATE).getAll();
	}

	private static Stats.Day day(String written) {
		return Stats.Day.read(written);
	}

	/** A field that is not counted leaves no trace, and nothing written is nothing. */
	@Test
	public void whatIsNotCounted() {
		stats.wrote(0, 0, Stats.CORRECTION, NOON);
		stats.save();
		assertTrue(kept().isEmpty());
		stats.field(false);
		stats.key(false, NOON);
		stats.wrote(5, 0, Stats.CORRECTION, NOON);
		stats.save();
		assertTrue(kept().isEmpty());
		assertEquals(0, stats.speed(NOON));
	}

	/** What was written without a key is kept; what was only erased by the keyboard is not a day of typing. */
	@Test
	public void aDayWithoutAKey() {
		stats.wrote(0, 2, Stats.CORRECTION, NOON);
		stats.save();
		assertTrue(kept().isEmpty());
		stats.wrote(4, 0, Stats.CORRECTION, NOON);
		stats.save();
		assertEquals(1, kept().size());
		Stats.Day d = day((String) kept().values().iterator().next());
		assertEquals(0, d.keys);
		assertEquals(4, d.produced);
		assertEquals(2, d.replaced);
		assertEquals(2, d.saved[Stats.CORRECTION]);
	}

	/** Two hours of a day are kept apart, and read back as they were. */
	@Test
	public void eachHourKeepsItsKeys() {
		long hour = 60 * 60 * 1000;
		stats.key(false, NOON);
		stats.key(false, NOON + hour);
		stats.key(false, NOON + hour + 1);
		stats.save();
		Stats.restart();
		Stats.Day[] of = Stats.hours(c, NOON + hour).get("2026-12-29");
		assertEquals(1, of[12].keys);
		assertEquals(2, of[13].keys);
		assertNull(of[14]);
	}

	/** Each key counts for its own day, after midnight as with a clock set back. */
	@Test
	public void theDayChanges() {
		stats.key(false, NOON);
		stats.key(false, NOON + DAY_MS);
		stats.key(false, NOON + DAY_MS + 1);
		stats.key(false, NOON - DAY_MS);
		stats.save();
		Map<String, Long> keys = new TreeMap<>();
		for (Map.Entry<String, ?> e : kept().entrySet()) keys.put(e.getKey(), (long) day((String) e.getValue()).keys);
		assertEquals("{2026-12-28=1, 2026-12-29=1, 2026-12-30=2}", keys.toString());
	}

	/** Every day older than the longest period is erased at once, and the others stay. */
	@Test
	public void theOldDaysLeave() {
		stats.key(false, NOON);
		stats.save();
		String today = kept().keySet().iterator().next(),
			figures = (String) kept().get(today);
		SharedPreferences f = c.getSharedPreferences(Stats.FILE, Context.MODE_PRIVATE);
		f.edit().putString("2001-01-01", figures).putString("2002-01-01", figures).commit();
		Stats.restart();
		assertEquals(1, Stats.sum(c, 1, NOON).keys);
		assertEquals(Collections.singleton(today), kept().keySet());
	}

	/** The keyboard of the phone counts with the clock of the phone. */
	@Test
	public void theClockIsThatOfThePhone() {
		Clavier real = org.robolectric.Robolectric.buildService(Clavier.class).create().get();
		long before = System.currentTimeMillis(),
			now = real.now();
		assertTrue(before <= now && now <= System.currentTimeMillis());
	}

	/** A figure added to the shared list without its reading here stops the page, rather than show the time under its name. */
	@Test
	public void aFigureNobodyReads() {
		for (int i = 0; i < Shared.Statistics.FIGURES_ID.length; i++) assertFalse(
			StatsPage.value(new Stats.Day(), i).isEmpty()
		);
		String was = Shared.Statistics.FIGURES_ID[0];
		Shared.Statistics.FIGURES_ID[0] = "breaths";
		try {
			StatsPage.value(new Stats.Day(), 0);
			fail();
		} catch (IllegalArgumentException e) {
			assertEquals("figure breaths", e.getMessage());
		} finally {
			Shared.Statistics.FIGURES_ID[0] = was;
		}
	}

	/** Its page says that they are off. */
	@Test
	public void turnedOff() throws Exception {
		start(1170);
		for (boolean on : new boolean[] { true, false }) {
			Store.prefs(k).edit().putBoolean(Stats.ON, on).commit();
			Reglages a = page();
			a.show(Reglages.MENU);
			java.lang.reflect.Field f = Reglages.class.getDeclaredField("menu");
			f.setAccessible(true);
			String all = Options.words((android.view.View) f.get(a));
			assertEquals(all, on, all.contains("sur cet appareil"));
		}
	}
}
