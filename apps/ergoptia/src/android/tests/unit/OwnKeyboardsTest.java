package keyboard;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;
import org.junit.Assert;
import org.junit.Test;

/** The keyboards of a user, by the cases both phones replay (keyboards_vectors.json, which says how each line reads). */
public class OwnKeyboardsTest extends Bench {

	private static JSONArray cases(String list, int least) throws Exception {
		JSONArray r = ExtrasTest.shared("keyboards_vectors.json", list);
		Assert.assertTrue(list, r.length() >= least);
		return r;
	}

	private static OwnKeyboards.One one(String line) {
		String[] f = line.split(" ", 4);
		List<String> languages = f[2].equals("-") ? new ArrayList<String>() : Arrays.asList(f[2].split("[+]"));
		return new OwnKeyboards.One(f[0], f[1], languages, f.length < 4 ? null : f[3]);
	}

	private static String line(OwnKeyboards.One k) {
		String languages = k.languages.isEmpty() ? "-" : String.join("+", k.languages);
		return k.id + " " + k.layout + " " + languages + (k.name == null ? "" : " " + k.name);
	}

	/** Written then read, so that each case also tries what is stored. */
	private static OwnKeyboards list(JSONArray lines) throws Exception {
		OwnKeyboards r = OwnKeyboards.first("x", new ArrayList<String>());
		r.all.clear();
		for (int i = 0; i < lines.length(); i++) r.all.add(one(lines.getString(i)));
		return OwnKeyboards.read(r.text());
	}

	private static String lines(OwnKeyboards l) {
		List<String> r = new ArrayList<String>();
		for (OwnKeyboards.One k : l.all) r.add(line(k));
		return new JSONArray(r).toString();
	}

	private static List<String> texts(JSONArray a) throws JSONException {
		List<String> r = new ArrayList<String>();
		for (int i = 0; a != null && i < a.length(); i++) r.add(a.getString(i));
		return r;
	}

	/** What is asked of a keyboard that is gone changes nothing, but giving it something is a fault. */
	@Test
	public void oneThatIsGoneIsLeftAlone() {
		OwnKeyboards all = OwnKeyboards.first("azerty", Arrays.asList("fr"));
		all.add("bepo", Arrays.asList("fr"));
		String before = lines(all);
		Assert.assertEquals("k2", all.remove("k9", "k2"));
		all.move("k9", 0);
		Assert.assertEquals(before, lines(all));
		try {
			all.change(new OwnKeyboards.One("k9", "bepo", Arrays.asList("fr"), null));
			Assert.fail("a keyboard that is gone was changed");
		} catch (IllegalArgumentException e) {
			Assert.assertEquals("k9", e.getMessage());
		}
	}

	/** A list as text() never writes it. */
	@Test
	public void aListNoOneWroteIsRefused() {
		String one = "{\"id\":\"k%d\",\"layout\":\"%s\",\"languages\":[]}";
		StringBuilder many = new StringBuilder(String.format(one, 1, "azerty"));
		for (int i = 2; i <= Shared.Keyboards.MOST + 1; i++) many.append(',').append(String.format(one, i, "azerty"));
		String fine = String.format(one, 1, "azerty");
		for (String text : new String[] {
			"[" + many + "]",
			"[" + String.format(one, 1, "") + "]",
			"[" + fine + "," + fine + "]",
			"[" + fine.replace("k1", "K 1") + "]",
			"[" + fine.replace("}", ",\"name\":\"\"}") + "]",
		})
			try {
				OwnKeyboards.read(text);
				Assert.fail(text);
			} catch (JSONException e) {
				Assert.assertTrue(e.getMessage(), e.getMessage().startsWith("keyboards: "));
			}
	}

	@Test
	public void whatIsStoredIsReadOrRefused() throws Exception {
		JSONArray all = cases("texts", 15);
		for (int i = 0; i < all.length(); i++) {
			JSONObject x = all.getJSONObject(i);
			String made;
			try {
				made = lines(OwnKeyboards.read(x.getString("text")));
			} catch (JSONException e) {
				made = null;
			}
			Assert.assertEquals(x.toString(), x.isNull("list") ? null : x.getJSONArray("list").toString(), made);
		}
	}

