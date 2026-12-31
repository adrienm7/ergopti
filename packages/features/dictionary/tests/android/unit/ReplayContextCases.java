// packages/features/dictionary/tests/android/unit/ReplayContextCases.java
package ergopti.dictionary;

import java.io.BufferedReader;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStreamReader;
import java.io.PrintStream;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Objects;

/**
 * Answers the shared cases (context.cases.json) with the
 * Java engine. The check that starts it (test-word-context.cjs) turns each
 * case into one line and compares the answers, so this needs no JSON reader:
 * « operation TAB arguments », answered by one line each.
 */
public final class ReplayContextCases {
	private final Letters letters;
	/** The rules of the keyboard, and those of the last « rules » line. */
	private final Rules shipped;
	private Rules rules;
	private final Map<String, Vocabulary> languages = new HashMap<>();
	/** The languages of a few words that stand in place of whole ones, until « forget-all ». */
	private final Map<String, Vocabulary> few = new HashMap<>();
	private final Map<String, KeyNeighbours> keyboards = new HashMap<>();
	private UserWords user;
	/** Whether the engines asked make the words agree, as the last « grammar » line said. */
	private boolean grammar = true;
	/** The coarse words of the engines asked, by language, as the last « coarse » line said. */
	private Map<String, List<String>> coarse = coarse("");

	private ReplayContextCases(Path catalog, String[] sources) throws IOException {
		letters = new Letters(read(catalog.resolve("common/charset.txt")));
		shipped = new Rules(read(catalog.resolve("languages/context.toml")));
		rules = shipped;
		user = new UserWords(letters, rules);
		for (String source : sources) {
			String[] sides = source.split("=");
			languages.put(sides[0], prepared(new Vocabulary(Files.readAllBytes(Measure.dictionary(catalog, sides[0], sides[1])),
				Files.readAllBytes(catalog.resolve("languages/" + sides[1] + "/context.txt")), letters)));
		}
	}

	/** The cases go through the prepared form, as in the app; Measure reads the sources themselves. */
	private Vocabulary prepared(Vocabulary read) throws IOException {
		ByteArrayOutputStream file = new ByteArrayOutputStream();
		read.write(file);
		return new Vocabulary(ByteBuffer.wrap(file.toByteArray()), letters);
	}

	private static String read(Path path) throws IOException {
		return new String(Files.readAllBytes(path), StandardCharsets.UTF_8);
	}

	/** Reads « letter,left,top,width,height;… ». */
	private static KeyNeighbours keyboard(String text) {
		List<KeyNeighbours.Key> keys = new ArrayList<>();
		for (String key : text.split(";")) {
			String[] f = key.split(",");
			KeyNeighbours.Key drawn = new KeyNeighbours.Key(character(f[0]), Float.parseFloat(f[1]), Float.parseFloat(f[2]),
				Float.parseFloat(f[3]), Float.parseFloat(f[4]));
			keys.add(f.length > 5 ? drawn.typing(character(f[5])) : drawn);
		}
		return new KeyNeighbours(keys);
	}

	/** A character, or « U+002C » for one that parts the fields. */
	private static String character(String field) {
		return field.startsWith("U+") ? String.valueOf((char) Integer.parseInt(field.substring(2), 16)) : field;
	}

	private Vocabulary language(String name) {
		return few.containsKey(name) ? few.get(name) : languages.get(name);
	}

	/** A whole text that a line holds in one field: its line breaks and its tabs have signs of their own. */
	private static String whole(String field) {
		return field.replace('\u001e', '\n').replace('\u001f', '\t');
	}

	/** Takes a language of a few words, or says that its files are refused. */
	private String few(String[] f) {
		try {
			few.put(f[1], prepared(new Vocabulary(whole(f[2]).getBytes(StandardCharsets.UTF_8),
				whole(f[3]).getBytes(StandardCharsets.UTF_8), letters)));
			return "";
		} catch (IllegalArgumentException | IOException refused) {
			return "refused";
		}
	}

	/** Whether an engine takes the rules of a language. */
	private String accepts(String name) {
		try {
			new WordEngine(letters, rules, named(name), named(name), new KeyNeighbours(new ArrayList<>()), user);
			return "accepted";
		} catch (IllegalArgumentException refused) {
			return "refused";
		}
	}

	private List<Vocabulary> named(String list) {
		List<Vocabulary> out = new ArrayList<>();
		for (String name : list.split(",")) if (!name.isEmpty()) out.add(language(name));
		return out;
	}

	/** The touches of a question that wrote nothing, « at,x,y,erased;… ». */
	private static List<Stray> strays(String[] f) {
		List<Stray> out = new ArrayList<>();
		if (f.length < 11 || f[10].isEmpty()) return out;
		for (String stray : f[10].split(";")) {
			String[] part = stray.split(",", -1);
			out.add(new Stray(Integer.parseInt(part[0]), Float.parseFloat(part[1]), Float.parseFloat(part[2]), part[3]));
		}
		return out;
	}

	/** The touches of a question, « x,y,x,y », or null when it has none. */
	private static float[] touches(String[] f) {
		if (f.length < 7 || f[6].isEmpty()) return null;
		String[] numbers = f[6].split(",");
		float[] out = new float[numbers.length];
		for (int i = 0; i < out.length; i++) out[i] = Float.parseFloat(numbers[i]);
		return out;
	}

	/** The letters expected at least one time in twenty, most likely first. */
	private static String likeliest(Map<Character, Float> shares) {
		List<Character> order = new ArrayList<>(shares.keySet());
		order.sort((a, b) -> shares.get(a).equals(shares.get(b)) ? a - b : Float.compare(shares.get(b), shares.get(a)));
		StringBuilder out = new StringBuilder();
		for (char letter : order) if (shares.get(letter) >= 0.05f) out.append(letter);
		return out.toString();
	}

