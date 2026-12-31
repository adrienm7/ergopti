package keyboard;

import android.content.SharedPreferences;
import java.nio.file.Files;
import java.nio.file.Paths;
import java.util.Iterator;
import org.json.JSONArray;
import org.json.JSONObject;
import org.junit.Assert;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.RuntimeEnvironment;
import org.robolectric.annotation.Config;

/** The modes of the keyboard and its handles, by the cases the iOS keyboard replays too (ModesTests.swift). */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 34)
public class ModesTest {

	private static final int[] LEAST = { 7, 20, 8, 4, 13, 4, 4 };
	private static final String[] PARTS = { "postures", "modes", "gaps", "small", "resizes", "widths", "keys" };

	private static JSONArray cases(String part) throws Exception {
		String file =
			System.getProperty("ergopti.packages") + "/features/touch-keyboard/tests/common/unit/modes_vectors.json";
		JSONArray all = new JSONObject(new String(Files.readAllBytes(Paths.get(file)), "UTF-8")).getJSONArray(part);
		int at = java.util.Arrays.asList(PARTS).indexOf(part);
		Assert.assertTrue(part + ": " + all.length(), all.length() >= LEAST[at]);
		return all;
	}

	@Test
	public void theScreenTellsItsPosture() throws Exception {
		JSONArray all = cases("postures");
		for (int i = 0; i < all.length(); i++) {
			JSONObject x = all.getJSONObject(i);
			Posture got = Posture.of(x.getInt("width"), x.getInt("least"));
			Assert.assertEquals(x.getString("name"), x.getString("posture"), Shared.Modes.POSTURES_ID[got.ordinal()]);
		}
	}

	@Test
	public void eachPostureHasItsMode() throws Exception {
		SharedPreferences p = Store.prefs(RuntimeEnvironment.getApplication());
		JSONArray all = cases("modes");
		for (int i = 0; i < all.length(); i++) {
			JSONObject x = all.getJSONObject(i),
				stored = x.getJSONObject("stored");
			SharedPreferences.Editor e = p.edit().clear();
			for (Iterator<String> k = stored.keys(); k.hasNext(); ) {
				String end = k.next();
				e.putString(Stand.WHERE + end, stored.getString(end));
			}
			if (x.has("whole")) e.putBoolean(Mode.WHOLE_SETTING, x.getBoolean("whole"));
			if (x.has("cut")) e.putInt("gap" + Mode.NARROW.key, x.getInt("cut"));
			e.commit();
			Posture held = Posture.values()[
				java.util.Arrays.asList(Shared.Modes.POSTURES_ID).indexOf(x.getString("posture"))
			];
			Assert.assertEquals(x.getString("name"), x.getString("mode"), Modes.of(p, held));
		}
	}

	@Test
	public void halvesPartOnlyWhereTheirKeysStayLarge() throws Exception {
		JSONArray all = cases("gaps");
		for (int i = 0; i < all.length(); i++) {
			JSONObject x = all.getJSONObject(i);
			float got = Modes.gap(x.getDouble("width"), x.getDouble("columns"), x.getInt("cut"));
			Assert.assertEquals(x.getString("name"), x.getDouble("gap"), got, .001);
		}
		all = cases("small");
		for (int i = 0; i < all.length(); i++) {
			JSONObject x = all.getJSONObject(i);
			boolean got = Modes.small(x.getDouble("width"), x.getDouble("columns"));
			Assert.assertEquals(x.toString(), x.getBoolean("small"), got);
		}
	}

	@Test
	public void eachHandleKeepsToTheLimits() throws Exception {
		JSONArray all = cases("resizes");
		for (int i = 0; i < all.length(); i++) {
			JSONObject x = all.getJSONObject(i);
			JSONArray f = x.getJSONArray("from");
			Sizing got = new Sizing(f.getInt(0), f.getInt(1), f.getInt(2), f.getInt(3), f.getInt(4)).drag(
				java.util.Arrays.asList(Shared.Modes.HANDLES_ID).indexOf(x.getString("handle")),
				x.getDouble("by"),
				x.getDouble("rows"),
				x.getDouble("room")
			);
			JSONArray to = new JSONArray(new int[] { got.height, got.width, got.hand, got.side, got.below });
			Assert.assertEquals(x.getString("name"), x.getJSONArray("to").toString(), to.toString());
		}
		all = cases("widths");
		for (int i = 0; i < all.length(); i++) {
			JSONObject x = all.getJSONObject(i);
			int got = Sizing.across(x.getDouble("from"), x.getDouble("by"), x.getDouble("most"));
			Assert.assertEquals(x.toString(), x.getInt("to"), got);
		}
		all = cases("keys");
		for (int i = 0; i < all.length(); i++) {
			JSONObject x = all.getJSONObject(i);
			int got = Sizing.keys(x.getDouble("from"), x.getDouble("by"), x.getDouble("usual"));
			Assert.assertEquals(x.toString(), x.getInt("to"), got);
		}
	}

	/** The page of the sizes shows wide screens one way or the other: those that chose a mode follow, a hand stays a hand. */
	@Test
	public void aWideScreenShownTheOtherWay() {
		SharedPreferences p = Store.prefs(RuntimeEnvironment.getApplication());
		p.edit().clear().putString("standFlat", Modes.THUMBS).putString("standOpen", Modes.LEFT).commit();
		Assert.assertEquals("two hands behind the hand", Mode.SPLIT, Mode.now(p, Posture.UNFOLDED));
		Mode.NARROW.use(p);
		Assert.assertEquals("a narrow screen has one way", Mode.SPLIT, Mode.now(p, Posture.LYING));
		Mode.WHOLE.use(p);
		Assert.assertEquals(Modes.STANDARD, Modes.of(p, Posture.LYING));
		Assert.assertEquals(Modes.LEFT, Modes.of(p, Posture.UNFOLDED));
		Assert.assertEquals(Mode.WHOLE, Mode.now(p, Posture.UNFOLDED));
		Mode.SPLIT.use(p);
		Assert.assertEquals(Modes.THUMBS, Modes.of(p, Posture.LYING));
		Assert.assertEquals(Mode.SPLIT, Mode.now(p, Posture.UNFOLDED));
		Assert.assertEquals(Mode.NARROW, Mode.now(p, Posture.UPRIGHT));
	}
}
