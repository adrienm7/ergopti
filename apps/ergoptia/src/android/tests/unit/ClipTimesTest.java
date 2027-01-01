package keyboard;

import static org.junit.Assert.*;

import java.util.TimeZone;
import org.junit.*;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.annotation.Config;

/**
 * The days the page of copied texts writes, on a clock the test sets: a suite that read the real one met the day of
 * this year only outside the first days of January.
 */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 34)
public class ClipTimesTest {

	private static final long DAY = 24L * 60 * 60 * 1000;
	/** Thursday 15 May 2025, 10:00 UTC. */
	private static final long MAY = 1747303200000L;
	/** Friday 1 January 2027, 10:00 UTC: the day before yesterday is of another year. */
	private static final long NEW_YEAR = 1798797600000L;

	private final ClipTimes.Clock real = ClipTimes.clock;
	private final TimeZone zone = TimeZone.getDefault();

	@Before
	public void open() {
		TimeZone.setDefault(TimeZone.getTimeZone("UTC"));
	}

	@After
	public void close() {
		ClipTimes.clock = real;
		TimeZone.setDefault(zone);
	}

	@Test
	public void aDayOfThisYearIsWrittenWithoutItsYear() {
		ClipTimes.clock = () -> MAY;
		assertEquals("Aujourd’hui", ClipTimes.day(MAY - 9 * 60 * 60 * 1000));
		assertEquals("Hier", ClipTimes.day(MAY - DAY));
		assertEquals("Lundi 12 mai", ClipTimes.day(MAY - 3 * DAY));
	}

	@Test
	public void aDayOfAnotherYearIsWrittenWithIt() {
		ClipTimes.clock = () -> NEW_YEAR;
		assertEquals("Hier", ClipTimes.day(NEW_YEAR - DAY));
		assertEquals("Mardi 29 décembre 2026", ClipTimes.day(NEW_YEAR - 3 * DAY));
	}
}
