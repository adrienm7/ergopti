// packages/features/dictionary/tests/android/integration/Measure.java
package ergopti.dictionary;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.List;
import java.util.Locale;
import java.util.Random;

/**
 * Measures the word engine on sentences it never learned from: how often the
 * next word is right, how many keys the suggestions save, how many simulated
 * typing mistakes are repaired or made worse, and how long a question takes.
 * Arguments: catalog folder, language, folder of the language, sentences,
 * and optionally a file to write the mistakes to, for another engine to replay.
 */
public final class Measure {
	private static final String[] AZERTY = { "azertyuiop", "qsdfghjklm", "  wxcvbn" };
	private static final String[] QWERTY = { "qwertyuiop", "asdfghjkl", " zxcvbnm" };
	private static final String[] QWERTZ = { "qwertzuiopü", "asdfghjklöä", " yxcvbnm" };
	private static final String[] SPANISH = { "qwertyuiop", "asdfghjklñ", " zxcvbnm" };
	private static final String[] PORTUGUESE = { "qwertyuiop", "asdfghjklç", " zxcvbnm" };
	private static final float[] QWERTY_SHIFT = { 0f, 0.5f, 0.5f };
	private static final float[] AZERTY_SHIFT = { 0f, 0f, 0f };
	/** How far a finger falls from the middle of a key, in key widths: a slip in about one word out of six. */
	static final float SPREAD = 0.24f;
	static final long SEED = 20261225L;
	static final double NANOS_PER_MILLI = 1e6;

	static final class Case {
		final Context context;
		final String word;
		final boolean name;

		Case(Context context, String word, boolean name) {
			this.context = context;
			this.word = word;
			this.name = name;
		}
	}

	static List<KeyNeighbours.Key> keys(String[] rows, float[] shift) {
		List<KeyNeighbours.Key> keys = new ArrayList<>();
		for (int row = 0; row < rows.length; row++) {
			for (int column = 0; column < rows[row].length(); column++) {
				char letter = rows[row].charAt(column);
				if (letter != ' ') keys.add(new KeyNeighbours.Key("" + letter, column + shift[row], row, 1, 1));
			}
		}
		keys.add(new KeyNeighbours.Key(" ", 3, rows.length, 4, 1));
		return keys;
	}

	static String read(Path path) throws IOException {
		return new String(Files.readAllBytes(path), StandardCharsets.UTF_8);
	}

	/** One typing mistake, most often a key beside. */
	private static String mistake(String word, String letters, KeyNeighbours near, Random random) {
		StringBuilder out = new StringBuilder(word);
		int i = random.nextInt(word.length());
		char c = word.charAt(i);
		StringBuilder beside = new StringBuilder();
		for (char k : letters.toCharArray()) if (near.touching(c, k)) beside.append(k);
		double kind = random.nextDouble();
		if (kind < 0.5 && beside.length() > 0) out.setCharAt(i, beside.charAt(random.nextInt(beside.length())));
		else if (kind < 0.65) out.deleteCharAt(i);
		else if (kind < 0.77) out.insert(i, c);
		else if (kind < 0.9 && i + 1 < word.length()) {
			out.setCharAt(i, word.charAt(i + 1));
			out.setCharAt(i + 1, c);
		} else if (beside.length() > 0) out.insert(i, beside.charAt(random.nextInt(beside.length())));
		return out.toString();
	}

	static String percent(double part, double whole) {
		return String.format(Locale.ROOT, "%.1f", 100 * part / whole);
	}

	static String times(List<Long> nanos) {
		Collections.sort(nanos);
		return String.format(Locale.ROOT, "median %.2f ms, 99 %% under %.2f ms", nanos.get(nanos.size() / 2) / NANOS_PER_MILLI,
			nanos.get(nanos.size() * 99 / 100) / NANOS_PER_MILLI);
	}

	private static int rank(List<WordEngine.Suggestion> offers, String word, Letters letters) {
		for (int i = 0; i < offers.size(); i++) if (word.equals(letters.toLower(offers.get(i).text))) return i;
		return -1;
	}

	/** The letters of the usual keyboard of a language, but French. */
	private static String[] rows(String language) {
		switch (language) {
			case "de":
				return QWERTZ;
			case "es":
				return SPANISH;
			case "pt":
				return PORTUGUESE;
			default:
				return QWERTY;
		}
	}

	/** The usual keyboard of a language. */
	static List<KeyNeighbours.Key> keyboard(String language) {
		return language.equals("fr") ? keys(AZERTY, AZERTY_SHIFT) : keys(rows(language), QWERTY_SHIFT);
	}

