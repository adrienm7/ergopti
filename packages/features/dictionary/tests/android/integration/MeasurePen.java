// packages/features/dictionary/tests/android/integration/MeasurePen.java
package ergopti.dictionary;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Random;

/**
 * Measures the letters drawn with a finger (Pen.java) with the words of the
 * phone: sentences the word data never learned from are written with letters of
 * writers the weights never learned from, each drawn at random from a fixed
 * seed. A letter read wrong is put right before the next one.
 * Arguments: catalog folder, sentences, what train-pen.cjs --scores wrote, the
 * weights of the words to try separated by commas, then for each language its
 * code and its folder. The first language is that of the sentences.
 */
public final class MeasurePen {
	private MeasurePen() {}

	/** As in Pen.java: the share of a letter no word has there. */
	private static final double UNLIKELY = 1e-3;
	private static final int AMONG = 3;
	/** What the phone reads before the cursor is no longer than this. */
	private static final int BEFORE = 100;

	/** The letters drawn, by letter, each with its scores in the order of `letters`. */
	private static final class Drawn {
		final String letters;
		final Map<Character, List<double[]>> all = new HashMap<>();

		Drawn(Path file) throws IOException {
			List<String> lines = Files.readAllLines(file, StandardCharsets.UTF_8);
			letters = lines.get(0);
			for (String line : lines.subList(1, lines.size())) {
				String[] parts = line.split("\t");
				double[] scores = new double[letters.length()];
				for (int i = 0; i < scores.length; i++) scores[i] = Double.parseDouble(parts[i + 2]);
				all.computeIfAbsent(parts[1].charAt(0), letter -> new ArrayList<>()).add(scores);
			}
		}

		/** How many letters come before this one. */
		int rank(double[] scores, int meant, Map<Character, Float> likely, double weight) {
			int before = 0;
			double own = score(scores, meant, likely, weight);
			for (int i = 0; i < scores.length; i++) if (score(scores, i, likely, weight) > own) before++;
			return before;
		}

		private double score(double[] scores, int letter, Map<Character, Float> likely, double weight) {
			if (likely.isEmpty()) return scores[letter];
			Float share = likely.get(letters.charAt(letter));
			return scores[letter] + weight * Math.log((share == null ? 0 : share) + UNLIKELY);
		}
	}

	public static void main(String[] args) throws IOException {
		Path catalog = Paths.get(args[0]);
		Drawn drawn = new Drawn(Paths.get(args[2]));
		double[] weights = Arrays.stream(args[3].split(",")).mapToDouble(Double::parseDouble).toArray();
		Letters letters = new Letters(Measure.read(catalog.resolve("common/charset.txt")));
		Rules rules = new Rules(Measure.read(catalog.resolve("languages/context.toml")));
		List<Vocabulary> all = new ArrayList<>();
		for (int i = 4; i < args.length; i += 2) all.add(new Vocabulary(
			Files.readAllBytes(Measure.dictionary(catalog, args[i], args[i + 1])),
			Files.readAllBytes(catalog.resolve("languages/" + args[i + 1] + "/context.txt")), letters));
		WordEngine engine = new WordEngine(letters, rules, all, all, new KeyNeighbours(Measure.keyboard(args[4])),
			new UserWords(letters, rules));
		String[] elisions = rules.elisions(args[4]);
		Random random = new Random(Measure.SEED);
		int written = 0;
		int[] first = new int[weights.length];
		int[] among = new int[weights.length];
		for (String line : Files.readAllLines(Paths.get(args[1]))) {
			String lower = line.toLowerCase(java.util.Locale.ROOT);
			for (int i = 0; i < line.length(); i++) {
				List<double[]> hands = drawn.all.get(lower.charAt(i));
				if (hands == null) continue;
				double[] scores = hands.get(random.nextInt(hands.size()));
				int meant = drawn.letters.indexOf(lower.charAt(i));
				Map<Character, Float> likely =
					engine.nextLetters(Context.of(line.substring(Math.max(0, i - BEFORE), i), elisions, letters));
				written++;
				for (int w = 0; w < weights.length; w++) {
					int rank = drawn.rank(scores, meant, likely, weights[w]);
					if (rank == 0) first[w]++;
					if (rank < AMONG) among[w]++;
				}
			}
		}
		for (int w = 0; w < weights.length; w++) System.out.println(args[4] + ", weight " + weights[w] + ": " + written +
			" letters, read right " + Measure.percent(first[w], written) + " %, among three " + Measure.percent(among[w], written) + " %");
	}
}
