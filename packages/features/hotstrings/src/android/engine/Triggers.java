// packages/features/hotstrings/src/android/engine/Triggers.java
package ergopti.hotstrings;

import java.text.Normalizer;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.List;
import java.util.Locale;

/**
 * What an abbreviation meets among the hotstrings of the user, and the ones proposed for a text: the port of
 * hotstring_trigger_conflicts.js, which the editor of the computers runs. Both phones and it replay
 * trigger_advice.cases.json.
 */
public final class Triggers {

	/** These open a word without being a space or a sign of ASCII (utils_core.lua HOTSTRING_QUOTE_WORD_BOUNDARIES). */
	private static final String OPENING = "“”«\u00a0\u202f‘’‚„‹「『»›";
	private static final String VOWELS = "aeiouy";

	/** What an abbreviation meets. */
	public static final class Met {

		/** Those with the same abbreviation: only one of them would ever be written. */
		public final List<Exchange.Entry> taken = new ArrayList<Exchange.Entry>();
		/** Those that appear before it is whole. */
		public final List<Exchange.Entry> shorter = new ArrayList<Exchange.Entry>();
		/** Those that replace it when the typing goes on. */
		public final List<Exchange.Entry> longer = new ArrayList<Exchange.Entry>();
	}

	/** An abbreviation for a text. */
	public static final class Proposal {

		public final String trigger;
		public final boolean isFree;

		Proposal(String trigger, boolean isFree) {
			this.trigger = trigger;
			this.isFree = isFree;
		}
	}

	private final String ends;
	private final int shortest, longest, most, words;

	/**
	 * @param ends The characters that end a word.
	 * @param shortest The fewest signs of a proposal, the magic key aside, and `longest` the most.
	 * @param most The most proposals.
	 * @param words How many words give the initials.
	 */
	public Triggers(String ends, int shortest, int longest, int most, int words) {
		this.ends = ends;
		this.shortest = shortest;
		this.longest = longest;
		this.most = most;
		this.words = words;
	}

