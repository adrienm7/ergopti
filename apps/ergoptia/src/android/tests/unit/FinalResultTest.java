package keyboard;

import java.io.File;
import java.nio.file.Files;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;
import org.junit.Assert;
import org.junit.Test;

/** What follows a final text, as on the computers, which replay the same final_result.cases.json. */
public class FinalResultTest {

	private static JSONObject rule(
		String trigger,
		String output,
		boolean auto,
		int priority,
		boolean isFinal,
		boolean exact
	) throws JSONException {
		return new JSONObject()
			.put("trigger", trigger)
			.put("replacement", output)
			.put("auto", auto)
			.put("word_start", true)
			.put("priority", priority)
			.put("final_result", isFinal)
			.put("case_sensitive", exact);
	}

	/** The text that the keys leave, each looking for its hotstring. */
	private static String typed(JSONArray rules, String keys) throws JSONException {
		Hotstrings all = new Hotstrings();
		for (int i = 0; i < rules.length(); i++) {
			JSONObject r = rules.getJSONObject(i);
			int flags =
				(r.optBoolean("word_start") ? Hotstrings.WORD : 0) |
				(r.optBoolean("auto") ? Hotstrings.AUTO : 0) |
				(r.optBoolean("case_sensitive") ? Hotstrings.STRICT : 0) |
				(r.optBoolean("final_result") ? Hotstrings.FINAL : 0);
			all.add(r.getString("trigger"), r.getString("replacement"), flags, r.getInt("priority"));
		}
		String text = "";
		for (char c : keys.toCharArray()) {
			String key = String.valueOf(c);
			Hotstrings.Edit announced = all.match(text, key),
				e = all.press(text, key);
			Assert.assertEquals(keys, announced == null ? null : announced.insert, e == null ? null : e.insert);
			text = e == null ? text + key : text.substring(0, text.length() - e.remove) + e.insert;
		}
		return text;
	}

	@Test
	public void everyStory() throws Exception {
		File cases = new File(System.getProperty("ergopti.typing"), "final_result.cases.json");
		JSONObject all = new JSONObject(new String(Files.readAllBytes(cases.toPath()), "UTF-8")),
			m = all.getJSONObject("matrix");
		JSONArray told = all.getJSONArray("vectors");
		Assert.assertTrue(told.length() >= 10);
		for (int i = 0; i < told.length(); i++) {
			JSONObject one = told.getJSONObject(i);
			String left = typed(one.getJSONArray("rules"), one.getString("typed"));
			Assert.assertEquals(one.getString("id"), one.getString("expect_screen"), left);
		}
		String trigger = m.getString("trigger");
		int played = 0;
		JSONArray outputs = m.getJSONArray("output"),
			ends = m.getJSONArray("end_char");
		// The two rules wait or not, and the case counts or not: eight ways.
		for (int way = 0; way < 8; way++) for (int o = 0; o < outputs.length(); o++) for (
			int k = 0;
			k < ends.length();
			k++
		) {
			String output = outputs.getString(o),
				end = ends.getString(k);
			JSONArray rules = new JSONArray()
				.put(rule(trigger, output, (way & 1) != 0, m.getInt("personal_priority"), true, (way & 2) != 0))
				.put(rule(trigger, m.getString("bundled"), (way & 4) != 0, m.getInt("bundled_priority"), false, false));
			Assert.assertEquals(rules.toString(), output + end, typed(rules, trigger + end));
			played++;
		}
		Assert.assertEquals(8 * 3 * 3, played);
	}

	/** A chain ends with the first final text, whichever link it is. */
	@Test
	public void aFinalTextEndsAChain() {
		for (int last = 0; last < 3; last++) {
			Hotstrings all = new Hotstrings();
			all.links = 4;
			String[] texts = { "ab", "cd", "ef", "gh" };
			for (int i = 0; i < 3; i++) all.add(
				texts[i],
				texts[i + 1],
				Hotstrings.WORD | (i == last ? Hotstrings.FINAL : 0),
				0
			);
			Hotstrings.Edit e = all.press("ab", " ");
			Assert.assertEquals(texts[last + 1] + " ", e.insert);
			Assert.assertEquals("ab ", e.restore);
			Assert.assertTrue(e.isFinal);
		}
	}

	/** A hotstring that keeps a text as it is ends the chain there. */
	@Test
	public void aKeptTextEndsAChain() {
		Hotstrings all = new Hotstrings();
		all.links = 4;
		all.add("ab", "cd", Hotstrings.WORD, 0);
		all.add("cd", "cd", Hotstrings.WORD, 0);
		Hotstrings.Edit e = all.press("ab", " ");
		Assert.assertEquals("cd ", e.insert);
		Assert.assertEquals("ab ", e.restore);
	}

	/** A longer hotstring that would take the space of the user ends the chain before a shorter one. */
	@Test
	public void aLongerOneThatTakesTheSpaceEndsAChain() {
		Hotstrings all = new Hotstrings();
		all.links = 4;
		all.add("ab", "cd", Hotstrings.WORD, 0);
		all.add("cd", "ef", Hotstrings.WORD, 0);
		all.add("cd ", "gh", Hotstrings.WORD | Hotstrings.AUTO, 0);
		Assert.assertEquals("cd ", all.press("ab", " ").insert);
	}
}
