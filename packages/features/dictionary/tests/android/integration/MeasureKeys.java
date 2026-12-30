// packages/features/dictionary/tests/android/integration/MeasureKeys.java
package ergopti.dictionary;

import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.List;

/**
 * Measures the words found from keys of several letters (KeySearch), in the order the
 * phone gives them (WordEngine.rank), on sentences
 * the word data never learned from: how often the word meant comes first, or among
 * three, and how long one key takes.
 * Arguments: catalog folder, sentences, letters of each key separated by commas,
 * then for each language its code and its folder. The first language is that of the sentences.
 */
public final class MeasureKeys {
	private MeasureKeys() {}

	private static final int AMONG = 3;
	/** As many as the phone looks at (Guess.java). */
	private static final int COUNT = 8;

	public static void main(String[] args) throws Exception {
		Path catalog = Paths.get(args[0]);
		String[] groups = args[2].split(",");
		Letters letters = new Letters(Measure.read(catalog.resolve("common/charset.txt")));
		Rules rules = new Rules(Measure.read(catalog.resolve("languages/context.toml")));
		List<Vocabulary> all = new ArrayList<>();
		for (int i = 3; i < args.length; i += 2) all.add(new Vocabulary(
			Files.readAllBytes(catalog.resolve("common/dictionaries/" + args[i] + ".txt")),
			Files.readAllBytes(catalog.resolve("languages/" + args[i + 1] + "/context.txt")), letters));
		UserWords user = new UserWords(letters, rules);
		KeySearch search = new KeySearch(letters, rules, all, user);
		WordEngine engine = new WordEngine(letters, rules, all, all, new KeyNeighbours(Measure.keyboard(args[3])), user);
		String[] elisions = rules.elisions(args[3]);
		int words = 0;
		int first = 0;
		int among = 0;
		int unknown = 0;
		List<Long> nanos = new ArrayList<>();
		for (String line : Files.readAllLines(Paths.get(args[1]))) {
			String before = "";
			for (String raw : line.split(" ")) {
				String word = raw.replaceAll("[^\\p{L}'’]", "").replace('\'', Letters.APOSTROPHE)
					.replace("œ", "oe");
				String lower = letters.toLower(word);
				if (word.isEmpty() || lower == null || !raw.replace('\'', Letters.APOSTROPHE).replace("œ", "oe").startsWith(word)) {
					before += raw + " ";
					continue;
				}
				search.clear();
				List<KeySearch.Found> found = Collections.emptyList();
				Context context = Context.of(before, elisions, letters);
				for (char c : letters.fold(lower).toCharArray()) {
					for (String group : groups) if (group.indexOf(c) >= 0) {
						long start = System.nanoTime();
						search.add(group);
						found = search.words(context, COUNT, engine);
						nanos.add(System.nanoTime() - start);
					}
				}
				words++;
				int at = -1;
				for (int i = 0; i < found.size(); i++) if (letters.toLower(found.get(i).text).equals(lower)) at = i;
				if (at == 0) first++;
				if (at >= 0 && at < AMONG) among++;
				if (at < 0) unknown++;
				before += raw + " ";
			}
		}
		System.out.println(Arrays.toString(groups) + " " + args[3] + ": " + words + " words, first " + Measure.percent(first, words) + " %, among three " +
			Measure.percent(among, words) + " %, not in the eight " + Measure.percent(unknown, words) + " %; a key " + Measure.times(nanos));
	}
}
