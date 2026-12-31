package keyboard;

import java.util.Arrays;
import java.util.HashMap;
import java.util.Iterator;
import java.util.List;
import java.util.Map;
import org.json.JSONArray;
import org.json.JSONObject;
import org.junit.Assert;
import org.junit.Test;
import org.robolectric.RuntimeEnvironment;

/** What both phones do of a vibration, of a sound and of the events that meet: the cases of feedback_vectors.json. */
public class FeedbackVectorsTest extends Bench {

	private static final String FILE = "feedback_vectors.json";
	private static final List<String> EVENTS = Arrays.asList(Shared.Feedback.EVENTS_ID);

	private static JSONArray cases(String list) throws Exception {
		JSONArray all = ExtrasTest.shared(FILE, list);
		Assert.assertTrue(list, all.length() > 2);
		return all;
	}

	private static int[][] strokes(JSONArray a) throws Exception {
		int[][] r = new int[a.length()][];
		for (int i = 0; i < r.length; i++) r[i] = ints(a.getJSONArray(i));
		return r;
	}

	private static int[] ints(JSONArray a) throws Exception {
		int[] r = new int[a.length()];
		for (int i = 0; i < r.length; i++) r[i] = a.getInt(i);
		return r;
	}

	private static long[] longs(JSONArray a) throws Exception {
		long[] r = new long[a.length()];
		for (int i = 0; i < r.length; i++) r[i] = a.getLong(i);
		return r;
	}

	private static Rhythm rhythm(JSONObject x) throws Exception {
		return new Rhythm("", strokes(x.getJSONArray("strokes")));
	}

	@Test
	public void whatAnEventGives() throws Exception {
		JSONArray known = ExtrasTest.shared(FILE, "known");
		Choices.Exists exists = new Choices.Exists() {
			public boolean has(String id) {
				for (int i = 0; i < known.length(); i++) if (known.optString(i).equals(id)) return true;
				return false;
			}
		};
		JSONArray all = cases("choices");
		for (int i = 0; i < all.length(); i++) {
			JSONObject x = all.getJSONObject(i),
				said = x.getJSONObject("choices");
			Map<String, String> choices = new HashMap<>();
			for (Iterator<String> k = said.keys(); k.hasNext(); ) {
				String name = k.next();
				choices.put(name, said.getString(name));
			}
			Assert.assertEquals(choices, Choices.read(Choices.write(choices)));
			Assert.assertEquals(
				x.toString(),
				x.getString("gives"),
				Choices.of(choices, EVENTS.indexOf(x.getString("event")), x.getBoolean("usually"), exists)
			);
		}
	}

	@Test
	public void eventsThatMeet() throws Exception {
		JSONArray all = cases("meetings");
		for (int i = 0; i < all.length(); i++) {
			Choices.Meeting m = new Choices.Meeting();
			JSONArray events = all.getJSONObject(i).getJSONArray("events");
			for (int k = 0; k < events.length(); k++) {
				JSONArray e = events.getJSONArray(k);
				Assert.assertEquals(
					all.getJSONObject(i).getString("why") + " " + k,
					e.getBoolean(2),
					m.takes(EVENTS.indexOf(e.getString(0)), e.getLong(1))
				);
			}
		}
	}

	@Test
	public void rhythmsAreRead() throws Exception {
		JSONArray all = cases("written");
		for (int i = 0; i < all.length(); i++) {
			JSONObject x = all.getJSONObject(i);
			Rhythm r = Rhythm.read(x.getString("text"));
			if (x.isNull("strokes")) {
				Assert.assertNull(x.toString(), r);
				continue;
			}
			Assert.assertArrayEquals(x.toString(), strokes(x.getJSONArray("strokes")), r.strokes);
			Assert.assertEquals(x.getString("name"), r.name);
			Assert.assertArrayEquals(r.strokes, Rhythm.read(r.write()).strokes);
		}
	}

	@Test
	public void rhythmsAreTapped() throws Exception {
		JSONArray all = cases("tapped");
		for (int i = 0; i < all.length(); i++) {
			JSONObject x = all.getJSONObject(i);
			Assert.assertArrayEquals(
				x.toString(),
				strokes(x.getJSONArray("strokes")),
				Rhythm.tapped(longs(x.getJSONArray("down")), longs(x.getJSONArray("up")), x.getInt("force"))
			);
		}
	}

