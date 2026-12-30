package keyboard;

import java.util.Calendar;
import org.junit.Assert;
import org.junit.Test;

/** The hotstrings that write today's date, as the computers do: td★, dt★ and date★. */
public class DatesTest extends Bench {

	private static Calendar day(int year, int month, int date) {
		Calendar c = Calendar.getInstance();
		c.clear();
		c.set(year, month, date);
		return c;
	}

	private static String of(String before, Calendar day) {
		Hotstrings.Edit e = Dates.match(before, Hotstrings.MAGIC, day);
		return e == null ? null : before.substring(0, before.length() - e.remove) + e.insert;
	}

	@Test
	public void theThreeFormatsOfTheComputers() {
		Calendar d = day(2026, Calendar.DECEMBER, 27);
		Assert.assertEquals("Le 2026_12_27", of("Le td", d));
		Assert.assertEquals("Le 27/12/2026", of("Le dt", d));
		Assert.assertEquals("Le dimanche 27 décembre 2026", of("Le date", d));
		Calendar first = day(2027, Calendar.JANUARY, 4);
		Assert.assertEquals("04/01/2027", of("dt", first));
		Assert.assertEquals("lundi 4 janvier 2027", of("date", first));
		// A capital that opens a sentence still asks for the date.
		Assert.assertEquals("dimanche 27 décembre 2026", of("Date", d));
	}

	@Test
	public void onlyAWholeWordWithTheStar() {
		Calendar d = day(2026, Calendar.DECEMBER, 27);
		Assert.assertNull(of("update", d));
		Assert.assertNull(of("std", d));
		Assert.assertNull(Dates.match("date", " ", d));
		// The undo gives back what was typed, as for every hotstring.
		Hotstrings.Edit e = Dates.match("Date", Hotstrings.MAGIC, d);
		Assert.assertEquals("Date", e.restore);
		Assert.assertEquals("Date★", e.trigger);
	}

	@Test
	public void offUntilAskedThenTyped() throws Exception {
		start(1080);
		// Off, the star after a letter repeats it, as everywhere else.
		Assert.assertFalse(after("td★"), after("td★").contains("_"));
		Store.prefs(k).edit().putBoolean(Dates.ON, true).commit();
		String today = Dates.format("YYYY_MM_DD", Calendar.getInstance());
		Assert.assertTrue(after("td★"), after("td★").startsWith(today));
		// Turned off again, it writes no date.
		Store.prefs(k).edit().putBoolean(Dates.ON, false).commit();
		Assert.assertFalse(after("dt★").contains("/"));
	}
}
