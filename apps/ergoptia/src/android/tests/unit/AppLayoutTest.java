package keyboard;

import java.nio.file.Files;
import java.nio.file.Paths;
import org.json.JSONArray;
import org.json.JSONObject;
import org.junit.Assert;
import org.junit.Test;

/** A layout of the library as the keyboard reads it, on the cases the iPhone and the shared core replay. */
public class AppLayoutTest extends Bench {

	private static JSONObject corpus() throws Exception {
		return new JSONObject(
			new String(
				Files.readAllBytes(Paths.get(System.getProperty("ergopti.corpus"), "layouts", "app_layout_vectors.json")),
				"UTF-8"
			)
		);
	}

	private static String text(JSONObject c, String name) throws org.json.JSONException {
		return c.isNull(name) ? null : c.getString(name);
	}

	@Test
	public void everyCase() throws Exception {
		JSONObject file = corpus();
		Layout l = Layout.parse("vectors", file.getJSONObject("layout").toString());
		StringBuilder wrong = new StringBuilder();
		int seen = 0;
		JSONArray values = file.getJSONArray("values");
		for (int i = 0; i < values.length(); i++, seen++) {
			JSONObject c = values.getJSONObject(i);
			String got = l.at(c.getString("code"), c.getInt("level"));
			if (!java.util.Objects.equals(got, text(c, "expected"))) wrong
				.append("\nvalue ")
				.append(c)
				.append(" gave ")
				.append(got);
		}
		JSONArray drawn = file.getJSONArray("drawn");
		for (int i = 0; i < drawn.length(); i++, seen++) {
			JSONObject c = drawn.getJSONObject(i);
			String got = l.show(text(c, "value"));
			if (!got.equals(c.getString("expected"))) wrong.append("\ndrawn ").append(c).append(" gave ").append(got);
		}
		JSONArray combined = file.getJSONArray("combined");
		for (int i = 0; i < combined.length(); i++, seen++) {
			JSONObject c = combined.getJSONObject(i);
			String got = l.combined(c.getString("dead"), c.getString("value"));
			if (!got.equals(c.getString("expected"))) wrong.append("\ncombined ").append(c).append(" gave ").append(got);
		}
		JSONArray after = file.getJSONArray("after");
		for (int i = 0; i < after.length(); i++, seen++) {
			JSONObject c = after.getJSONObject(i);
			String got = l.after(c.getString("dead"), c.getString("value"));
			if (!java.util.Objects.equals(got, text(c, "expected"))) wrong
				.append("\nafter ")
				.append(c)
				.append(" gave ")
				.append(got);
		}
		JSONArray layers = file.getJSONArray("layers");
		for (int i = 0; i < layers.length(); i++, seen++) {
			JSONObject c = layers.getJSONObject(i);
			if (l.layer(c.getString("dead")) != c.getBoolean("expected")) wrong.append("\nlayer ").append(c);
		}
		JSONArray wanted = file.getJSONArray("wanted");
		for (int i = 0; i < wanted.length(); i++, seen++) {
			JSONObject c = wanted.getJSONObject(i);
			if (l.wanted(c.getString("code")) != c.getBoolean("expected")) wrong.append("\nwanted ").append(c);
		}
		if (l.altgr != file.getBoolean("has_altgr")) wrong.append("\nhas_altgr gave ").append(l.altgr);
		Assert.assertEquals("cases that differ:" + wrong, "", wrong.toString());
		Assert.assertTrue("the corpus holds cases", seen > 40);
	}
}