	/** The words of a language: with those the desktop ships, or beside its words in context. */
	static Path dictionary(Path catalog, String language, String folder) {
		Path shipped = catalog.resolve("common/dictionaries/" + language + ".txt");
		return Files.exists(shipped) ? shipped : catalog.resolve("languages/" + folder + "/words.txt");
	}

	public static void main(String[] arguments) throws IOException {
		Path catalog = Paths.get(arguments[0]);
		String language = arguments[1];
		Path common = catalog.resolve("common");
		Letters letters = new Letters(read(common.resolve("charset.txt")));
		Rules rules = new Rules(read(catalog.resolve("languages/context.toml")));
		long start = System.nanoTime();
		Vocabulary vocabulary = new Vocabulary(Files.readAllBytes(dictionary(catalog, language, arguments[2])),
			Files.readAllBytes(catalog.resolve("languages/" + arguments[2] + "/context.txt")), letters);
		System.out.printf(Locale.ROOT, "load %.0f ms%n", (System.nanoTime() - start) / NANOS_PER_MILLI);
		List<KeyNeighbours.Key> keys = keyboard(language);
		KeyNeighbours near = new KeyNeighbours(keys);
		List<Vocabulary> all = Collections.singletonList(vocabulary);
		WordEngine engine = new WordEngine(letters, rules, all, all, near, new UserWords(letters, rules));
		String[] elisions = rules.elisions(language);

		List<Case> cases = new ArrayList<>();
		for (String line : read(Paths.get(arguments[3])).split("\n")) {
			for (int end = 1; end <= line.length(); end++) {
				boolean inWord = end < line.length() && (Character.isLetter(line.charAt(end)) || "'’".indexOf(line.charAt(end)) >= 0);
				if (inWord || !Character.isLetter(line.charAt(end - 1))) continue;
				Context context = Context.of(line.substring(0, end), elisions, letters);
				String word = letters.toLower(context.typed);
				if (word == null || word.isEmpty()) continue;
				boolean name = !context.startsSentence() && letters.shape(context.typed) != Letters.Shape.LOWER;
				cases.add(new Case(context, word, name));
			}
		}
		measureNextLetters(engine, cases);
		measureTouches(engine, letters, keys, cases);
		measureWrongLetters(engine, letters, keys, cases);
		measureSuggestions(engine, letters, cases);
		measureCorrections(engine, letters, near, cases, arguments.length > 4 ? Paths.get(arguments[4]) : null);
	}

	private static void measureSuggestions(WordEngine engine, Letters letters, List<Case> cases) {
		for (Rules.Strength strength : Rules.Strength.values()) {
			int first = 0;
			int three = 0;
			int offered = 0;
			long keys = 0;
			long one = 0;
			long bar = 0;
			List<Long> nanos = new ArrayList<>();
			for (Case c : cases) {
				int length = c.word.length() + 1;
				int withOne = length;
				int withBar = length;
				for (int typed = 0; typed < c.word.length() && withOne == length; typed++) {
					Context at = new Context(c.context.first, c.context.second, c.word.substring(0, typed));
					long before = System.nanoTime();
					List<WordEngine.Suggestion> offers = engine.suggest(at, strength);
					nanos.add(System.nanoTime() - before);
					int rank = rank(offers, c.word, letters);
					if (typed == 0 && !offers.isEmpty()) offered++;
					if (typed == 0 && rank == 0) first++;
					if (typed == 0 && rank >= 0) three++;
					if (rank == 0) withOne = Math.min(length, typed + 1);
					if (rank >= 0) withBar = Math.min(withBar, typed + 1);
				}
				keys += length;
				one += withOne;
				bar += withBar;
			}
			System.out.println("suggest " + strength + ": " + cases.size() + " words; next word offered "
				+ percent(offered, cases.size()) + " %, first " + percent(first, cases.size()) + " %, in three "
				+ percent(three, cases.size()) + " %; keys saved, one " + percent(keys - one, keys) + " %, three "
				+ percent(keys - bar, keys) + " %; " + times(nanos));
		}
	}

	/** How often the next letter is among the ones the key areas would favour. */
	private static void measureNextLetters(WordEngine engine, List<Case> cases) {
		int letters = 0;
		int first = 0;
		int three = 0;
		double share = 0;
		List<Long> nanos = new ArrayList<>();
		for (Case c : cases) {
			for (int typed = 0; typed < c.word.length(); typed++) {
				Context at = new Context(c.context.first, c.context.second, c.word.substring(0, typed));
				long before = System.nanoTime();
				java.util.Map<Character, Float> shares = engine.nextLetters(at);
				nanos.add(System.nanoTime() - before);
				Float mine = shares.get(c.word.charAt(typed));
				letters++;
				if (mine == null) continue;
				share += mine;
				int ahead = 0;
				for (float other : shares.values()) if (other > mine) ahead++;
				if (ahead == 0) first++;
				if (ahead < 3) three++;
			}
		}
		System.out.println("next letter: " + letters + " letters; likeliest " + percent(first, letters) + " %, among three "
			+ percent(three, letters) + " %, mean share of the right one " + percent(share, letters) + " %; " + times(nanos));
	}

