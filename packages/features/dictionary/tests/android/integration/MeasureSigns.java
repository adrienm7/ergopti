// packages/features/dictionary/tests/android/integration/MeasureSigns.java
package ergopti.dictionary;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.Locale;
import java.util.Random;

/**
 * Measures the letters a finger missed for the sign or the digit beside them
 * (« ;e suis »), on keyboards that show signs: how many come back, and how much
 * of a text full of signs, numbers and smileys would be changed.
 *
 * MeasureSigns <catalog> <language> <folder> <sentences> <texts with signs> [--show]
 */
public final class MeasureSigns {
	/** The keys of a keyboard: what each types alone, then with Shift; its rows start this far to the right. */
	private static final String[][] KEYBOARDS = {
		{ "ergopti", "1234567890", "èyowbfghcxz", "aieu.vsntrq", "êéàj,kmdlp'", "", "ÈYOWBFGHCXZ", "AIEU:VSNTRQ", "ÊÉÀJ;KMDLP?" },
		{ "azerty", "&é\"'(-è_çà)", "azertyuiop^", "qsdfghjklmù", "wxcvbn,;:!", "1234567890°", "AZERTYUIOP¨", "QSDFGHJKLM%", "WXCVBN?./§" },
		{ "qwerty", "1234567890-", "qwertyuiop[", "asdfghjkl;'", "zxcvbnm,./", "!@#$%^&*()_", "QWERTYUIOP{", "ASDFGHJKL:\"", "ZXCVBNM<>?" },
	};
	private static final float[] SHIFTS = { 0, 0, 0.25f, 0.75f };
	private static final int ROWS = 4;
	private static final long SEED = 11;
	private static final int WANTED = 3000;
	private static final int TRIES = 60;
	private static final float SPREAD = 0.35f;

	private MeasureSigns() {}

	/** A keyboard, with the space under it. */
	private static List<KeyNeighbours.Key> keys(String[] keyboard) {
		List<KeyNeighbours.Key> keys = new ArrayList<>();
		for (int row = 0; row < ROWS; row++) {
			String alone = keyboard[1 + row];
			String shifted = keyboard[1 + ROWS + row];
			for (int i = 0; i < alone.length(); i++) {
				KeyNeighbours.Key key = new KeyNeighbours.Key(alone.substring(i, i + 1), i + SHIFTS[row], row, 1, 1);
				keys.add(i < shifted.length() ? key.typing(shifted.substring(i, i + 1)) : key);
			}
		}
		keys.add(new KeyNeighbours.Key(" ", 3, ROWS, 5, 1));
		return keys;
	}

	private static KeyNeighbours.Key keyOf(List<KeyNeighbours.Key> keys, char c) {
		for (KeyNeighbours.Key key : keys) if (key.letter.charAt(0) == c || key.others.indexOf(c) >= 0) return key;
		return null;
	}

	/** A touch meant for one key that another one answers, or null when none did. */
	private static float[] touch(List<KeyNeighbours.Key> keys, KeyNeighbours.Key meant, KeyNeighbours.Key answers, Random random) {
		for (int i = 0; i < TRIES; i++) {
			float x = meant.aimX + (float) random.nextGaussian() * SPREAD;
			float y = meant.aimY + (float) random.nextGaussian() * SPREAD;
			KeyNeighbours.Key best = null;
			for (KeyNeighbours.Key key : keys) if (best == null || square(key, x, y) < square(best, x, y)) best = key;
			if (best == answers) return new float[] { x, y };
		}
		return null;
	}

	private static float square(KeyNeighbours.Key key, float x, float y) {
		return (x - key.aimX) * (x - key.aimX) + (y - key.aimY) * (y - key.aimY);
	}

	/** Where the finger fell for each character of a text, typed as meant; null when a key is missing. */
	private static float[] places(List<KeyNeighbours.Key> keys, String text, Random random) {
		float[] out = new float[2 * text.length()];
		for (int i = 0; i < text.length(); i++) {
			KeyNeighbours.Key key = keyOf(keys, text.charAt(i));
			float[] fell = key == null ? null : touch(keys, key, key, random);
			if (fell == null) return null;
			System.arraycopy(fell, 0, out, 2 * i, 2);
		}
		return out;
	}

