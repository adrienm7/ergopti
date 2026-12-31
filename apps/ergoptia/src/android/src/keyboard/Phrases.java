package keyboard;

import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.List;
import java.util.Locale;

/**
 * Which phrases are typed often enough to become hotstrings. The counts hold prints and never a text: this class does not
 * know how a print is made, PhraseBook gives them.
 */
final class Phrases {

	/** How often a phrase was typed. */
	static final class Count {

		final String print;
		/** None once the user wants no more of it. */
		int times;
		long day;

		Count(String print, int times, long day) {
			this.print = print;
			this.times = times;
			this.day = day;
		}

		boolean refused() {
			return times == 0;
		}
	}

	private static final Comparator<Count> LAST_FIRST = new Comparator<Count>() {
		public int compare(Count a, Count b) {
			return Long.compare(b.day, a.day);
		}
	};

	private Phrases() {}

	/** Whether this sign ends a phrase. */
	static boolean ends(String ch) {
		if (ch.equals("\n")) return true;
		for (String end : Shared.Phrases.ENDS) if (end.equals(ch)) return true;
		return false;
	}

	/** The phrase that ends where this text does, or null when it does not count. */
	static String of(String text) {
		int end = text.length();
		boolean ended = false;
		while (end > 0 && ends(text.substring(end - 1, end))) {
			end--;
			ended = true;
		}
		if (!ended) return null;
		int from = end;
		while (from > 0 && !ends(text.substring(from - 1, from))) from--;
		String s = text.substring(from).trim();
		return fits(s) ? s : null;
	}

	private static boolean fits(String s) {
		if (s.length() > Shared.Phrases.LONGEST) return false;
		for (String sign : Shared.Phrases.REFUSED) if (s.contains(sign)) return false;
		int words = 0;
		boolean within = false;
		for (int i = 0; i < s.length(); i++) {
			char c = s.charAt(i);
			if (Character.isDigit(c)) return false;
			if (Character.isLetter(c) && !within) words++;
			within = !Character.isWhitespace(c) && (within || Character.isLetter(c));
		}
		return words >= Shared.Phrases.WORDS && letters(s) >= Shared.Phrases.LETTERS;
	}

	static int letters(String s) {
		int n = 0;
		for (int i = 0; i < s.length(); i++) if (Character.isLetter(s.charAt(i))) n++;
		return n;
	}

	/** What two typings of a phrase have in common. */
	static String same(String phrase) {
		int end = phrase.length();
		while (end > 0 && (ends(phrase.substring(end - 1, end)) || space(phrase.charAt(end - 1)))) end--;
		StringBuilder b = new StringBuilder();
		for (int i = 0; i < end; i++) {
			char c = phrase.charAt(i);
			if (!space(c)) b.append(c == '’' ? '\'' : c);
			else if (b.length() > 0 && b.charAt(b.length() - 1) != ' ') b.append(' ');
		}
		return b.toString().toLowerCase(Locale.ROOT);
	}

	private static boolean space(char c) {
		return Character.isWhitespace(c) || Character.isSpaceChar(c);
	}

	/**
	 * Counts one typing.
	 *
	 * @param free Whether one can be proposed now; else it is at its next typing.
	 * @return Whether the phrase is now to be proposed, and then it is counted no more.
	 */
	static boolean typed(List<Count> all, String print, long day, boolean free) {
		for (int i = all.size() - 1; i >= 0; i--) {
			Count k = all.get(i);
			if (!k.refused() && day - k.day > Shared.Phrases.FORGET_DAYS) all.remove(i);
		}
		Count found = null;
		for (Count k : all) if (k.print.equals(print)) found = k;
		if (found != null && found.refused()) {
			found.day = day;
			return false;
		}
		if (found == null) all.add((found = new Count(print, 0, day)));
		found.day = day;
		found.times++;
		if (found.times >= Shared.Phrases.TIMES) {
			if (free) {
				all.remove(found);
				return true;
			}
			found.times--;
		}
		trim(all);
		return false;
	}

	/** The user wants no more of this one. */
	static void refuse(List<Count> all, String print, long day) {
		for (int i = all.size() - 1; i >= 0; i--) if (all.get(i).print.equals(print)) all.remove(i);
		all.add(new Count(print, 0, day));
		trim(all);
	}

	/** Those typed last stay. */
	private static void trim(List<Count> all) {
		if (all.size() <= Shared.Phrases.MOST) return;
		List<Count> kept = new ArrayList<Count>(all);
		Collections.sort(kept, LAST_FIRST);
		all.retainAll(kept.subList(0, Shared.Phrases.MOST));
	}
}
