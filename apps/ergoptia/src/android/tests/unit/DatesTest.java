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

	/** The cases of the computers and of the iPhone (date_vectors.json). */
	@Test
	public void everyCaseOfTheComputers() throws Exception {
		org.json.JSONArray cases = new org.json.JSONObject(
			new String(
				java.nio.file.Files.readAllBytes(
					java.nio.file.Paths.get(System.getProperty("ergopti.corpus"), "dynamic_hotstrings", "date_vectors.json")
				),
				"UTF-8"
			)
		).getJSONArray("cases");
		Assert.assertTrue(cases.length() > 0);
		for (int i = 0; i < cases.length(); i++) {
			org.json.JSONObject c = cases.getJSONObject(i);
			org.json.JSONArray d = c.getJSONArray("day");
			Assert.assertEquals(
				c.toString(),
				c.isNull("after") ? null : c.getString("after"),
				of(c.getString("before"), day(d.getInt(0), d.getInt(1) - 1, d.getInt(2)))
			);
		}
	}

	@Test
	public void onlyTheStarAndACapitalToo() {
		Calendar d = day(2026, Calendar.DECEMBER, 27);
		// A capital that opens a sentence still asks for the date.
		Assert.assertEquals("dimanche 27 décembre 2026", of("Date", d));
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
