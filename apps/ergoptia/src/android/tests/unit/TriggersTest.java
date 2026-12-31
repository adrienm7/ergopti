package keyboard;

import ergopti.hotstrings.*;
import java.nio.file.*;
import java.util.*;
import org.json.*;
import org.junit.*;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.annotation.Config;

/** What an abbreviation meets and the ones proposed, as the editor of the computers and the iPhone say. */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 34)
public class TriggersTest {

	private JSONObject cases;
	private Triggers triggers;

	@Before
	public void open() throws Exception {
		cases = new JSONObject(
			new String(
				Files.readAllBytes(Paths.get(System.getProperty("ergopti.typing"), "trigger_advice.cases.json")),
				"UTF-8"
			)
		);
		triggers = new Triggers(
			cases.getString("ends"),
			Shared.Tuning.PROPOSALS_SHORTEST,
			Shared.Tuning.PROPOSALS_LONGEST,
			Shared.Tuning.PROPOSALS_MOST,
			Shared.Tuning.PROPOSALS_WORDS
		);
	}

	private static Exchange.Entry entry(JSONObject o) throws JSONException {
		return new Exchange.Entry(o.getString("trigger"), "x", o.getInt("flags"));
	}

	private static List<Exchange.Entry> others(JSONObject o) throws JSONException {
		List<Exchange.Entry> all = new ArrayList<>();
		JSONArray a = o.getJSONArray("others");
		for (int i = 0; i < a.length(); i++) all.add(entry(a.getJSONObject(i)));
		return all;
	}

	private static List<Integer> places(JSONObject o, String name) throws JSONException {
		List<Integer> all = new ArrayList<>();
		JSONArray a = o.optJSONArray(name);
		for (int i = 0; a != null && i < a.length(); i++) all.add(a.getInt(i));
		return all;
	}

	private static List<Integer> places(List<Exchange.Entry> found, List<Exchange.Entry> all) {
		List<Integer> places = new ArrayList<>();
		for (Exchange.Entry e : found) places.add(all.indexOf(e));
		return places;
	}

	@Test
	public void theLimitsAreThoseOfTheComputers() throws Exception {
		JSONObject limits = cases.getJSONObject("limits");
		Assert.assertEquals(limits.getInt("shortest"), Shared.Tuning.PROPOSALS_SHORTEST);
		Assert.assertEquals(limits.getInt("longest"), Shared.Tuning.PROPOSALS_LONGEST);
		Assert.assertEquals(limits.getInt("most"), Shared.Tuning.PROPOSALS_MOST);
		Assert.assertEquals(limits.getInt("words"), Shared.Tuning.PROPOSALS_WORDS);
	}

	@Test
	public void whatAnAbbreviationMeets() throws Exception {
		JSONArray all = cases.getJSONArray("analyses");
		Assert.assertTrue(all.length() > 25);
		for (int i = 0; i < all.length(); i++) {
			JSONObject x = all.getJSONObject(i);
			String id = x.getString("id");
			List<Exchange.Entry> others = others(x);
			Triggers.Met met = triggers.met(entry(x.getJSONObject("candidate")), others);
			Assert.assertEquals(id, places(x, "taken"), places(met.taken, others));
			Assert.assertEquals(id, places(x, "shorter"), places(met.shorter, others));
			Assert.assertEquals(id, places(x, "longer"), places(met.longer, others));
		}
	}

	@Test
	public void whatIsProposedForAText() throws Exception {
		JSONArray all = cases.getJSONArray("proposals");
		Assert.assertTrue(all.length() > 10);
		for (int i = 0; i < all.length(); i++) {
			JSONObject x = all.getJSONObject(i);
			List<String> said = new ArrayList<>(),
				told = new ArrayList<>();
			for (Triggers.Proposal p : triggers.proposals(x.getString("output"), x.getString("suffix"), others(x)))
				said.add(p.trigger + " " + p.isFree);
			JSONArray t = x.getJSONArray("triggers");
			for (int j = 0; j < t.length(); j++) told.add(
				t.getJSONObject(j).getString("trigger") + " " + t.getJSONObject(j).getBoolean("free")
			);
			Assert.assertEquals(x.getString("id"), told, said);
		}
	}

	@Test
	public void anEmptyOneTakesNothing() {
		List<Exchange.Entry> others = Collections.singletonList(new Exchange.Entry("", "x"));
		Assert.assertTrue(triggers.proposals("Hello", "", others).get(0).isFree);
	}
}