	@Test
	public void rhythmsForEachMotor() throws Exception {
		JSONArray all = cases("graded");
		for (int i = 0; i < all.length(); i++) {
			JSONObject x = all.getJSONObject(i);
			int[][] w = rhythm(x).graded(x.getInt("overall"));
			Assert.assertArrayEquals(x.toString(), ints(x.getJSONArray("times")), w[0]);
			Assert.assertArrayEquals(x.toString(), ints(x.getJSONArray("forces")), w[1]);
		}
		all = cases("plain");
		for (int i = 0; i < all.length(); i++) {
			JSONObject x = all.getJSONObject(i);
			Assert.assertArrayEquals(x.toString(), longs(x.getJSONArray("times")), rhythm(x).plain(x.getInt("overall")));
		}
		all = cases("waves");
		for (int i = 0; i < all.length(); i++) {
			JSONObject x = all.getJSONObject(i);
			int kind = Arrays.asList(Shared.Feedback.BASES_ID).indexOf(x.getString("base"));
			Assert.assertArrayEquals(
				x.toString(),
				ints(x.getJSONArray("graded")),
				Feel.wave(kind, x.getInt("force"), x.getInt("length"), true)
			);
			Assert.assertEquals(
				x.toString(),
				x.getInt("plain"),
				Feel.wave(kind, x.getInt("force"), x.getInt("length"), false)[0]
			);
		}
	}

	/** The same samples as the other phone, to one part in a thousand. */
	@Test
	public void voicesSoundAlike() throws Exception {
		JSONArray all = cases("voices");
		for (int i = 0; i < all.length(); i++) {
			JSONObject x = all.getJSONObject(i);
			float[] s = Sounds.voice(RuntimeEnvironment.getApplication(), x.getString("voice")).made(
				x.getString("role"),
				x.getInt("take")
			);
			Assert.assertEquals(x.toString(), x.getInt("samples"), s.length);
			JSONArray heard = x.getJSONArray("heard");
			for (int n = 0; n < heard.length(); n++) Assert.assertEquals(
				x + " " + n,
				heard.getJSONArray(n).getInt(1),
				s[heard.getJSONArray(n).getInt(0)] * Short.MAX_VALUE,
				Short.MAX_VALUE / 1000f
			);
		}
	}

	/** A sound that follows the word is where each event finds it. */
	@Test
	public void theWordClimbs() throws Exception {
		JSONArray all = cases("climbs");
		for (int i = 0; i < all.length(); i++) {
			JSONObject x = all.getJSONObject(i);
			int step = 0;
			for (int n = 0; n < x.getJSONArray("events").length(); n++) {
				Assert.assertEquals(x.getString("why") + " " + n, x.getJSONArray("steps").getInt(n), step);
				step = Timbre.climbed(step, EVENTS.indexOf(x.getJSONArray("events").getString(n)));
			}
		}
	}

	/** Every sound is short, never clips, starts and ends on silence, and its file says what it holds. */
	@Test
	public void everyVoiceIsSound() throws Exception {
		for (String id : Shared.Feedback.VOICES_ID) {
			Timbre voice = Sounds.voice(RuntimeEnvironment.getApplication(), id);
			for (String role : Shared.Feedback.ROLES_ID)
				for (int take = 0; take < voice.takes(role); take++) {
					String name = id + " " + role + " " + take;
					float[] s = voice.made(role, take);
					float most = 0;
					for (float x : s) most = Math.max(most, Math.abs(x));
					Assert.assertTrue(name + " as high as " + most, most > .1f && most <= 1);
					Assert.assertTrue(name + " lasts " + s.length, s.length > 200 && s.length < 1.5 * Timbre.RATE);
					Assert.assertEquals(name, 0, s[0], 0);
					Assert.assertEquals(name, 0, s[s.length - 1], .001f);
					byte[] w = Timbre.wav(s);
					Assert.assertEquals(44 + 2 * s.length, w.length);
					Assert.assertEquals("RIFF", new String(w, 0, 4, java.nio.charset.StandardCharsets.US_ASCII));
				}
		}
	}
}