	/** The scores a walk through all the words gives to some of them; each word must be known and come once. */
	private static String visited(Vocabulary vocabulary, String[] asked) {
		Map<String, Integer> found = new HashMap<>();
		vocabulary.each((text, score) -> {
			if (!vocabulary.knows(text)) throw new IllegalStateException("not a known word: " + text);
			if (found.put(text, score) != null) throw new IllegalStateException("twice: " + text);
		});
		StringBuilder out = new StringBuilder(found.size() > 100000 ? "many" : "" + found.size());
		for (String word : asked) out.append('|').append(word).append(' ').append(found.get(word));
		return out.toString();
	}

	/** « on » or « off », as a line of the cases writes it. */
	private static boolean switched(String value) {
		if (!value.equals("on") && !value.equals("off")) throw new IllegalArgumentException("on or off: " + value);
		return value.equals("on");
	}

	/** The coarse words of each language, « fr=un,deux;en=one ». */
	private static Map<String, List<String>> coarse(String text) {
		Map<String, List<String>> out = new HashMap<>();
		if (text.isEmpty()) return out;
		for (String list : text.split(";")) {
			String[] part = list.split("=");
			out.put(part[0], Arrays.asList(part[1].split(",")));
		}
		return out;
	}

	private String answer(String[] f) {
		switch (f[0]) {
			case "keyboard":
				keyboards.put(f[1], keyboard(f[2]));
				return "";
			case "rules":
				rules = new Rules(whole(f[1]));
				user = new UserWords(letters, rules);
				return "";
			case "vocabulary":
				return few(f);
			case "accepts":
				return accepts(f[1]);
			case "saved":
				return user.save().trim().replace('\n', '|').replace('\t', '\u001f');
			case "forget-all":
				rules = shipped;
				few.clear();
				user = new UserWords(letters, rules);
				grammar = true;
				coarse = coarse("");
				return "";
			case "coarse":
				coarse = coarse(f[1]);
				return "";
			case "grammar":
				grammar = switched(f[1]);
				return "";
			case "learn":
				user.learn(Context.of(f[2], rules.elisions(f[1]), rules.shortened(f[1]), letters), f[3]);
				return "";
			case "keep":
				user.keep(f[1]);
				return "";
			case "forget":
				user.forget(f[1]);
				return "";
			case "reload":
				String saved = user.save();
				user = new UserWords(letters, rules);
				user.load(saved);
				return "";
			case "words":
				return String.join("|", user.words());
			case "each":
				return visited(language(f[1]), f[2].split(","));
			case "context":
				Context read = Context.of(f[2], rules.elisions(f[1]), rules.shortened(f[1]), letters);
				return read.first + "|" + read.second + "|" + read.typed;
			case "min-times":
				user.setMinTimes(Integer.parseInt(f[1]));
				return "";
			case "suggest":
			case "correct":
			case "mend":
			case "join":
			case "next-letters":
			case "alternatives":
			case "language-of":
				Context context = Context.of(f[5], rules.elisions(f[1].split(",")[0]), rules.shortened(f[1].split(",")[0]), letters);
				WordEngine engine = new WordEngine(letters, rules, named(f[1]), named(f[2]), keyboards.get(f[3]), user);
				engine.grammar(grammar);
				engine.setCoarse(coarse);
				Rules.Strength strength = Rules.Strength.valueOf(f[4].toUpperCase(Locale.ROOT));
				if (f[0].equals("correct") || f[0].equals("mend") || f[0].equals("join")) {
					String next = f.length > 8 && !f[8].isEmpty() ? f[8] : null;
					WordEngine.Correction made = f[0].equals("join") ? engine.join(context, next, strength)
						: f[0].equals("mend") ? engine.mend(f[5], next, strength, touches(f))
						: engine.correct(context, next, f.length > 9 && !f[9].isEmpty() ? f[9] : null, strength, touches(f), strays(f));
					return made == null ? "" : made.kind.toString().toLowerCase(Locale.ROOT) + "|" + made.text;
				}
				if (f[0].equals("language-of")) return Objects.toString(engine.languageOf(context), "");
				if (f[0].equals("next-letters")) return likeliest(engine.nextLetters(context));
				if (f[0].equals("alternatives")) return String.join("|", engine.alternatives(context, Integer.parseInt(f[7])));
				List<String> texts = new ArrayList<>();
				List<WordEngine.Suggestion> offers = f.length > 7 && !f[7].isEmpty()
					? engine.suggest(context, strength, Integer.parseInt(f[7])) : engine.suggest(context, strength);
				for (WordEngine.Suggestion offer : offers) texts.add(offer.text);
				return String.join("|", texts);
			default:
				throw new IllegalArgumentException("unknown operation " + f[0]);
		}
	}

	/** @param arguments The catalog folder, then « fr=french » for each language. */
	public static void main(String[] arguments) throws IOException {
		String[] sources = Arrays.copyOfRange(arguments, 1, arguments.length);
		ReplayContextCases replay = new ReplayContextCases(Paths.get(arguments[0]), sources);
		BufferedReader lines = new BufferedReader(new InputStreamReader(System.in, StandardCharsets.UTF_8));
		PrintStream out = new PrintStream(System.out, false, "UTF-8");
		for (String line = lines.readLine(); line != null; line = lines.readLine()) {
			out.println(replay.answer(line.split("\t", -1)));
		}
		out.flush();
	}
}
