package keyboard;

import ergopti.dictionary.*;
import java.nio.charset.StandardCharsets;
import java.nio.file.*;
import java.util.*;

/** A French of a few words, for what the whole one hides: each test chooses the words and how often they are said. */
final class Tiny {

	private static final Path DATA = Paths.get(System.getProperty("ergopti.dictionary")).resolve("catalog");

	private Tiny() {}

	static String read(String name) throws Exception {
		return new String(Files.readAllBytes(DATA.resolve(name)), StandardCharsets.UTF_8);
	}

	static Letters letters() throws Exception {
		return new Letters(read("common/charset.txt"));
	}

	static Rules rules() throws Exception {
		return new Rules(read("languages/context.toml"));
	}

	/** The French of the keyboard. */
	static Vocabulary french() throws Exception {
		return words(read("common/dictionaries/fr.txt"), read("languages/french/context.txt"));
	}

	static String dictionary(String frequent, String lexicon, String accents) {
		return (
			"# Words\n@format 1\n@language fr\n@frequent\n" +
			frequent +
			"\n@lexicon\n" +
			lexicon +
			"\n@accents\n" +
			(accents.isEmpty() ? "" : accents + "\n") +
			"@completions\n@end\n"
		);
	}

	/**
	 * @param words « score:words », the ones that may be offered.
	 * @param others How many words the dictionary has besides.
	 */
	static String context(String words, String pairs, int others) {
		int count = others;
		for (String line : words.split("\n")) count += line.split(" ").length;
		StringBuilder classes = new StringBuilder();
		for (int i = 0; i < count; i++) classes.append("00");
		return (
			"# Context\n@format 3\n@language fr\n@words\n" +
			words +
			"\n@pairs\n" +
			pairs +
			"\n@triples\n@classes\n" +
			classes +
			"\n@grammar\n00000000\n@nouns\n@end\n"
		);
	}

	static Vocabulary words(String dictionary, String context) throws Exception {
		return new Vocabulary(
			dictionary.getBytes(StandardCharsets.UTF_8),
			context.getBytes(StandardCharsets.UTF_8),
			letters()
		);
	}

	static WordEngine engine(Vocabulary words, UserWords user, List<KeyNeighbours.Key> keys) throws Exception {
		return new WordEngine(
			letters(),
			rules(),
			Collections.singletonList(words),
			Collections.singletonList(words),
			new KeyNeighbours(keys),
			user == null ? new UserWords(letters(), rules()) : user
		);
	}

	static WordEngine engine(String dictionary, String context) throws Exception {
		return engine(words(dictionary, context), null, new ArrayList<KeyNeighbours.Key>());
	}

	/** The place at the end of a text. */
	static Context place(String before) throws Exception {
		return Context.of(before, rules().elisions("fr"), rules().shortened("fr"), letters());
	}
}
