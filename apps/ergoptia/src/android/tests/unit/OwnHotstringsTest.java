package keyboard;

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
		Assert.assertTrue(cases.length() > 8);
		for (int i = 0; i < cases.length(); i++) {
			JSONObject x = cases.getJSONObject(i);
			String from = x.getString("from");
			List<String[]> own = Mine.read(from);
			JSONArray read = new JSONArray();
			for (String[] one : own) read.put(new JSONArray(Arrays.asList(one)));
			Assert.assertEquals(from, x.getJSONArray("own").toString(), read.toString());
			Assert.assertEquals(from, x.optString("to", from), Mine.write(own));
			for (String[] one : own) Assert.assertFalse(one[0], Mine.cut(one[0]));
		}
	}

	/** Such an abbreviation is found like another once typed. */
	@Test
	public void anAbbreviationWithTheSignIsWritten() {
		android.content.Context c = RuntimeEnvironment.getApplication();
		Store.prefs(c).edit().putString("mine", "=>★ = ⇒\n").commit();
		Hotstrings.Entry found = null;
		for (Hotstrings.Entry e : Store.hotstrings(c, Store.families(c, null)).all) if ("⇒".equals(e.output)) found = e;
		Assert.assertNotNull(found);
		Assert.assertEquals("=>★", found.trigger);
	}

	/** Only a sign between two spaces would cut it when it is read again. */
	@Test
	public void whatWouldCutAnAbbreviation() {
		Assert.assertTrue(Mine.cut("a = b"));
		for (String fine : new String[] { "=", "=>", "a =", "= b", "a=b" }) Assert.assertFalse(fine, Mine.cut(fine));
	}
}