	@Test
	public void theListChangesOneActAtATime() throws Exception {
		JSONArray all = cases("steps", 16);
		for (int i = 0; i < all.length(); i++) {
			JSONObject x = all.getJSONObject(i);
			OwnKeyboards l = list(x.getJSONArray("from"));
			String now = x.getString("now"),
				id = x.optString("id"),
				act = x.getString("act"),
				made;
			try {
				if (act.equals("next")) now = l.after(now, 1).id;
				else if (act.equals("previous")) now = l.after(now, -1).id;
				else if (act.equals("add")) l.add(x.getString("layout"), texts(x.getJSONArray("languages")));
				else if (act.equals("copy")) l.copy(id);
				else if (act.equals("remove")) now = l.remove(id, now);
				else if (act.equals("move")) l.move(id, x.getInt("place"));
				else if (act.equals("change")) l.change(
					new OwnKeyboards.One(id, x.getString("layout"), texts(x.getJSONArray("languages")), null)
				);
				else throw new AssertionError(act);
				made = lines(l) + now;
			} catch (IllegalStateException e) {
				made = null;
			}
			Assert.assertEquals(x.toString(), x.isNull("to") ? null : x.getJSONArray("to") + x.getString("then"), made);
		}
	}

	@Test
	public void aFieldGetsTheKeyboardOfItsApplication() throws Exception {
		JSONArray all = cases("used", 5);
		for (int i = 0; i < all.length(); i++) {
			JSONObject x = all.getJSONObject(i);
			OwnKeyboards l = list(x.getJSONArray("list"));
			String now = x.getString("now"),
				app = x.getString("app");
			Assert.assertEquals(x.toString(), x.getString("id"), l.used(now, app).id);
			Assert.assertEquals(x.toString(), x.getString("layout"), l.layout(now, app));
		}
	}

	@Test
	public void aKeyboardIsShownAndSaid() throws Exception {
		JSONArray all = cases("titles", 3);
		for (int i = 0; i < all.length(); i++) {
			JSONObject x = all.getJSONObject(i);
			OwnKeyboards.One k = one(x.getString("keyboard"));
			Assert.assertEquals(x.getString("shown"), k.title(x.getString("layout")));
			Assert.assertEquals(x.getString("said"), k.said(x.getString("layout"), texts(x.getJSONArray("names"))));
		}
	}

	@Test
	public void aHeldSpaceBarShowsThemAndAFingerTakesOne() throws Exception {
		JSONArray all = cases("above", 6);
		for (int i = 0; i < all.length(); i++) {
			JSONObject x = all.getJSONObject(i);
			OwnKeyboards.Above a = list(x.getJSONArray("list")).above(x.getString("now"), x.getInt("rows"));
			List<String> ids = new ArrayList<String>();
			for (OwnKeyboards.One k : a.shown) ids.add(k.id);
			Assert.assertEquals(x.toString(), texts(x.getJSONArray("shown")), ids);
			Assert.assertEquals(x.toString(), x.getBoolean("all"), a.all);
		}
		JSONArray over = cases("over", 8);
		for (int i = 0; i < over.length(); i++) {
			JSONObject x = over.getJSONObject(i);
			Assert.assertEquals(x.toString(), x.optInt("row", -1), OwnKeyboards.row(x.getDouble("up"), x.getInt("rows")));
		}
	}

	@Test
	public void aLanguageMayNeedAWayToWriteOfItsOwn() throws Exception {
		JSONArray known = cases("languages", 3);
		String[] ids = new String[known.length()],
			how = new String[known.length()];
		for (int i = 0; i < ids.length; i++) {
			ids[i] = known.getJSONObject(i).getString("id");
			how[i] = known.getJSONObject(i).getString("input");
		}
		JSONArray all = cases("inputs", 6);
		for (int i = 0; i < all.length(); i++) {
			JSONObject x = all.getJSONObject(i);
			Assert.assertEquals(x.toString(), texts(x.getJSONArray("inputs")), one(x.getString("keyboard")).inputs(ids, how));
		}
	}

	@Test
	public void everyLanguageOfTheKeyboardsHasItsWayToWrite() {
		String[] ids = Shared.Keyboards.LANGUAGES_ID;
		Assert.assertEquals(Languages.ALL.length, ids.length);
		for (int i = 0; i < ids.length; i++) Assert.assertEquals(Languages.ALL[i][0], ids[i]);
	}

	@Test
	public void whatIsOfALanguageFollowsTheKeyboard() throws Exception {
		JSONArray all = cases("accents", 7);
		for (int i = 0; i < all.length(); i++) {
			JSONObject x = all.getJSONObject(i);
			Assert.assertEquals(
				x.getString("first"),
				OwnKeyboards.accents(x.getString("usual"), texts(x.getJSONArray("languages")))
			);
		}
		all = cases("serves", 5);
		for (int i = 0; i < all.length(); i++) {
			JSONObject x = all.getJSONObject(i);
			List<String> languages = x.isNull("languages") ? null : texts(x.getJSONArray("languages"));
			Assert.assertEquals(
				x.toString(),
				x.getBoolean("serves"),
				OwnKeyboards.serves(x.getString("language"), languages)
			);
		}
	}
}