	/** Slips simulated as touches: with and without telling the engine where the finger fell. */
	private static void measureTouches(WordEngine engine, Letters letters, List<KeyNeighbours.Key> keys, List<Case> cases) {
		Random random = new Random(SEED);
		int[] told = new int[3];
		int[] untold = new int[3];
		int touched = 0;
		int wrong = 0;
		for (Case c : cases) {
			if (c.word.length() < 3 || c.name || letters.fold(c.word).length() != c.word.length()) continue;
			String plain = letters.fold(c.word);
			float[] touches = new float[2 * plain.length()];
			StringBuilder typed = new StringBuilder();
			for (int i = 0; i < plain.length(); i++) {
				KeyNeighbours.Key meant = null;
				for (KeyNeighbours.Key key : keys) if (key.letter.charAt(0) == plain.charAt(i)) meant = key;
				if (meant == null) break;
				touches[2 * i] = meant.left + meant.width / 2 + (float) random.nextGaussian() * SPREAD;
				touches[2 * i + 1] = meant.top + meant.height / 2 + (float) random.nextGaussian() * SPREAD;
				KeyNeighbours.Key hit = null;
				double nearest = Double.MAX_VALUE;
				for (KeyNeighbours.Key key : keys) {
					double dx = touches[2 * i] - key.left - key.width / 2;
					double dy = touches[2 * i + 1] - key.top - key.height / 2;
					if (key.letter.equals(" ") || dx * dx + dy * dy >= nearest) continue;
					nearest = dx * dx + dy * dy;
					hit = key;
				}
				typed.append(hit.letter);
			}
			if (typed.length() != plain.length()) continue;
			touched++;
			if (typed.toString().equals(plain)) continue;
			wrong++;
			tally(engine, letters, c, typed.toString(), Rules.Strength.NORMAL, touches, told);
			tally(engine, letters, c, typed.toString(), Rules.Strength.NORMAL, null, untold);
		}
		System.out.println("touches: " + touched + " words, " + wrong + " with a slip; repaired when told where "
			+ percent(told[1], wrong) + " %, made another word " + percent(told[2], wrong) + " %; when not told "
			+ percent(untold[1], wrong) + " % and " + percent(untold[2], wrong) + " %");
	}

	/** The centre of a key takes no part in the guess: a touch there always types it, in key widths. */
	private static final float HEART = 0.25f;
	private static final float[] SPREADS = { 0.24f, 0.32f };
	private static final double SMALLEST_SHARE = 1e-3;

	/** The letter a touch types: the nearest key, or the one whose area grew with the odds of its letter. */
	private static char typed(List<KeyNeighbours.Key> keys, float x, float y, java.util.Map<Character, Float> shares,
		Letters letters, double weight, float spread) {
		char best = 0;
		double highest = Double.NEGATIVE_INFINITY;
		for (KeyNeighbours.Key key : keys) {
			char letter = key.letter.charAt(0);
			if (letter == ' ') continue;
			double dx = x - key.left - key.width / 2;
			double dy = y - key.top - key.height / 2;
			double square = dx * dx + dy * dy;
			if (square < HEART * HEART) return letter;
			double score = -square / (2 * spread * spread);
			if (shares != null) {
				double share = SMALLEST_SHARE;
				for (java.util.Map.Entry<Character, Float> entry : shares.entrySet()) {
					if (letters.sameBase(entry.getKey(), letter)) share += entry.getValue();
				}
				score += weight * Math.log(share);
			}
			if (score > highest) {
				highest = score;
				best = letter;
			}
		}
		return best;
	}

