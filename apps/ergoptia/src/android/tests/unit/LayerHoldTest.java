package keyboard;

import java.nio.file.Files;
import java.nio.file.Paths;
import java.util.ArrayList;
import java.util.List;
import org.json.JSONArray;
import org.json.JSONObject;
import org.junit.Assert;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.annotation.Config;

/** A key held to open a layer, by the cases iOS replays too (LayerHoldTests.swift). */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 34)
public class LayerHoldTest {

	private final List<String> does = new ArrayList<String>();
	private long now;

	private final LayerHold.Host host = new LayerHold.Host() {
		public void opens() {
			does.add(now + " opens");
		}

		public void acts(int finger) {
			does.add(now + " acts " + finger);
		}

		public void closes() {
			does.add(now + " closes");
		}

		public void taps() {
			does.add(now + " taps");
		}

		public void types(int finger) {
			does.add(now + " types " + finger);
		}
	};

	@Test
	public void theSharedCases() throws Exception {
		String file =
			System.getProperty("ergopti.packages") + "/features/touch-keyboard/tests/common/unit/layer_hold_vectors.json";
		JSONObject all = new JSONObject(new String(Files.readAllBytes(Paths.get(file)), "UTF-8"));
		JSONArray cases = all.getJSONArray("cases");
		Assert.assertTrue("" + cases.length(), cases.length() >= 13);
		for (int i = 0; i < cases.length(); i++) {
			JSONObject x = cases.getJSONObject(i);
			does.clear();
			LayerHold hold = null;
			JSONArray events = x.getJSONArray("events");
			for (int e = 0; e < events.length(); e++) {
				long at = events.getJSONArray(e).getLong(0);
				String[] what = events.getJSONArray(e).getString(1).split(" ");
				// The clock of the keyboard, between what the fingers do.
				while (hold != null && hold.next() < at) {
					now = hold.next();
					hold.at(now);
				}
				now = at;
				if (what[0].equals("down")) hold = new LayerHold(host, at, all.getInt("delay"), all.getInt("overlap"));
				else if (what[0].equals("slide")) hold.slides(at);
				else if (what[0].equals("land")) hold.lands(Integer.parseInt(what[1]), at);
				else if (what[0].equals("lift")) hold.lifts(Integer.parseInt(what[1]), at);
				else hold.ends(at);
			}
			List<String> wanted = new ArrayList<String>();
			for (int d = 0; d < x.getJSONArray("does").length(); d++) wanted.add(x.getJSONArray("does").getString(d));
			Assert.assertEquals(x.getString("name"), wanted, does);
			Assert.assertEquals(x.getString("name"), LayerHold.NEVER, hold.next());
		}
	}
}
