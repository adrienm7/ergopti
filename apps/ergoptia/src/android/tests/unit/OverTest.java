package keyboard;

import java.nio.file.Files;
import java.nio.file.Paths;
import java.util.List;
import org.json.JSONArray;
import org.json.JSONObject;
import org.junit.Assert;
import org.junit.Test;
import org.robolectric.annotation.Config;
import org.robolectric.shadows.ShadowLooper;

/** The digits and the signs over the letters, by the cases iOS replays too (OverTests.swift), then on the keyboard. */
@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
public class OverTest extends Bench {

	private static JSONArray cases(String part, int least) throws Exception {
		String file =
			System.getProperty("ergopti.packages") + "/features/touch-keyboard/tests/common/unit/over_vectors.json";
		JSONArray all = new JSONObject(new String(Files.readAllBytes(Paths.get(file)), "UTF-8")).getJSONArray(part);
		Assert.assertTrue(part + ": " + all.length(), all.length() >= least);
		return all;
	}

	private static float[] floats(JSONArray a) throws Exception {
		float[] r = new float[a.length()];
		for (int i = 0; i < r.length; i++) r[i] = (float) a.getDouble(i);
		return r;
	}

	@Test
	public void theSharedCases() throws Exception {
		JSONArray all = cases("signs", 10);
		for (int i = 0; i < all.length(); i++) {
			JSONObject x = all.getJSONObject(i);
			String wanted = x.isNull("over") ? null : x.getString("over");
			Assert.assertEquals(
				x.toString(),
				wanted,
				Over.of(x.getString("code"), x.getBoolean("digits"), x.getBoolean("marks"))
			);
		}
		all = cases("slides", 5);
		List<String> writes = java.util.Arrays.asList("", "shift", "altgr", "over");
		for (int i = 0; i < all.length(); i++) {
			JSONObject x = all.getJSONObject(i);
			Assert.assertEquals(
				x.toString(),
				writes.indexOf(x.getString("writes")),
				Over.slide(x.getBoolean("up"), x.getBoolean("over"), x.getBoolean("altgr"))
			);
		}
		all = cases("rises", 8);
		for (int i = 0; i < all.length(); i++) {
			JSONObject x = all.getJSONObject(i);
			Assert.assertEquals(
				x.getString("name"),
				x.getBoolean("rises"),
				Over.rises(x.getString("code"), floats(x.getJSONArray("x")), floats(x.getJSONArray("y")))
			);
		}
	}

	private void open(String... on) throws Exception {
		start(1170);
		android.content.SharedPreferences.Editor e = Store.prefs(k).edit().putBoolean("caps", false);
		for (String id : on) e.putBoolean(id, true);
		e.commit();
		ShadowLooper.idleMainLooper();
		lay();
		v.shift = 0;
	}

	/** Slides on a key, by so many rows downwards. */
	private void slide(String code, float rows) throws Exception {
		float[] p = at(0, code);
		float h = (float) g("rowH");
		ev(0, p[0], p[1]);
		for (int i = 1; i <= 4; i++) ev(2, p[0], p[1] + (rows * h * i) / 4);
		ev(1, p[0], p[1] + rows * h);
		lay();
	}

	private boolean hasDigits() throws Exception {
		for (Board.Key q : ((Board) g("board")).keys) if ("Digit5".equals(q.code) || "5".equals(q.code)) return true;
		return false;
	}

	/** Their row goes back to the screen, the slide writes the digit, and the capital goes down where nothing else is. */
	@Test
	public void theDigitsLeaveTheirRowForTheLetters() throws Exception {
		open();
		Assert.assertTrue(hasDigits());
		int before = v.getHeight();
		open(Over.DIGITS);
		Assert.assertFalse(hasDigits());
		Assert.assertTrue(v.getHeight() < before);
		shot(fr, "over_digits");
		slide("KeyQ", -1);
		slide("KeyP", -1);
		eq("10");
		// Elsewhere, a slide does nothing that was not asked for.
		slide("KeyA", -1);
		String letter = ((Layout) g("layout")).at("KeyA", 0);
		eq("10" + letter);
	}

	@Test
	public void theSignsStandOverTheOtherRows() throws Exception {
		open(Over.DIGITS, Over.SIGNS);
		shot(fr, "over_signs");
		slide("KeyA", -1);
		slide("KeyM", -1);
		eq("@/");
		Layout l = (Layout) g("layout");
		k.f.e.clear();
		v.shift = 0;
		slide("KeyA", 1);
		String altgr = l.at("KeyA", 2);
		eq(altgr == null ? Hotstrings.upper(l.at("KeyA", 0)) : altgr);
	}

	/** What the key shows is under the finger as soon as it is held. */
	@Test
	public void aLongPressGivesItFirst() throws Exception {
		open(Over.DIGITS);
		float[] p = at(0, "KeyE");
		ev(0, p[0], p[1]);
		ShadowLooper.idleMainLooper(KeyboardView.HOLD_MS + 50, java.util.concurrent.TimeUnit.MILLISECONDS);
		ev(1, p[0], p[1]);
		eq("3");
	}

	/** While words are drawn, a finger that only goes up writes the digit, and a word never writes one. */
	@Test
	public void aDrawnWordNeverWritesADigit() throws Exception {
		open(Over.DIGITS, Over.SIGNS, Drawn.ON);
		ready();
		slide("KeyE", -1);
		eq("3");
		k.f.e.clear();
		// Through the keys of a word: from the second row to the first one, then aside.
		for (String[] way : new String[][] {
			{ "KeyA", "KeyQ" },
			{ "KeyQ", "KeyW" },
			{ "KeyE", "KeyD", "KeyE", "KeyR" },
		}) {
			float[] a = at(0, way[0]);
			ev(0, a[0], a[1]);
			for (int i = 1; i < way.length; i++) {
				float[] b = at(0, way[i]);
				for (int s = 1; s <= 8; s++) ev(2, a[0] + ((b[0] - a[0]) * s) / 8, a[1] + ((b[1] - a[1]) * s) / 8);
				a = b;
			}
			ev(1, a[0], a[1]);
			lay();
			Assert.assertFalse(k.f.e.toString(), k.f.e.toString().matches(".*[0-9@#&].*"));
		}
	}
}