	private static String nextOf(String line, int end, String[] elisions, Letters letters) {
		int at = end;
		while (at < line.length() && !Character.isLetterOrDigit(line.charAt(at)) && ".!?,;:".indexOf(line.charAt(at)) < 0) at++;
		if (at == line.length() || ".!?;:".indexOf(line.charAt(at)) >= 0) return Context.START;
		if (!Character.isLetter(line.charAt(at))) return Context.BREAK;
		int to = at;
		while (to < line.length() && (Character.isLetter(line.charAt(to)) || line.charAt(to) == '’')) if (line.charAt(to++) == '’') break;
		return letters.toLower(line.substring(at, to));
	}

	public static void main(String[] arguments) throws IOException {
		Path catalog = Paths.get(arguments[0]);
		String language = arguments[1];
		boolean isShown = arguments.length > 5;
		Letters letters = new Letters(Measure.read(catalog.resolve("common/charset.txt")));
		Rules rules = new Rules(Measure.read(catalog.resolve("languages/context.toml")));
		Vocabulary vocabulary = new Vocabulary(Files.readAllBytes(Measure.dictionary(catalog, language, arguments[2])),
			Files.readAllBytes(catalog.resolve("languages/" + arguments[2] + "/context.txt")), letters);
		List<Vocabulary> all = Collections.singletonList(vocabulary);
		String[] elisions = rules.elisions(language);
		String[] lines = Measure.read(Paths.get(arguments[3])).replace('\'', Letters.APOSTROPHE).split("\n");
		for (String[] keyboard : KEYBOARDS) {
			List<KeyNeighbours.Key> keys = keys(keyboard);
			WordEngine engine = new WordEngine(letters, rules, all, all, new KeyNeighbours(keys), new UserWords(letters, rules));
			KeyNeighbours near = new KeyNeighbours(keys);
			int asked = 0, alone = 0, wrongAlone = 0, repaired = 0, wrong = 0;
			Random random = new Random(SEED);
			for (int turn = 0; turn < 40 * WANTED && asked < WANTED; turn++) {
				String line = lines[random.nextInt(lines.length)];
				int at = random.nextInt(line.length());
				char meant = line.charAt(at);
				if (!Character.isLetter(meant)) continue;
				int start = at, end = at;
				while (start > 0 && !Character.isWhitespace(line.charAt(start - 1))) start--;
				while (end < line.length() && (Character.isLetter(line.charAt(end)) || line.charAt(end) == '’')) end++;
				String right = line.substring(start, end);
				if (right.length() < 2 || !isWord(right)) continue;
				KeyNeighbours.Key key = keyOf(keys, meant);
				if (key == null) continue;
				List<KeyNeighbours.Key> signs = new ArrayList<>();
				for (KeyNeighbours.Key other : keys) if (key.touches(other) && !Character.isLetter(other.letter.charAt(0)) && !other.letter.equals(" ")) signs.add(other);
				if (signs.isEmpty()) continue;
				KeyNeighbours.Key sign = signs.get(random.nextInt(signs.size()));
				float[] fell = touch(keys, key, sign, random);
				float[] places = places(keys, right, random);
				if (fell == null) continue;
				String typed = Character.isUpperCase(meant) && !sign.others.isEmpty() ? sign.others : sign.letter;
				String token = line.substring(start, at) + typed + line.substring(at + 1, end);
				if (places != null) System.arraycopy(fell, 0, places, 2 * (at - start), 2);
				asked++;
				WordEngine.Correction first = engine.mend(line.substring(0, start) + token, null, Rules.Strength.NORMAL, places);
				WordEngine.Correction then = first != null ? first
					: engine.mend(line.substring(0, start) + token, nextOf(line, end, elisions, letters), Rules.Strength.NORMAL, places);
				if (first != null && first.text.equals(right)) alone++;
				else if (first != null) wrongAlone++;
				if (then != null && then.text.equals(right)) repaired++;
				else if (then != null) wrong++;
				if (isShown && (then == null || !then.text.equals(right))) System.out.println("  " + line.substring(Math.max(0, start - 20), start) + "[" + token + "] " + line.substring(end) + " => " + (then == null ? "" : then.text) + " (" + right + ")");
			}
			System.out.println(String.format(Locale.ROOT, "%s: %d signs in the place of a letter, repaired %s %%, wrong %s %%; with the next word, repaired %s %%, wrong %s %%",
				keyboard[0], asked, Measure.percent(alone, asked), Measure.percent(wrongAlone, asked), Measure.percent(repaired, asked), Measure.percent(wrong, asked)));
			commas(engine, keys, keyboard[0], lines, elisions, letters);
			int[] kept = new int[2];
			for (String line : lines) kept(engine, keys, line, elisions, letters, kept, isShown);
			System.out.println(String.format(Locale.ROOT, "%s: %d right words with signs, changed %d", keyboard[0], kept[0], kept[1]));
			kept = new int[2];
			// The space forgotten after each sign.
			for (String line : lines) kept(engine, keys, line.replaceAll("([,;:.!?]) ", "$1"), elisions, letters, kept, isShown);
			System.out.println(String.format(Locale.ROOT, "%s: %d signs without their space, changed %d", keyboard[0], kept[0], kept[1]));
			kept = new int[2];
			for (String line : Measure.read(Paths.get(arguments[4])).split("\n")) if (!line.startsWith("#")) kept(engine, keys, line, elisions, letters, kept, isShown);
			System.out.println(String.format(Locale.ROOT, "%s: %d codes, prices, smileys, addresses, changed %d", keyboard[0], kept[0], kept[1]));
		}
	}

