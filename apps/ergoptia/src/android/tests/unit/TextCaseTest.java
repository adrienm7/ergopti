package keyboard;

import java.nio.file.Files;
import java.nio.file.Paths;
import java.util.HashMap;
import java.util.Map;
import org.json.JSONArray;
import org.json.JSONObject;
import org.junit.Assert;
import org.junit.Test;

/** Capitals and small letters, and Shift held on a word, on the cases the computers and the iPhone replay. */
public class TextCaseTest extends Bench {

	private static final String[] FIELDS = { "upper", "lower", "next" };

	private static String cased(String field, String s) {
		if (field.equals("upper")) return Hotstrings.upper(s);
		if (field.equals("lower")) return Hotstrings.lower(s);
		return Words.recased(s);
	}

	@Test
	public void everyCase() throws Exception {
		JSONObject file = new JSONObject(
			new String(
				Files.readAllBytes(Paths.get(System.getProperty("ergopti.corpus"), "text_case", "vectors.json")),
				"UTF-8"
			)
		);
		// What the phones give today where it is not the shared rule: each must still be so, the list only shrinks.
		Map<String, String> today = new HashMap<String, String>();
		JSONArray differences = file.getJSONArray("phone_differences");
		for (int i = 0; i < differences.length(); i++) {
			JSONObject d = differences.getJSONObject(i);
			today.put(d.getString("id") + " " + d.getString("field"), d.getString("today"));
		}
		JSONArray vectors = file.getJSONArray("vectors");
		StringBuilder wrong = new StringBuilder();
		int used = 0;
		for (int i = 0; i < vectors.length(); i++) {
			JSONObject v = vectors.getJSONObject(i);
			for (String field : FIELDS) {
				String key = v.getString("id") + " " + field,
					expected = today.containsKey(key) ? today.remove(key) : v.getString(field),
					got = cased(field, v.getString("input"));
				if (!got.equals(expected)) wrong
					.append("\n")
					.append(key)
					.append(": ")
					.append(got)
					.append(", not ")
					.append(expected);
			}
			used++;
		}
		Assert.assertEquals("cases that differ:" + wrong, "", wrong.toString());
		Assert.assertTrue("phone_differences names no vector: " + today.keySet(), today.isEmpty());
		Assert.assertTrue("the corpus holds cases", used >= 12);
	}
}
