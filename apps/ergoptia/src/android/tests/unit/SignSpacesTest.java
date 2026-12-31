package keyboard;

import java.io.File;
import java.nio.file.Files;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;
import org.junit.Assert;
import org.junit.Test;

/** The no-break spaces beside the signs of French, as on the computers, which replay the same typography.cases.json. */
public class SignSpacesTest {

	private static String with(String text, SignSpaces.Edit e) {
		Assert.assertTrue(text + " ends with " + e.erase, text.endsWith(e.erase));
		return text.substring(0, text.length() - e.erase.length()) + e.insert;
	}

	/** The text that the keys leave; the file says what the three commands among them are. */
	private static String typed(String keys, String apart) {
		SignSpaces signs = new SignSpaces();
		SignSpaces.Edit last = null;
		String text = "";
		for (int i = 0; i < keys.length(); ) {
			String key = keys.substring(i, i + Character.charCount(keys.codePointAt(i)));
			i += key.length();
			if (key.equals("⏸")) continue;
			if (key.equals("⎋")) {
				signs.forget();
				last = null;
			} else if (key.equals("⌫")) {
				boolean undoes = last != null;
				text = undoes ? with(text, new SignSpaces.Edit(last.insert, last.erase)) : text.substring(0, text.length() - 1);
				if (undoes) signs.undone(text);
				else signs.erased();
				last = null;
			} else {
				SignSpaces.Edit back = signs.settles(text, key);
				text = (back == null ? text : with(text, back)) + key;
				last = back == null && SignSpaces.reads(key) ? signs.after(text, apart) : null;
				if (last != null) text = with(text, last);
			}
		}
		return text;
	}

	/** Whether a case has the spaces of French, of France or of Canada, and nothing else of the typography. */
	private static boolean ours(JSONObject settings) throws JSONException {
		if (settings == null || !settings.optBoolean("spaces")) return false;
		for (String other : new String[] { "apostrophe", "quotes", "ellipsis", "dashes" }) {
			if (settings.optBoolean(other, true)) return false;
		}
		return true;
	}

	@Test
	public void everyCaseOfTheComputers() throws Exception {
		File cases = new File(System.getProperty("ergopti.typing"), "typography.cases.json");
		JSONObject all = new JSONObject(new String(Files.readAllBytes(cases.toPath()), "UTF-8"));
		JSONArray told = all.getJSONArray("vectors");
		int played = 0,
			canadian = 0;
		for (int i = 0; i < told.length(); i++) {
			JSONObject one = told.getJSONObject(i);
			if (!ours(one.optJSONObject("settings"))) continue;
			String country = one.getJSONObject("settings").optString("language", "fr");
			String apart = country.equals("fr-CA") ? Apart.CANADIAN : Apart.FRENCH;
			if (country.equals("fr-CA")) canadian++;
			played++;
			Assert.assertEquals(one.getString("name"), one.getString("screen"), typed(one.getString("typed"), apart));
		}
		Assert.assertTrue("" + played, played > 20);
		Assert.assertTrue("" + canadian, canadian > 3);
		for (String group : new String[] { "neutral", "correct" }) {
			JSONArray texts = all.getJSONArray(group);
			Assert.assertTrue(group, texts.length() > 0);
			for (int i = 0; i < texts.length(); i++) {
				Assert.assertEquals(texts.getString(i), typed(texts.getString(i), Apart.FRENCH));
			}
		}
	}

	/** What the bar writes comes without a key: the sign before it is settled no more. */
	@Test
	public void theTextChangedMeanwhile() {
		SignSpaces signs = new SignSpaces();
		Assert.assertNotNull(signs.after("oui ?", Apart.FRENCH));
		Assert.assertNull(signs.settles("non", "v"));
	}

	/** Only the phones know the language of each sentence. */
	@Test
	public void theSignsOfTheLanguageOnly() {
		Assert.assertEquals("oui! non\u00a0: «\u00a0la\u00a0»", typed("oui! non : « la »", Apart.CANADIAN));
		Assert.assertEquals("yes ! no: « so » ", typed("yes ! no: « so » ", ""));
	}
}
