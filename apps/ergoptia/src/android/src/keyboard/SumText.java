package keyboard;

/** Where the sum that a text ends with begins, and what its letters are. The rule of typed_sum.lua. */
final class SumText {

	/** What a run of letters is in a sum. */
	enum Word {
		/** A word of the text, or a name the sum knows nothing of. */
		NONE,
		/** The « e » of « 1e3 ». */
		EXPONENT,
		/** An « x » between two numbers. */
		TIMES,
		CONSTANT,
		FUNCTION,
	}

	private static final String SUPERSCRIPTS = "⁰¹²³⁴⁵⁶⁷⁸⁹⁻";
	private static final String RAISED = "0123456789-";
	private static final String SIGNS = "+-−–*×/÷:^%()√π";

	final String s;
	final int end;

	/** @param s The text before « = ». */
	SumText(String s) {
		this.s = s;
		this.end = s.length();
	}

	/** The character there, 0 outside the text. */
	char at(int i) {
		return i >= 0 && i < end ? s.charAt(i) : 0;
	}

	boolean digit(int i) {
		return at(i) >= '0' && at(i) <= '9';
	}

	/** A tab is a space here, as in the other ports. */
	boolean space(int i) {
		return at(i) == '\t' || Character.isSpaceChar(at(i));
	}

	boolean mark(int i) {
		return at(i) == '.' || at(i) == ',';
	}

	boolean letter(int i) {
		return (Character.isLetter(at(i)) && at(i) != 'π') || Character.isSurrogate(at(i));
	}

	static boolean minus(char x) {
		return x == '-' || x == '−' || x == '–';
	}

	/** What a superscript raises to: a digit or a minus, 0 for any other sign. */
	char raised(int i) {
		int x = at(i) == 0 ? -1 : SUPERSCRIPTS.indexOf(at(i));
		return x < 0 ? 0 : RAISED.charAt(x);
	}

	/** Whether a value ends there, so that a sign may follow it at once. */
	private boolean value(int i) {
		return digit(i) || raised(i) != 0 || (at(i) != 0 && ")π!°".indexOf(at(i)) >= 0);
	}

	private int past(int i, int step) {
		while (space(i)) i += step;
		return i;
	}

	/** The end of the run of letters that begins there. */
	int wordEnd(int i) {
		while (letter(i)) i++;
		return i;
	}

	private int wordStart(int i) {
		while (letter(i - 1)) i--;
		return i;
	}

	/** Whether the « x » there stands between two numbers. */
	private boolean times(int i) {
		int before = past(i - 1, -1),
			after = past(i + 1, 1);
		if (!value(before)) {
			String constant = s.substring(wordStart(before + 1), before + 1);
			if (!constant.equals("e") && !constant.equalsIgnoreCase("pi")) return false;
		}
		return digit(after) || mark(after) || letter(after) || minus(at(after)) || "(√π".indexOf(at(after)) >= 0;
	}

	/** Whether the « e » there is the exponent of the number it touches: « 1e3 », « 1,5E-3 ». */
	boolean exponent(int i) {
		boolean signed = minus(at(i + 1)) || at(i + 1) == '+';
		return (at(i) == 'e' || at(i) == 'E') && digit(i - 1) && digit(signed ? i + 2 : i + 1);
	}

	/** The function that this name gives in any language, or null. */
	static String function(String name) {
		String lower = name.toLowerCase(java.util.Locale.ROOT);
		for (int i = 0; i < Shared.SumNames.NAMES_NAME.length; i++) if (
			Shared.SumNames.NAMES_NAME[i].equals(lower)
		) return Shared.SumNames.NAMES_FUNCTION[i];
		return null;
	}

	/** What the letters from first to last, excluded, are. */
	Word word(int first, int last) {
		String word = s.substring(first, last);
		if (last == first + 1 && exponent(first)) return Word.EXPONENT;
		if (word.equals("x")) return times(first) ? Word.TIMES : Word.NONE;
		if (at(last) == '(') return function(word) == null ? Word.NONE : Word.FUNCTION;
		if (digit(last)) return Word.NONE;
		if (word.equalsIgnoreCase("pi")) return Word.CONSTANT;
		// « 2e » is « second » in French, and « E » is any capital.
		return word.equals("e") && !value(first - 1) ? Word.CONSTANT : Word.NONE;
	}

	/** Where the sum begins, or -1 when a name or a number stands right before it. */
	int start() {
		int i = end,
			depth = 0;
		for (; i > 0; i--) {
			char x = at(i - 1);
			if (letter(i - 1)) {
				int first = wordStart(i);
				if (word(first, i) == Word.NONE) {
					// An « x » that multiplies nothing is an unknown: « 2x + 3 = ».
					if (s.substring(first, i).equals("x")) return -1;
					// « sin (3+4) » and « 5 min (3+4) » are no functions, and no sum either.
					if (at(past(i, 1)) == '(' && function(s.substring(first, i)) != null) return -1;
					break;
				}
				i = first + 1;
			} else if (x == ')') depth++;
			else if (x == '(') depth--;
			else if (x == ';') {
				if (depth <= 0) break;
			} else if (x == '!' || x == '°' || raised(i - 1) != 0) {
				if (!value(i - 2)) break;
			} else if (!digit(i - 1) && !space(i - 1) && !mark(i - 1) && SIGNS.indexOf(x) < 0) break;
		}
		while (i < end && opens(i)) i++;
		if (at(i - 1) == '_' || letter(i - 1) || raised(i - 1) != 0) return -1;
		// A lone « e » after a word is a letter of the text, not 2.718…
		return at(i) == 'e' && letter(past(i - 1, -1)) ? -1 : i;
	}

	/**
	 * Whether this sign belongs to the text before the sum: « Total : 12 + 3 = », the dash of a list. A comma or a point
	 * at once before a digit is that number's: « .5 + 1 = ».
	 */
	private boolean opens(int i) {
		return space(i) || at(i) == ':' || at(i) == ')' || ((mark(i) || minus(at(i))) && space(i + 1));
	}
}
