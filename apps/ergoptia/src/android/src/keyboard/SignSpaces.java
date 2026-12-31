package keyboard;

import java.util.Arrays;
import java.util.List;
import java.util.regex.Pattern;

/**
 * The no-break spaces of French, beside its signs and inside its quotes: that of a space typed there, or one more. The next
 * character confirms it or shows that the sign was code, an address or a smiley. The rules are those of the computers
 * (typography/rules.lua), and typography_vectors.json holds them together. It only answers what to write.
 */
final class SignSpaces {

	/** What takes the place of the end of the text. */
	static final class Edit {

		final String erase, insert;

		Edit(String erase, String insert) {
			this.erase = erase;
			this.insert = insert;
		}
	}

	private static final String QUOTES = Shared.Tuning.TYPOGRAPHY_QUOTES,
		QUOTE_SPACE = Shared.Tuning.TYPOGRAPHY_QUOTE_SPACE,
		NO_BREAK = Shared.Tuning.TYPOGRAPHY_NO_BREAK,
		BLANKS = " \t\n\r" + NO_BREAK,
		SIGNS = Apart.FRENCH;
	private static final List<String> SCHEMES = Arrays.asList(Shared.Tuning.TYPOGRAPHY_URL_SCHEMES);
	/** The text before a place tells it from another by this much. */
	private static final int PLACE = Shared.Tuning.TYPOGRAPHY_PLACE_MOST;
	private static final String FENCE = "```";
	private static final Pattern FORMULA = Pattern.compile("[ \t]*=.*", Pattern.DOTALL),
		NUMBER = Pattern.compile("[0-9]+");

	/** A sign whose space the next character may take back: the end it wrote, and what was typed there. */
	private String written, typed;
	private char sign;
	/** Where the last edit was made, then the one given back: the text before it, and what was typed there. */
	private String[] last, kept;

	/** The cursor went elsewhere: nothing here is known any more. */
	void forget() {
		erased();
		kept = null;
	}

	/** A character was erased. */
	void erased() {
		written = null;
		last = null;
	}

	/** The last edit was undone, which gave this text back: its place is left alone. */
	void undone(String text) {
		if (last != null && text.endsWith(last[1])) kept = place(
			text.substring(0, text.length() - last[1].length()),
			last[1]
		);
		erased();
	}

	private static String[] place(String before, String typed) {
		return new String[] { before.substring(Math.max(0, before.length() - PLACE)), typed };
	}

	/** Whether this character may change a space: no text is read for the others. */
	static boolean reads(String key) {
		return (" " + NO_BREAK + QUOTES + SIGNS).contains(key);
	}

	/** What a list says of this character, after which the rest of its text comes; null when it has none. */
	private static String of(String[] list, char c) {
		for (String one : list) if (one.charAt(0) == c) return one.substring(1);
		return null;
	}

	/** Before a key writes: what was typed, when the key shows that the sign before it was no punctuation; or null. */
	Edit settles(String before, String key) {
		String end = written;
		erased();
		if (end == null || !before.endsWith(end) || BLANKS.contains(key)) return null;
		String next = of(Shared.Tuning.TYPOGRAPHY_AFTER_SIGN, sign);
		if (!next.contains(key)) return new Edit(end, typed);
		// « ?! », « ?) »: still a sentence, and still to confirm.
		written = end + key;
		typed += key;
		return null;
	}

	/**
	 * Once a key wrote its character: what the end of the text becomes, or null.
	 *
	 * @param text The text, with that character.
	 * @param apart The signs that the language of the text parts from the word: Predictor.apartIn.
	 */
	Edit after(String text, String apart) {
		int end = text.length() - 1;
		char c = text.charAt(end);
		String before = text.substring(0, end);
		Edit e =
			c == ' ' || NO_BREAK.indexOf(c) >= 0
				? space(before, c, apart)
				: c == QUOTES.charAt(0) && !apart.isEmpty()
					? new Edit("" + c, c + QUOTE_SPACE)
					: apart.indexOf(c) < 0
						? null
						: c == QUOTES.charAt(1)
							? closes(before, c)
							: sign(before, c);
		if (e == null) return null;
		String left = text.substring(0, text.length() - e.erase.length());
		if (code(before) || kept(text, left)) return null;
		last = place(left, e.erase);
		if (of(Shared.Tuning.TYPOGRAPHY_SIGN_SPACES, c) != null) {
			sign = c;
			written = e.insert;
			typed = e.erase;
		}
		return e;
	}

	/** Whether this edit would touch the place where one was given back. */
	private boolean kept(String text, String left) {
		if (kept == null) return false;
		int at = text.lastIndexOf(kept[0] + kept[1]);
		// A shorter beginning is the whole text before the place.
		if (at < 0 || (at > 0 && kept[0].length() < PLACE)) return false;
		return left.length() < at + kept[0].length() + kept[1].length();
	}

	// ----- The rule of each character -----

