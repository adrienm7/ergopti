package keyboard;

import android.content.Context;
import java.nio.charset.StandardCharsets;
import java.nio.file.*;
import java.util.*;
import org.json.*;
import org.junit.*;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.RuntimeEnvironment;
import org.robolectric.annotation.Config;

/** The vectors every copy of the emoji search and of glide typing answers, replayed by this app's copies. */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 34)
public class VectorsTest {

	private static final Path PACKAGES = Paths.get(System.getProperty("ergopti.packages"));
	private static final long DAY = 86400000L;

	private static JSONObject vectors(String module, String name) throws Exception {
		Path file = PACKAGES.resolve(module).resolve("tests/common/unit").resolve(name);
		return new JSONObject(new String(Files.readAllBytes(file), StandardCharsets.UTF_8));
	}

	private static String read(Path file) throws Exception {
		return new String(Files.readAllBytes(file), StandardCharsets.UTF_8);
	}

	private static List<String> strings(JSONArray a) throws Exception {
		List<String> l = new ArrayList<String>();
		for (int i = 0; i < a.length(); i++) l.add(a.getString(i));
		return l;
	}

	// ======= Emoji search =======

	@Test
	public void emojiSearch() throws Exception {
		JSONObject v = vectors("features/touch-keyboard", "emoji_search_vectors.json");
		Path data = PACKAGES.resolve("features/touch-keyboard/catalog/common/emoji");
		Emoji.Catalog c = new Emoji.Catalog(
			read(data.resolve("list.txt")),
			new Emoji.Font() {
				public boolean draws(String emoji) {
					return true;
				}
			}
		);
		c.words(Store.bytes(RuntimeEnvironment.getApplication(), "emoji-names.bin"));
		Context x = RuntimeEnvironment.getApplication();
		EmojiUses none = new EmojiUses(x.getSharedPreferences("vectors-none", 0));
		Assert.assertEquals(v.getString("usual"), EmojiUses.USUAL);
		JSONArray split = v.getJSONArray("split");
		for (int i = 0; i < split.length(); i++) {
			JSONObject s = split.getJSONObject(i);
			Assert.assertEquals(
				s.getString("text"),
				strings(s.getJSONArray("words")),
				Arrays.asList(Emoji.split(s.getString("text")))
			);
		}
		JSONArray search = v.getJSONArray("search");
		int same = 0;
		for (int i = 0; i < search.length(); i++) {
			JSONObject s = search.getJSONObject(i);
			Assert.assertEquals(
				s.getString("text"),
				strings(s.getJSONArray("found")),
				texts(c.find(s.getString("text"), none), s.getInt("most"))
			);
			same++;
		}
		JSONArray named = v.getJSONArray("named");
		for (int i = 0; i < named.length(); i++) {
			JSONObject s = named.getJSONObject(i);
			Assert.assertEquals(
				s.getString("word"),
				strings(s.getJSONArray("found")),
				texts(
					c.named(
						s.getString("word"),
						none,
						s.getInt("most"),
						s.has("languages") ? strings(s.getJSONArray("languages")) : null
					),
					s.getInt("most")
				)
			);
		}
		EmojiUses u = new EmojiUses(x.getSharedPreferences("vectors-uses", 0));
		JSONArray steps = v.getJSONObject("uses").getJSONArray("steps");
		for (int i = 0; i < steps.length(); i++) {
			JSONObject s = steps.getJSONObject(i);
			double day = s.getLong("at") / (double) DAY;
			if (s.has("use")) u.use(s.getString("use"), day);
			else if (s.has("score")) Assert.assertEquals(
				s.getString("score"),
				s.getDouble("value"),
				u.score(s.getString("score"), day),
				1e-9
			);
			else Assert.assertEquals(
				strings(s.getJSONArray("found")),
				texts(c.find(s.getString("search"), u), s.getInt("most"))
			);
		}
		JSONArray tones = v.getJSONArray("tones");
		for (int i = 0; i < tones.length(); i++) {
			JSONObject s = tones.getJSONObject(i);
			Assert.assertEquals(strings(s.getJSONArray("tones")), c.tones(c.get(s.getString("emoji"))));
		}
		JSONArray names = v.getJSONArray("names");
		for (int i = 0; i < names.length(); i++) {
			JSONObject s = names.getJSONObject(i);
			Assert.assertEquals(s.getString("name"), c.get(s.getString("emoji")).named(s.getString("written")));
		}
		Assert.assertTrue(same >= 20);
	}

	private static List<String> texts(List<Emoji> l, int most) {
		List<String> r = new ArrayList<String>();
		for (int i = 0; i < Math.min(most, l.size()); i++) r.add(l.get(i).text);
		return r;
	}

	// ======= Glide typing =======

	@Test
	public void glide() throws Exception {
		JSONObject v = vectors("features/touch-keyboard", "glide_vectors.json");
		JSONObject k = v.getJSONObject("keys");
		final Map<Character, float[]> keys = new HashMap<Character, float[]>();
		for (Iterator<String> i = k.keys(); i.hasNext(); ) {
			String c = i.next();
			JSONArray p = k.getJSONArray(c);
			keys.put(c.charAt(0), new float[] { (float) p.getDouble(0), (float) p.getDouble(1) });
		}
		glide(v, keys, v.getDouble("tolerance"));
		glide(v.getJSONObject("elided"), keys, v.getDouble("tolerance"));
	}

	private static void glide(JSONObject v, final Map<Character, float[]> keys, double tolerance) throws Exception {
		JSONObject w = v.getJSONObject("words");
		List<String> words = new ArrayList<String>();
		for (Iterator<String> i = w.keys(); i.hasNext(); ) words.add(i.next());
		Collections.sort(words);
		byte[] scores = new byte[words.size()];
		for (int i = 0; i < scores.length; i++) scores[i] = (byte) w.getInt(words.get(i));
		Glide.Tree tree = new Glide.Tree(words.toArray(new String[0]), scores);
		if (v.has("elisions")) tree.after(strings(v.getJSONArray("elisions")));
		JSONArray traces = v.getJSONArray("traces");
		for (int c = 0; c < traces.length(); c++) {
			JSONObject t = traces.getJSONObject(c);
			JSONArray points = t.getJSONArray("trace");
			float[] x = new float[points.length()],
				y = new float[points.length()];
			for (int i = 0; i < x.length; i++) {
				x[i] = (float) points.getJSONArray(i).getDouble(0);
				y[i] = (float) points.getJSONArray(i).getDouble(1);
			}
			List<Glide.Found> found = new Glide().find(
				x,
				y,
				x.length,
				new Glide.Keys() {
					public float[] of(char letter) {
						return keys.get(letter);
					}
				},
				t.getInt("most"),
				tree
			);
			JSONArray expected = t.getJSONArray("found");
			Assert.assertEquals(t.getString("drawn"), expected.length(), found.size());
			for (int i = 0; i < found.size(); i++) {
				Assert.assertEquals(t.getString("drawn"), expected.getJSONArray(i).getString(0), found.get(i).word);
				Assert.assertEquals(t.getString("drawn"), expected.getJSONArray(i).getDouble(1), found.get(i).cost, tolerance);
			}
		}
	}
}
