package keyboard;

import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Iterator;
import java.util.List;
import org.json.JSONArray;
import org.json.JSONObject;
import org.junit.*;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.annotation.Config;

/** The texts of the application in the language of the phone: the cases both phones answer alike (languages_vectors.json). */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 34)
public class CatalogueTest {

	private JSONObject cases;

	@Before
	public void read() throws Exception {
		cases = new JSONObject(Store.text(new java.io.File(System.getProperty("ergopti.touch"), "languages_vectors.json")));
	}

	private static List<String> list(JSONArray a) throws Exception {
		List<String> l = new ArrayList<>();
		for (int i = 0; i < a.length(); i++) l.add(a.getString(i));
		return l;
	}

	@Test
	public void theApplicationSpeaksTheFirstLanguageOfThePhoneItKnows() throws Exception {
		String[] languages = list(cases.getJSONArray("languages")).toArray(new String[0]);
		JSONArray choices = cases.getJSONArray("choices");
		Assert.assertTrue(choices.length() > 10);
		for (int i = 0; i < choices.length(); i++) {
			JSONObject one = choices.getJSONObject(i);
			String made = Catalogue.language(languages, list(one.getJSONArray("phone")));
			Assert.assertEquals(one.toString(), one.getString("answer"), made);
		}
	}

	@Test
	public void eachLanguageCountsInItsOwnWay() throws Exception {
		JSONObject catalogues = cases.getJSONObject("catalogues");
		Assert.assertEquals(8, catalogues.length());
		for (Iterator<String> codes = catalogues.keys(); codes.hasNext(); ) {
			String code = codes.next();
			List<String> lines = list(catalogues.getJSONArray(code));
			Catalogue c = new Catalogue(String.join("\n", lines).getBytes(StandardCharsets.UTF_8));
			Assert.assertEquals(lines.get(1), c.text(0));
			JSONObject counts = cases.getJSONObject("counts").getJSONObject(code);
			for (Iterator<String> numbers = counts.keys(); numbers.hasNext(); ) {
				String n = numbers.next();
				Assert.assertEquals(code + " " + n, code + " " + counts.getString(n), c.text(1, Integer.parseInt(n)));
			}
		}
	}
}