	/** A space after « is there already; one after a sign shows that it ended a word. */
	private static Edit space(String before, char c, String apart) {
		int n = before.length();
		if (n == 0 || apart.isEmpty()) return null;
		char previous = before.charAt(n - 1);
		if (NO_BREAK.indexOf(previous) >= 0) {
			boolean opened = n > 1 && before.charAt(n - 2) == QUOTES.charAt(0);
			return opened ? new Edit("" + previous + c, "" + previous) : null;
		}
		String space = apart.indexOf(previous) < 0 ? null : of(Shared.Tuning.TYPOGRAPHY_SIGN_SPACES, previous);
		if (c != ' ' || space == null || !glued(before.substring(0, n - 1), previous)) return null;
		return new Edit(previous + " ", space + previous + " ");
	}

	private static Edit closes(String before, char c) {
		if (before.endsWith(" ")) return new Edit(" " + c, QUOTE_SPACE + c);
		return before.isEmpty() || BLANKS.indexOf(before.charAt(before.length() - 1)) >= 0
			? null
			: new Edit("" + c, QUOTE_SPACE + c);
	}

	private static Edit sign(String before, char c) {
		String space = of(Shared.Tuning.TYPOGRAPHY_SIGN_SPACES, c);
		if (before.endsWith(" ")) {
			String word = before.substring(0, before.length() - 1);
			return prose(word, Shared.Tuning.TYPOGRAPHY_BEFORE_SPACED_SIGN) ? new Edit(" " + c, space + c) : null;
		}
		// « 12:30 »: a number takes its space only once another one follows the colon.
		boolean number = c == ':' && NUMBER.matcher(before.substring(wordStart(before))).matches();
		return number || !glued(before, c) ? null : new Edit("" + c, space + c);
	}

	/** Whether a text ends with a letter, a digit or one of these signs. */
	private static boolean prose(String text, String signs) {
		if (text.isEmpty()) return false;
		char c = text.charAt(text.length() - 1);
		return Character.isLetterOrDigit(c) || signs.indexOf(c) >= 0;
	}

	/** Whether a sign typed right after this text is the punctuation of its last word. */
	private static boolean glued(String text, char c) {
		String word = text.substring(wordStart(text));
		if (!prose(text, Shared.Tuning.TYPOGRAPHY_BEFORE_GLUED_SIGN) || codeWord(word)) return false;
		// A drive letter, the name of an emoji, the beginning of an address.
		return (
			c != ':' ||
			!(
				(word.length() == 1 && Character.isLetter(word.charAt(0))) ||
				word.indexOf(':') >= 0 ||
				SCHEMES.contains(Hotstrings.lower(word))
			)
		);
	}

	private static int wordStart(String text) {
		int i = text.length();
		while (i > 0 && BLANKS.indexOf(text.charAt(i - 1)) < 0) i--;
		return i;
	}

	// ----- Code -----

	/** Whether the character there may end a name. */
	private static boolean names(String text, int at) {
		return at >= 0 && (Character.isLetterOrDigit(text.charAt(at)) || text.charAt(at) == '_');
	}

	/** Whether a word is a path, an address, a file or a name of a program. */
	private static boolean codeWord(String word) {
		for (int i = 0; i < word.length(); i++) {
			char c = word.charAt(i);
			if (Shared.Tuning.TYPOGRAPHY_WORD_CHARS.indexOf(c) >= 0) return true;
			if (c == '(' && names(word, i - 1)) return true;
			if (c == '.' && names(word, i - 1) && names(word, i + 1)) return true;
		}
		return false;
	}

	/** Whether the end of a text is code: between braces, in a fence, or in a line that has a mark of code or a call. */
	private static boolean code(String text) {
		int braces = 0,
			fences = 0;
		for (int i = 0; i < text.length(); i++) {
			char c = text.charAt(i),
				previous = i == 0 ? ' ' : text.charAt(i - 1);
			// The brace of a smiley opens nothing.
			if (previous == ':' || previous == ';') continue;
			if (c == '{') braces++;
			else if (c == '}') braces = Math.max(0, braces - 1);
		}
		for (int i = text.indexOf(FENCE); i >= 0; i = text.indexOf(FENCE, i + FENCE.length())) fences++;
		String line = text.substring(text.lastIndexOf('\n') + 1);
		if (braces > 0 || fences % 2 == 1 || FORMULA.matcher(line).matches()) return true;
		for (String mark : Shared.Tuning.TYPOGRAPHY_LINE_MARKERS) if (line.contains(mark)) return true;
		return called(line);
	}

	/** Whether a line ends inside the parentheses of a call. */
	private static boolean called(String line) {
		java.util.ArrayDeque<Boolean> open = new java.util.ArrayDeque<Boolean>();
		for (int i = 0; i < line.length(); i++) {
			if (line.charAt(i) == '(') open.push(names(line, i - 1));
			else if (line.charAt(i) == ')') open.poll();
		}
		return open.contains(true);
	}
}
