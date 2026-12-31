package keyboard;

import ergopti.hotstrings.Exchange;
import java.nio.file.*;
import java.util.*;
import org.json.*;
import org.junit.*;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.RuntimeEnvironment;
import org.robolectric.annotation.Config;

/** The hotstrings of the user as both phones keep them (own_vectors.json, which says how each case reads). */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 34)
public class OwnHotstringsTest {

	@Test
	public void everyCaseOfThePhones() throws Exception {
		JSONArray cases = new JSONObject(
			new String(Files.readAllBytes(Paths.get(System.getProperty("ergopti.touch"), "own_vectors.json")), "UTF-8")
		).getJSONArray("cases");
		Assert.assertTrue(cases.length() > 13);
		for (int i = 0; i < cases.length(); i++) {
			JSONObject x = cases.getJSONObject(i);
			String from = x.getString("from");
			List<Exchange.Entry> own = Mine.read(from);
			List<String> told = new ArrayList<>();
			for (int j = 0; j < x.getJSONArray("own").length(); j++) {
				JSONObject one = x.getJSONArray("own").getJSONObject(j);
				told.add(one.getString("trigger") + "\t" + one.getString("output") + "\t" + one.getInt("flags"));
			}
			Assert.assertEquals(from, told, said(own));
			Assert.assertEquals(from, told, said(Mine.read(Mine.write(own))));
		}
	}

	private static List<String> said(List<Exchange.Entry> all) {
		List<String> l = new ArrayList<>();
		for (Exchange.Entry e : all) l.add(e.trigger + "\t" + e.output + "\t" + e.flags);
		return l;
	}

	/** Such an abbreviation is found like another once typed. */
	@Test
	public void anAbbreviationWithTheSignIsWritten() {
		android.content.Context c = RuntimeEnvironment.getApplication();
		Store.prefs(c).edit().putString("mine", "=>★ = ⇒\n").commit();
		Hotstrings.Entry found = null;
		for (Hotstrings.Entry e : Store.hotstrings(c).all) if ("⇒".equals(e.output)) found = e;
		Assert.assertNotNull(found);
		Assert.assertEquals("=>★", found.trigger);
	}
}
