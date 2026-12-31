package keyboard;

import ergopti.dictionary.*;
import java.nio.charset.StandardCharsets;
import java.nio.file.*;
import java.util.*;
import org.json.*;
import org.junit.*;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.annotation.Config;

/** What the dictionary module shares with the other systems, on the classes this app is built with. */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 34)
public class CommonTest {

	private static final Path MODULE = Paths.get(System.getProperty("ergopti.dictionary"));
	private static final Path CATALOG = MODULE.resolve("catalog");
	private static final String CHARSET = CATALOG.resolve("common/charset.txt").toString();

	private static String text(Path file) throws Exception {
		return new String(Files.readAllBytes(file), StandardCharsets.UTF_8);
	}

	/** One step of a story as the replay reads it. */
	private static String line(JSONObject step) throws Exception {
		if (step.has("ask")) return "ask\t" + step.getString("ask") + "\t" + step.getString("value");
		String act = step.getString("do");
		if (!step.has("word")) return act + "\t" + step.optString("value");
		return String.join(
			"\t",
			act,
			step.getString("before"),
			step.getString("word"),
			"" + step.optBoolean("starts_sentence"),
			"" + step.getInt("day"),
			"" + step.getInt("times")
		);
	}

	/** The words, pairs and addresses learned answer the stories of Windows, macOS and Linux. */
	@Test
	public void stories() throws Exception {
		JSONObject all = new JSONObject(text(MODULE.resolve("tests/common/unit/learned_vectors.json")));
		List<String> given = new ArrayList<>(Arrays.asList(CHARSET, all.getString("most"), all.getString("keep_day")));
		given.add(all.getJSONArray("domains").join(",").replace("\"", ""));
		for (String limit : "times shortest longest most_words most_pairs most_addresses".split(" "))
			given.add(all.getJSONObject("limits").getString(limit));
		given.add(all.getString("usual"));
		ReplayLearnedCases replay = new ReplayLearnedCases(given.toArray(new String[0]));
		int asked = 0;
		JSONArray stories = all.getJSONArray("stories");
		for (int i = 0; i < stories.length(); i++) {
			replay.answer("begin");
			JSONArray steps = stories.getJSONObject(i).getJSONArray("steps");
			for (int j = 0; j < steps.length(); j++) {
				String answer = replay.answer(line(steps.getJSONObject(j)));
				JSONArray expected = steps.getJSONObject(j).optJSONArray("answer");
				if (expected == null) continue;
				List<String> texts = new ArrayList<>();
				for (int n = 0; n < expected.length(); n++) texts.add(expected.getString(n));
				Assert.assertEquals(
					stories.getJSONObject(i).getString("name") + ", step " + (j + 1),
					String.join("|", texts),
					answer
				);
				asked++;
			}
		}
		Assert.assertTrue(asked + " answers", asked > 80);
	}

	/** German writes its nouns with a capital: one inside a sentence is corrected, and a name is left alone. */
	@Test
	public void germanNouns() throws Exception {
		Letters letters = new Letters(text(Paths.get(CHARSET)));
		Rules rules = new Rules(text(CATALOG.resolve("languages/context.toml")));
		Path german = CATALOG.resolve("languages/german");
		List<Vocabulary> words = Collections.singletonList(
			new Vocabulary(
				Files.readAllBytes(german.resolve("words.txt")),
				Files.readAllBytes(german.resolve("context.txt")),
				letters
			)
		);
		KeyNeighbours keys = new KeyNeighbours(Collections.<KeyNeighbours.Key>emptyList());
		WordEngine engine = new WordEngine(letters, rules, words, words, keys, new UserWords(letters, rules));
		for (String[] g : new String[][] {
			{ "die Strasse", "Straße" },
			{ "meine Freudnin", "Freundin" },
			{ "das ist ein Problme", "Problem" },
			{ "der Film Ugandas", null },
			{ "das ist Pual", null },
			{ "das ist Uber", null },
			{ "er kam Natürlcih", null },
			{ "das Gehiemnis", "Geheimnis" },
			{ "natürlcih", "natürlich" },
		}) {
			WordEngine.Correction made = engine.correct(
				Context.of(g[0], rules.elisions("de"), letters),
				Rules.Strength.NORMAL,
				null
			);
			Assert.assertEquals(g[0], g[1], made == null ? null : made.text);
		}
		Assert.assertThrows("two numbers for each letter", IllegalArgumentException.class, () ->
			engine.correct(Context.of("fur", rules.elisions("de"), letters), Rules.Strength.NORMAL, new float[] { 1, 2 })
		);
	}
}