	/** The letters beside a character that a finger may hit for it. */
	private static List<String> around(List<KeyNeighbours.Key> keys, char meant) {
		KeyNeighbours.Key key = keyOf(keys, meant);
		List<String> found = new ArrayList<>();
		for (KeyNeighbours.Key other : keys) {
			if (key != null && other != key && key.touches(other) && Character.isLetter(other.letter.charAt(0))) found.add(other.letter);
		}
		return found;
	}

	/** Puts the letter beside « , » in its place after each word, then a letter brushed after each word that has none. */
	private static void commas(WordEngine engine, List<KeyNeighbours.Key> keys, String keyboard, String[] lines, String[] elisions,
			Letters letters) {
		Random random = new Random(SEED);
		int[] asked = new int[2];
		int[] given = new int[2];
		for (String line : lines) {
			for (int at = 1; at < line.length(); at++) {
				boolean isComma = line.startsWith(", ", at);
				if (!isComma && line.charAt(at) != ' ') continue;
				int start = at;
				while (start > 0 && Character.isLetter(line.charAt(start - 1))) start--;
				List<String> hit = at - start < 3 ? Collections.<String>emptyList() : around(keys, isComma ? ',' : line.charAt(at - 1));
				if (hit.isEmpty() || !Character.isLowerCase(line.charAt(start))) continue;
				String text = line.substring(0, at) + hit.get(random.nextInt(hit.size()));
				String next = nextOf(line, isComma ? at + 1 : at, elisions, letters);
				WordEngine.Correction made = engine.correct(Context.of(text, elisions, letters), null, Rules.Strength.NORMAL, null);
				if (made == null) made = engine.correct(Context.of(text, elisions, letters), next, Rules.Strength.NORMAL, null);
				int kind = isComma ? 0 : 1;
				asked[kind]++;
				if (made != null && made.text.equals(line.substring(start, at) + ",")) given[kind]++;
			}
		}
		System.out.println(String.format(Locale.ROOT, "%s: %d commas typed as a letter, repaired %s %%; %d letters brushed after a word, %d made a comma",
			keyboard, asked[0], Measure.percent(given[0], Math.max(1, asked[0])), asked[1], given[1]));
	}

	private static boolean isWord(String text) {
		for (char c : text.toCharArray()) if (!Character.isLetter(c) && c != '’') return false;
		return true;
	}

	/** Asks about every piece of a right text that holds a sign: at its last character, then with what follows. */
	private static void kept(WordEngine engine, List<KeyNeighbours.Key> keys, String line, String[] elisions, Letters letters, int[] counts, boolean isShown) {
		Random random = new Random(SEED);
		for (int start = 0; start < line.length(); start++) {
			if (Character.isWhitespace(line.charAt(start)) || (start > 0 && !Character.isWhitespace(line.charAt(start - 1)))) continue;
			int end = start;
			while (end < line.length() && !Character.isWhitespace(line.charAt(end))) end++;
			String token = line.substring(start, end);
			if (isWord(token)) continue;
			counts[0]++;
			float[] places = places(keys, token, random);
			String before = line.substring(0, end);
			WordEngine.Correction made = engine.mend(before, null, Rules.Strength.NORMAL, places);
			if (made == null) made = engine.mend(before, nextOf(line, end, elisions, letters), Rules.Strength.NORMAL, places);
			if (made == null) continue;
			counts[1]++;
			if (isShown) System.out.println("  right: " + line.substring(Math.max(0, start - 20), start) + "[" + token + "] => " + made.text);
		}
	}
}
