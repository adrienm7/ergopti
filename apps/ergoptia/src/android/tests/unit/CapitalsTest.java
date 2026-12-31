package keyboard;

import android.text.InputType;
import android.text.TextUtils;
import ergopti.dictionary.Context;
import ergopti.dictionary.Letters;
import ergopti.dictionary.Rules;
import java.nio.charset.StandardCharsets;
import java.nio.file.*;
import java.util.*;
import org.json.*;
import org.junit.*;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.annotation.Config;

/** Where Shift opens by itself, and whether the words offered there agree with it: the cases that iOS answers too. */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 34)
public class CapitalsTest {

	private static final Path CATALOG = Paths.get(System.getProperty("ergopti.dictionary"), "catalog");
	private static final int SENTENCES = InputType.TYPE_TEXT_FLAG_CAP_SENTENCES;

	private static String text(Path file) throws Exception {
		return new String(Files.readAllBytes(file), StandardCharsets.UTF_8);
	}

	@Test
	public void everyCaseOfThePhones() throws Exception {
		Letters letters = new Letters(text(CATALOG.resolve("common/charset.txt")));
		Rules rules = new Rules(text(CATALOG.resolve("languages/context.toml")));
		Set<String> dots = new LinkedHashSet<>();
		List<String> cut = new ArrayList<>();
		for (String language : new String[] { "fr", "en" }) {
			Collections.addAll(dots, rules.shortened(language));
			Collections.addAll(cut, rules.elisions(language));
		}
		String[] shortened = dots.toArray(new String[0]),
			elisions = cut.toArray(new String[0]);
		JSONArray cases = new JSONObject(
			text(Paths.get(System.getProperty("ergopti.touch"), "capital_vectors.json"))
		).getJSONArray("cases");
		Assert.assertTrue(cases.length() > 30);
		for (int i = 0; i < cases.length(); i++) {
			JSONObject x = cases.getJSONObject(i);
			String before = x.getString("before");
			boolean up = x.getBoolean("up"),
				// What a field that wants a capital at the start of a sentence answers.
				android = TextUtils.getCapsMode(before, before.length(), SENTENCES) != 0;
			Assert.assertEquals("Shift after « " + before + " »", up, new Capitals().opens(before, android, true, shortened));
			Assert.assertEquals(
				"a word after « " + before + " »",
				x.optBoolean("words", up),
				Context.of(before, elisions, shortened, letters).takesCapital()
			);
		}
	}
}
