package keyboard;

import java.nio.charset.StandardCharsets;
import java.util.List;
import java.util.Locale;

/**
 * What the application says in one language, as the build packs it (phone-texts.cjs): how the language counts, then a line
 * for each text. A text is found by its number and decoded when it is shown, so opening the keyboard reads none of them.
 */
final class Catalogue {

	/** Between the forms of a counted text. */
	private static final String FORMS = "\u001f";

	private final byte[] bytes;
	/** Where each line starts, and one past the end. */
	private final int[] starts;

	Catalogue(byte[] bytes) {
		this.bytes = bytes;
		int lines = 1;
		for (byte b : bytes) if (b == '\n') lines++;
		starts = new int[lines + 1];
		int line = 0;
		for (int i = 0; i < bytes.length; i++) if (bytes[i] == '\n') starts[++line] = i + 1;
		starts[lines] = bytes.length + 1;
	}

	/** The language of the application among those of the phone, in its order: the first one of the list when it has none. */
	static String language(String[] languages, List<String> phone) {
		for (String tag : phone) {
			String asked = tag.split("[-_]")[0].toLowerCase(Locale.ROOT);
			for (String line : languages) {
				String[] codes = line.split(" ");
				if (java.util.Arrays.asList(codes).contains(asked)) return codes[0];
			}
		}
		return languages[0];
	}

	/** A text by its number. */
	String text(int number) {
		return line(number + 1);
	}

	/** The form of a counted text that a number takes. */
	String text(int number, int count) {
		String[] rules = line(0).split(";", -1);
		int form = 0;
		while (!holds(rules[form], count)) form++;
		return text(number).split(FORMS)[form];
	}

	private String line(int i) {
		return new String(bytes, starts[i], starts[i + 1] - starts[i] - 1, StandardCharsets.UTF_8);
	}

	/** Whether every test of a form holds: « 10=2-4&100!12-14 ». */
	private static boolean holds(String tests, int count) {
		if (tests.isEmpty()) return true;
		for (String test : tests.split("&")) {
			String[] parts = test.split("[=!-]");
			int mod = Integer.parseInt(parts[0]);
			int left = mod == 0 ? count : count % mod;
			boolean isIn = left >= Integer.parseInt(parts[1]) && left <= Integer.parseInt(parts[2]);
			if (isIn == test.contains("!")) return false;
		}
		return true;
	}
}