	/** Letters still wrong after typing a text with noisy touches, one figure for each aid added. */
	private static void measureWrongLetters(WordEngine engine, Letters letters, List<KeyNeighbours.Key> keys, List<Case> cases) {
		for (float spread : SPREADS) {
			for (double weight : new double[] { 0, 0.5, 1 }) {
				Random random = new Random(SEED);
				long total = 0;
				long wrong = 0;
				long wrongCorrected = 0;
				for (Case c : cases) {
					String plain = letters.fold(c.word);
					if (plain.length() != c.word.length()) continue;
					StringBuilder out = new StringBuilder();
					float[] touches = new float[2 * plain.length()];
					for (int i = 0; i < plain.length(); i++) {
						KeyNeighbours.Key meant = null;
						for (KeyNeighbours.Key key : keys) if (key.letter.charAt(0) == plain.charAt(i)) meant = key;
						touches[2 * i] = meant.left + meant.width / 2 + (float) random.nextGaussian() * spread;
						touches[2 * i + 1] = meant.top + meant.height / 2 + (float) random.nextGaussian() * spread;
						java.util.Map<Character, Float> shares = weight == 0 ? null
							: engine.nextLetters(new Context(c.context.first, c.context.second, out.toString()));
						out.append(typed(keys, touches[2 * i], touches[2 * i + 1], shares, letters, weight, spread));
					}
					total += plain.length();
					wrong += different(out.toString(), plain);
					WordEngine.Correction made = engine.correct(new Context(c.context.first, c.context.second, out.toString()),
						Rules.Strength.NORMAL, touches);
					wrongCorrected += different(made == null ? out.toString() : letters.fold(letters.toLower(made.text.replace(" ", ""))), plain);
				}
				System.out.println("noise " + spread + ", areas " + weight + ": letters wrong " + percent(wrong, total)
					+ " %, after correction " + percent(wrongCorrected, total) + " %");
			}
		}
	}

	/** How many letters must change to go from one word to the other. */
	private static int different(String a, String b) {
		int[] row = new int[b.length() + 1];
		for (int j = 0; j < row.length; j++) row[j] = j;
		for (int i = 1; i <= a.length(); i++) {
			int corner = row[0];
			row[0] = i;
			for (int j = 1; j < row.length; j++) {
				int above = row[j];
				row[j] = Math.min(Math.min(row[j], row[j - 1]) + 1, corner + (a.charAt(i - 1) == b.charAt(j - 1) ? 0 : 1));
				corner = above;
			}
		}
		return row[b.length()];
	}

	private static void measureCorrections(WordEngine engine, Letters letters, KeyNeighbours near, List<Case> cases,
		Path replay) throws IOException {
		Random random = new Random(SEED);
		StringBuilder written = new StringBuilder();
		List<String> mistakes = new ArrayList<>();
		for (Case c : cases) {
			mistakes.add(c.word.length() < 3 || c.name ? null : mistake(letters.fold(c.word).length() == c.word.length()
				? c.word : c.word, letters.all().substring(0, 26), near, random));
		}
		for (Rules.Strength strength : Rules.Strength.values()) {
			int[] typo = new int[3];
			int[] accent = new int[3];
			int[] clean = new int[2];
			List<Long> nanos = new ArrayList<>();
			for (int i = 0; i < cases.size(); i++) {
				Case c = cases.get(i);
				String mistaken = mistakes.get(i);
				String plain = letters.fold(c.word);
				if (mistaken != null && !mistaken.equals(c.word)) {
					long before = System.nanoTime();
					tally(engine, letters, c, mistaken, strength, null, typo);
					nanos.add(System.nanoTime() - before);
				}
				if (c.word.length() >= 3 && !plain.equals(c.word) && plain.length() == c.word.length() && !c.name) {
					tally(engine, letters, c, plain, strength, null, accent);
				}
				clean[0]++;
				// As written, capitals included: a name is left alone.
				WordEngine.Correction changed = engine.correct(c.context, strength, null);
				if (changed != null) {
					clean[1]++;
					if (strength == Rules.Strength.NORMAL && clean[1] <= 12) {
						System.out.println("  changed: " + c.context.typed + " -> " + changed.text);
					}
				}
				if (strength == Rules.Strength.NORMAL) {
					written.append(c.word).append('\t').append(mistaken == null || mistaken.equals(c.word) ? "" : mistaken)
						.append('\t').append(c.name || c.word.length() < 3 || plain.equals(c.word) || plain.length() != c.word.length() ? "" : plain)
						.append('\t').append(c.context.typed).append('\n');
				}
			}
			System.out.println("correct " + strength + ": " + typo[0] + " mistakes, repaired " + percent(typo[1], typo[0])
				+ " %, made another word " + percent(typo[2], typo[0]) + " %; accents left out " + accent[0] + ", restored "
				+ percent(accent[1], Math.max(1, accent[0])) + " %, wrong " + percent(accent[2], Math.max(1, accent[0]))
				+ " %; right words changed " + clean[1] + " of " + clean[0] + "; " + times(nanos));
		}
		if (replay != null) Files.write(replay, written.toString().getBytes(StandardCharsets.UTF_8));
	}

	private static void tally(WordEngine engine, Letters letters, Case c, String typed, Rules.Strength strength,
		float[] touches, int[] counts) {
		counts[0]++;
		WordEngine.Correction made = engine.correct(new Context(c.context.first, c.context.second, typed), strength, touches);
		if (made == null) return;
		counts[c.word.equals(letters.toLower(made.text.replace(" ", ""))) && made.text.indexOf(' ') < 0 ? 1 : 2]++;
	}
}
