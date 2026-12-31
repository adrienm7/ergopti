package keyboard;

import java.io.File;
import java.io.IOException;
import java.nio.file.Files;
import java.util.Iterator;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;
import org.junit.Assert;
import org.junit.Test;

/** The .keylayout files that every phone reads alike, or refuses (keylayout_vectors.json, which says how a case reads). */
public class KeylayoutCasesTest extends Bench {

	/** The template with the parts of a case, else the usual ones; a part may hold others. */
	private static String file(JSONObject all, JSONObject parts) throws JSONException {
		String file = all.getString("template"),
			before;
		do {
			before = file;
			for (Iterator<String> i = all.getJSONObject("parts").keys(); i.hasNext(); ) {
				String part = i.next();
				file = file.replace("{" + part + "}", parts.optString(part, all.getJSONObject("parts").getString(part)));
			}
		} while (!before.equals(file));
		return file;
	}

	private static void holds(String name, JSONObject expected, JSONObject found) throws JSONException {
		if (expected == null) return;
		for (Iterator<String> i = expected.keys(); i.hasNext(); ) {
			String key = i.next();
			Object one = found.opt(key);
			if (expected.isNull(key)) Assert.assertNull(name + ": " + key, one);
			else Assert.assertEquals(name + ": " + key, KeylayoutTest.text(expected.get(key)), KeylayoutTest.text(one));
		}
	}

	@Test
	public void everyFile() throws Exception {
		File cases = new File(System.getProperty("ergopti.touch"), "keylayout_vectors.json");
		JSONObject all = new JSONObject(new String(Files.readAllBytes(cases.toPath()), "UTF-8"));
		JSONArray list = all.getJSONArray("cases");
		Assert.assertTrue(list.length() > 40);
		for (int i = 0; i < list.length(); i++) {
			JSONObject one = list.getJSONObject(i);
			String name = one.getString("name");
			byte[] file = file(all, one.getJSONObject("parts")).getBytes("UTF-8");
			if (one.optBoolean("refused")) {
				IOException why = Assert.assertThrows(name, IOException.class, () -> Keylayout.read(file));
				Assert.assertNotNull(name, why.getMessage());
				continue;
			}
			JSONObject read = Keylayout.read(file);
			if (one.has("title")) Assert.assertEquals(name, one.getString("title"), read.getString("name"));
			holds(name, one.optJSONObject("rows"), read.getJSONObject("rows"));
			holds(name, one.optJSONObject("dead"), read.getJSONObject("dead"));
		}
	}
}
