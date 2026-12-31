package keyboard;

import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.Iterator;
import java.util.List;
import java.util.Map;
import org.json.JSONArray;
import org.json.JSONObject;
import org.junit.Assert;
import org.junit.Test;

/** When a notification is due and what the live number says: the cases both phones replay. */
public class NoticesTest extends Bench {

	private static JSONObject vectors() throws Exception {
		Path file = Paths.get(
			System.getProperty("ergopti.packages"),
			"features/touch-keyboard/tests/common/unit/notice_vectors.json"
		);
		return new JSONObject(new String(Files.readAllBytes(file), "UTF-8"));
	}

	private static Map<String, Object> facts(JSONObject o) throws Exception {
		Map<String, Object> all = new HashMap<String, Object>();
		for (Iterator<String> i = o.keys(); i.hasNext(); ) {
			String name = i.next();
			all.put(name, o.get(name));
		}
		return all;
	}

	@Test
	public void eachComesWhenTheSharedCasesSay() throws Exception {
		JSONArray plans = vectors().getJSONArray("plans");
		Assert.assertTrue(plans.length() > 0);
		for (int i = 0; i < plans.length(); i++) {
			JSONObject c = plans.getJSONObject(i);
			List<Map<String, Object>> facts = new ArrayList<Map<String, Object>>();
			for (int k = 0; k < c.getJSONArray("facts").length(); k++) facts.add(
				facts(c.getJSONArray("facts").getJSONObject(k))
			);
			Map<String, Notices.Choice> on = new HashMap<String, Notices.Choice>();
			for (Iterator<String> k = c.getJSONObject("on").keys(); k.hasNext(); ) {
				String id = k.next();
				JSONObject o = c.getJSONObject("on").getJSONObject(id);
				on.put(id, new Notices.Choice(o.getInt("hour"), o.getString("days")));
			}
			Map<String, LocalDate> sent = new HashMap<String, LocalDate>();
			for (Iterator<String> k = c.getJSONObject("sent").keys(); k.hasNext(); ) {
				String id = k.next();
				sent.put(id, LocalDate.parse(c.getJSONObject("sent").getString(id)));
			}
			JSONArray got = new JSONArray();
			for (Notices.Due d : Notices.plan(facts, on, sent, c.getInt("most"), LocalDateTime.parse(c.getString("now"))))
				got.put(
					new JSONObject().put("id", d.id()).put("at", d.at.toString()).put("title", d.title).put("text", d.text)
				);
			Assert.assertEquals(c.getString("name"), lines(c.getJSONArray("due")), lines(got));
		}
	}

	private static String lines(JSONArray due) throws Exception {
		StringBuilder all = new StringBuilder();
		for (int i = 0; i < due.length(); i++) {
			JSONObject d = due.getJSONObject(i);
			all.append(d.getString("id") + " | " + d.getString("at") + " | " + d.getString("title") + " | ");
			all.append(d.getString("text")).append('\n');
		}
		return all.toString();
	}

	@Test
	public void theNumberChangesOnceASecondAndLeavesAfterASilence() throws Exception {
		JSONArray live = vectors().getJSONArray("live");
		Assert.assertTrue(live.length() > 0);
		for (int i = 0; i < live.length(); i++) {
			Live l = new Live();
			JSONArray looks = live.getJSONObject(i).getJSONArray("looks");
			for (int k = 0; k < looks.length(); k++) {
				JSONObject o = looks.getJSONObject(k);
				Assert.assertEquals(
					live.getJSONObject(i).getString("name") + " at " + o.getInt("at"),
					o.getInt("shown"),
					l.look(o.getLong("at"), o.getInt("speed"), o.getLong("key"))
				);
			}
		}
	}

	@Test
	public void theGraphForgetsTheOldestAndEndsWithTheNumber() {
		Live l = new Live();
		int most = Shared.Tuning.LIVE_SAMPLES;
		for (int i = 0; i <= most; i++) l.look(i * Shared.Tuning.LIVE_EVERY, 10 + i, i * Shared.Tuning.LIVE_EVERY);
		int[] past = l.past();
		Assert.assertEquals(most, past.length);
		Assert.assertEquals(11, past[0]);
		Assert.assertEquals(10 + most, past[most - 1]);
		l.look(most * Shared.Tuning.LIVE_EVERY + 1, 0, 0);
		Assert.assertEquals(0, l.past().length);
	}
}
