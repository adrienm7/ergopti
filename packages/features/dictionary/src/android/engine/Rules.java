// packages/features/dictionary/src/android/engine/Rules.java
package ergopti.dictionary;

import java.util.Arrays;
import java.util.HashMap;
import java.util.Map;

/**
 * The numbers of context.toml the engine decides with. The file has only
 * tables of whole numbers, lists of words and inline tables of strengths, so
 * this reads those and refuses a missing number instead of guessing one.
 */
public final class Rules {
	/** How much an aid does; the user's choice, beside its own switch. */
	public enum Strength {
		QUIET("quiet"), NORMAL("normal"), EAGER("eager");

		final String key;

		Strength(String key) {
			this.key = key;
		}
	}

	private final Map<String, String> values = new HashMap<String, String>();

	/** @param toml The content of context.toml. */
	public Rules(String toml) {
		String table = "";
		for (String raw : toml.split("\n")) {
			String line = raw.trim();
			if (line.isEmpty() || line.startsWith("#")) continue;
			if (line.startsWith("[")) {
				table = line.substring(1, line.length() - 1);
				continue;
			}
			int equals = line.indexOf('=');
			if (equals < 0) throw new IllegalArgumentException("context.toml: « " + line + " »");
			String key = table + "." + line.substring(0, equals).trim();
			String value = line.substring(equals + 1).trim();
			if (!value.startsWith("{")) values.put(key, value);
			else {
				for (String pair : value.substring(1, value.length() - 1).split(",")) {
					String[] sides = pair.split("=");
					values.put(key + "." + sides[0].trim(), sides[1].trim());
				}
			}
		}
	}

	private String text(String key) {
		String value = values.get(key);
		if (value == null) throw new IllegalArgumentException("context.toml: " + key + " is missing");
		return value;
	}

	/** A whole number, for instance « ranking.fallback_cost ». */
	public int number(String key) {
		return Integer.parseInt(text(key));
	}

	/** A whole number a language may leave out, 0 then. */
	public int numberIfAny(String key) {
		return values.containsKey(key) ? number(key) : 0;
	}

	/** The number a strength stands for, for instance « correction.margin ». */
	public int number(String key, Strength strength) {
		return number(key + "." + strength.key);
	}

	/** Whether a number is given for a strength. */
	public boolean has(String key, Strength strength) {
		return values.containsKey(key + "." + strength.key);
	}

	/** A list of words, for instance « languages.fr.stock_names ». */
	public String[] list(String key) {
		String list = text(key);
		String inside = list.substring(1, list.length() - 1).replace("\"", "").replace(" ", "");
		return inside.isEmpty() ? new String[0] : inside.split(",");
	}

	/** A list of texts that may hold spaces, empty when a language leaves it out. */
	public String[] texts(String key) {
		if (!values.containsKey(key)) return new String[0];
		String list = text(key).trim();
		String inside = list.substring(1, list.length() - 1).trim();
		if (inside.isEmpty()) return new String[0];
		String[] texts = inside.split(",");
		for (int i = 0; i < texts.length; i++) texts[i] = texts[i].trim().replace("\"", "");
		return texts;
	}

	/** What stands before an apostrophe as a word of its own in a language. */
	public String[] elisions(String language) {
		return list("languages." + language + ".elisions");
	}

	/** What a dot shortens without ending the sentence, in every language and in this one. */
	public String[] shortened(String language) {
		String[] common = texts("sentence.shortened");
		String[] own = texts("languages." + language + ".shortened");
		String[] all = Arrays.copyOf(common, common.length + own.length);
		System.arraycopy(own, 0, all, common.length, own.length);
		return all;
	}
}
