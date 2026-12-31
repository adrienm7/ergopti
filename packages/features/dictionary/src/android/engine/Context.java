// packages/features/dictionary/src/android/engine/Context.java
package ergopti.dictionary;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.List;

/**
 * What stands before the cursor: the word being typed and the two before it.
 * Reads a text the way build-word-context.cjs read the sentences.
 */
public final class Context {
	/** The start of a sentence. */
	public static final String START = "^";
	/** A number, a quote or a bracket: nothing to rank from. */
	public static final String BREAK = "#";

	/** The word before the first one, in lower case; empty when unknown. */
	public final String third;
	/** The word before the previous one, in lower case; empty when unknown. */
	public final String first;
	/** The previous word, in lower case, START or BREAK. */
	public final String second;
	/** The letters of the word being typed, as typed; empty after a space. */
	public final String typed;

	/** The words of the text before, in lower case, the last one last: they tell the language. */
	public final List<String> earlier;
	/** How many of these stand before the current stretch of words, and the mark that opened it. */
	private final int cut;
	private final String opening;

	/** The signs that a capital goes through, as Shift does: quotes, brackets and what opens a Spanish sentence. */
	private static final String CROSSED = "\"'’‘“”„‚‹›«»()[]{}¿¡";

	/** Whether the next word takes a capital. */
	private final boolean capital;

	public Context(String first, String second, String typed) {
		this("", first, second, typed, Collections.<String>emptyList(), 0, second, false);
	}

	private Context(String third, String first, String second, String typed, List<String> earlier, int cut, String opening,
			boolean capital) {
		this.third = third;
		this.first = first;
		this.second = second;
		this.typed = typed;
		this.earlier = earlier;
		this.cut = cut;
		this.opening = opening;
		this.capital = capital;
	}

	/**
	 * A word before the typed one, 0 for the previous one: START or BREAK where the stretch of words begins, « » beyond it.
	 */
	String back(int at) {
		if (earlier.isEmpty()) return at == 0 ? second : at == 1 ? first : at == 2 ? third : "";
		int place = earlier.size() - 1 - at;
		return place >= cut ? earlier.get(place) : place == cut - 1 ? opening : "";
	}

	/**
	 * @param before The text before the cursor; its last hundred characters are enough.
	 * @param elisions What stands before an apostrophe as a word of its own.
	 */
	public static Context of(String before, String[] elisions, Letters letters) {
		return of(before, elisions, new String[0], letters);
	}

	/**
	 * The same where some dots end no sentence.
	 *
	 * @param shortened What a dot shortens, in lower case and without its last dot: « etc », « p. ex » (Rules.shortened).
	 */
	public static Context of(String before, String[] elisions, String[] shortened, Letters letters) {
		List<String> cut = Arrays.asList(elisions);
		List<String> earlier = new ArrayList<String>();
		String oldest = "";
		String older = "";
		String previous = START;
		String opening = START;
		int first = 0;
		boolean capital = true;
		int i = 0;
		while (i < before.length()) {
			char c = before.charAt(i);
			if (Character.isLetter(c)) {
				int end = i;
				while (end < before.length() && isInWord(before.charAt(end))) end++;
				String word = before.substring(i, end).replace('\'', Letters.APOSTROPHE);
				i = end;
				for (int mark = word.indexOf(Letters.APOSTROPHE); mark > 0; mark = word.indexOf(Letters.APOSTROPHE)) {
					String head = letters.toLower(word.substring(0, mark));
					if (head == null || !cut.contains(head)) break;
					oldest = older;
					older = previous;
					previous = head + Letters.APOSTROPHE;
					earlier.add(previous);
					capital = false;
					word = word.substring(mark + 1);
				}
				if (end == before.length()) return at(oldest, older, previous, word, earlier, first, opening, capital);
				capital = false;
				if (word.isEmpty()) continue;
				String lower = letters.toLower(word);
				oldest = older;
				older = previous;
				previous = lower == null ? BREAK : lower;
				if (lower != null) earlier.add(lower);
				else {
					opening = BREAK;
					first = earlier.size();
				}
				continue;
			}
			if (".!?…:;\n".indexOf(c) >= 0) {
				older = "";
				previous = c == '.' && isShortened(before, i, shortened) ? BREAK : START;
				// « comme… nous a dit »: what follows an ellipsis may go on with the sentence.
				opening = c == '…' || (i > 0 && before.charAt(i - 1) == '.') ? BREAK : previous;
				first = earlier.size();
			} else if (Character.isDigit(c) || ",()«»\"“”–—".indexOf(c) >= 0) {
				older = "";
				previous = BREAK;
				opening = previous;
				first = earlier.size();
			}
			capital = isCapitalAfter(before, i, shortened, capital);
			i++;
		}
		return at(oldest, older, previous, "", earlier, first, opening, capital);
	}