	/** Whether a character is part of a word: after it, no hotstring that wants the start of a word begins. */
	public static boolean isInWord(int c) {
		if (OPENING.indexOf(c) >= 0) return false;
		return (
			c > 127 || c == '@' || c == '_' || (c >= '0' && c <= '9') || (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z')
		);
	}

	public Met met(Exchange.Entry candidate, List<Exchange.Entry> others) {
		Met met = new Met();
		if (candidate.trigger.isEmpty()) return met;
		for (Exchange.Entry other : others) {
			if (other.trigger.isEmpty()) continue;
			if (isSame(candidate, other)) met.taken.add(other);
			else if (firesWithin(other, candidate)) met.shorter.add(other);
			else if (firesWithin(candidate, other)) met.longer.add(other);
		}
		return met;
	}

	/**
	 * Short abbreviations for a text, those that are free first.
	 * @param suffix The magic key, or nothing.
	 */
	public List<Proposal> proposals(String output, String suffix, List<Exchange.Entry> others) {
		List<Proposal> free = new ArrayList<Proposal>(),
			taken = new ArrayList<Proposal>();
		for (String spelling : spellings(output)) {
			Exchange.Entry candidate = new Exchange.Entry(spelling + suffix, output);
			boolean isFree = true;
			for (Exchange.Entry other : others) isFree &= other.trigger.isEmpty() || !isSame(candidate, other);
			(isFree ? free : taken).add(new Proposal(candidate.trigger, isFree));
		}
		free.addAll(taken);
		return free.subList(0, Math.min(most, free.size()));
	}

	private static boolean keepsCase(Exchange.Entry e) {
		return (e.flags & Exchange.STRICT) != 0;
	}

	/** One sign as it is compared; a whole word in small letters would end on another sigma than the one typed. */
	private static String folded(int c, boolean keepsCase) {
		String sign = new String(Character.toChars(c));
		return keepsCase ? sign : sign.toLowerCase(Locale.ROOT).replace('ς', 'σ');
	}

	private static String folded(String text, boolean keepsCase) {
		StringBuilder b = new StringBuilder();
		for (int i = 0; i < text.length(); i += Character.charCount(text.codePointAt(i))) b.append(
			folded(text.codePointAt(i), keepsCase)
		);
		return b.toString();
	}

	private static boolean isSame(Exchange.Entry a, Exchange.Entry b) {
		boolean keepsCase = keepsCase(a) && keepsCase(b);
		return folded(a.trigger, keepsCase).equals(folded(b.trigger, keepsCase));
	}

	/** Whether `other` is written while the abbreviation of `target` is typed. */
	private boolean firesWithin(Exchange.Entry other, Exchange.Entry target) {
		String typed = target.trigger;
		if (!folded(typed, keepsCase(other)).contains(folded(other.trigger, keepsCase(other)))) return false;
		boolean isImmediate = (other.flags & Exchange.AUTO) != 0;
		// One that does not wait is written on its last sign: only what comes before can be written first.
		int last = (target.flags & Exchange.AUTO) != 0 ? typed.offsetByCodePoints(typed.length(), -1) : typed.length();
		for (int end = 0; end < last; ) {
			int from = end;
			end += Character.charCount(typed.codePointAt(from));
			if (isImmediate ? endsWith(typed.substring(0, end), other) : from > 0 &&
				ends.indexOf(typed.codePointAt(from)) >= 0 &&
				endsWith(typed.substring(0, from), other)) return true;
		}
		return false;
	}

	/** Whether the abbreviation of an entry ends a text, where it may begin. */
	private static boolean endsWith(String text, Exchange.Entry e) {
		int signs = e.trigger.codePointCount(0, e.trigger.length());
		if (text.codePointCount(0, text.length()) < signs) return false;
		int at = text.offsetByCodePoints(text.length(), -signs);
		if (!folded(text.substring(at), keepsCase(e)).equals(folded(e.trigger, keepsCase(e)))) return false;
		return (e.flags & Exchange.WORD) == 0 || at == 0 || !isInWord(text.codePointBefore(at));
	}

	/** The words of a text in small letters and digits without accents. */
	private static List<String> plain(String text) {
		List<String> all = new ArrayList<String>();
		for (String word : text.split("[^\\p{L}\\p{M}\\p{N}]+")) {
			String plain = Normalizer.normalize(word, Normalizer.Form.NFD)
				.replaceAll("\\p{M}", "")
				.toLowerCase(Locale.ROOT)
				.replaceAll("[^a-z0-9]", "");
			if (!plain.isEmpty()) all.add(plain);
		}
		return all;
	}

	/** The initials, the first word without its vowels, its beginning, then that of two words: the shortest first. */
	private List<String> spellings(String output) {
		List<String> all = new ArrayList<String>(),
			plain = plain(output);
		if (plain.isEmpty()) return all;
		StringBuilder initials = new StringBuilder();
		for (String word : plain.subList(0, Math.min(words, plain.size()))) initials.append(word.charAt(0));
		add(all, initials.toString());
		String first = plain.get(0);
		StringBuilder bare = new StringBuilder(first.substring(0, 1));
		for (int i = 1; i < first.length(); i++) if (VOWELS.indexOf(first.charAt(i)) < 0) bare.append(first.charAt(i));
		for (int n = shortest; n <= longest; n++) add(all, start(bare.toString(), n));
		for (int n = shortest; n <= longest; n++) add(all, start(first, n));
		if (plain.size() > 1) add(all, start(first, 2) + start(plain.get(1), 2));
		Collections.sort(
			all,
			new Comparator<String>() {
				public int compare(String a, String b) {
					return a.length() - b.length();
				}
			}
		);
		return all;
	}

	private static String start(String word, int signs) {
		return word.substring(0, Math.min(signs, word.length()));
	}

	private void add(List<String> all, String spelling) {
		int n = spelling.length();
		if (n >= shortest && n <= longest && !all.contains(spelling)) all.add(spelling);
	}
}