	private static Context at(String oldest, String older, String previous, String typed, List<String> earlier, int cut,
			String opening, boolean capital) {
		String first = known(older, previous);
		return new Context(first.isEmpty() ? "" : known(oldest, first), first, previous, typed, earlier, cut, opening, capital);
	}

	/**
	 * Whether a word takes a capital after the sign at a place, as Shift does: what « : », « ; » or dots leave open goes on
	 * in small letters although it is ranked as a start, and a French quote after « : » opens a sentence.
	 *
	 * @param was Whether it did before that sign, which spaces and the signs of CROSSED leave as it was.
	 */
	private static boolean isCapitalAfter(String before, int at, String[] shortened, boolean was) {
		char c = before.charAt(at);
		if (c == '.') return !before.startsWith("...", Math.max(0, at - 2)) && !isShortened(before, at, shortened);
		if ("!?\n".indexOf(c) >= 0) return true;
		if (c == '«') return was || followsColon(before, at);
		return was && (isSpace(c) || CROSSED.indexOf(c) >= 0);
	}

	/** Whether « : » stands before a sign; asked only where no capital is due, so that something other than a space does. */
	private static boolean followsColon(String before, int at) {
		int i = at - 1;
		while (isSpace(before.charAt(i))) i--;
		return before.charAt(i) == ':';
	}

	/** Whether it is a space, those that do not break included. */
	private static boolean isSpace(char c) {
		return Character.isWhitespace(c) || c == '\u00a0' || c == '\u202f';
	}

	/** Whether the dot at a place only shortens what stands before it. */
	private static boolean isShortened(String before, int dot, String[] shortened) {
		for (String head : shortened) {
			int start = dot - head.length();
			boolean isWhole = start == 0 || (start > 0 && !Character.isLetterOrDigit(before.charAt(start - 1)));
			if (isWhole && before.regionMatches(true, start, head, 0, head.length())) return true;
		}
		return false;
	}

	private static boolean isInWord(char c) {
		return Character.isLetter(c) || c == '\'' || c == Letters.APOSTROPHE;
	}

	/** The older word counts only beside a real previous word. */
	private static String known(String older, String previous) {
		return previous.equals(START) || previous.equals(BREAK) ? "" : older;
	}

	/** The same place in the text with other letters typed. */
	Context typing(String letters) {
		return new Context(third, first, second, letters, earlier, cut, opening, capital);
	}

	/** The context of the previous word, for another one in its place; what stood further away is forgotten. */
	Context ofPrevious() {
		String previous = first.isEmpty() ? BREAK : first;
		return new Context("", third, previous, "", Collections.<String>emptyList(), 0, previous, false);
	}

	/** Whether the next word starts a sentence. */
	public boolean startsSentence() {
		return second.equals(START);
	}

	/** Whether the next word takes a capital: not each start does, « : » and « … » are followed by small letters. */
	public boolean takesCapital() {
		return capital;
	}
}
