package keyboard;

import java.util.Arrays;
import java.util.Collections;
import java.util.Comparator;
import java.util.List;
import java.util.Locale;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/**
 * What was heard, as it is written: « virgule » is a comma, « à la ligne » a new line, and the space before it is that of
 * the text it follows. Orders are told apart, and only when nothing else was said between two pauses.
 */
final class Dictated {

	/** What a voice may ask for instead of a text. */
	enum Order {
		/** Removes a word. */
		WORD,
		/** Removes what was dictated last. */
		PHRASE,
		UNDO,
		STOP,
	}

	/** One name of a sign, and where it is one. */
	private static final class Sign {

		final String said, sign;
		/** Whether an article before it makes it a word, and whether it is a sign only at an end. */
		final boolean guarded, last;

		Sign(String line, boolean guarded, boolean last) {
			int at = line.indexOf('=');
			said = line.substring(0, at);
			sign = line.substring(at + 1);
			this.guarded = guarded;
			this.last = last;
		}
	}

	private static final String CLOSES = ",;:.!?…)»”",
		/** Before these, French leaves a space that no line breaks at; after the first quote, too. */
		FRENCH = ";:!?»",
		/** They join the two words around them. */
		JOINS = "-/@",
		ENDS = ".!?…\n";
	static final char NO_BREAK = '\u00a0';

	private final int language;
	private final boolean french;
	private final Pattern pattern;
	private final List<Sign> signs = new java.util.ArrayList<Sign>();
	private final List<String> bare;

	/** @param tag The language spoken, as « fr-FR ». */
	Dictated(String tag) {
		String code = tag.split("-")[0];
		french = code.equals("fr");
		language = Arrays.asList(Shared.Dictation.LANGUAGES_ID).indexOf(code);
		if (language < 0) {
			pattern = null;
			bare = null;
			return;
		}
		for (String s : Shared.Dictation.LANGUAGES_SIGNS[language]) signs.add(new Sign(s, false, false));
		for (String s : Shared.Dictation.LANGUAGES_WORDS[language]) signs.add(new Sign(s, true, false));
		for (String s : Shared.Dictation.LANGUAGES_LAST[language]) signs.add(new Sign(s, true, true));
		// « point d’interrogation » before « point ».
		Collections.sort(
			signs,
			new Comparator<Sign>() {
				@Override
				public int compare(Sign a, Sign b) {
					return b.said.length() - a.said.length();
				}
			}
		);
		StringBuilder b = new StringBuilder("(?<![\\p{L}\\p{N}’'-])(?:");
		for (Sign s : signs)
			b.append(b.charAt(b.length() - 1) == ':' ? "(" : "|(")
				.append(spoken(s.said))
				.append(')');
		pattern = Pattern.compile(
			b.append(")(?![\\p{L}\\p{N}’'-])").toString(),
			Pattern.CASE_INSENSITIVE | Pattern.UNICODE_CASE
		);
		bare = Arrays.asList(Shared.Dictation.LANGUAGES_BARE[language]);
	}

	/** An engine writes either apostrophe, and a hyphen or a space between two words. */
	private static String spoken(String said) {
		return said.replace("’", "['’]").replace(" ", "[ \u00a0-]");
	}

	private static String plain(String s) {
		return s.toLowerCase(Locale.ROOT).replace('\'', '’').replaceAll("[.,!?…]+$", "").trim();
	}

	/** The order these words are, or null for a text. */
	Order order(String heard) {
		if (language < 0) return null;
		String s = plain(heard);
		String[][] all = {
			Shared.Dictation.LANGUAGES_WORD[language],
			Shared.Dictation.LANGUAGES_PHRASE[language],
			Shared.Dictation.LANGUAGES_UNDO[language],
			Shared.Dictation.LANGUAGES_STOP[language],
		};
		for (int i = 0; i < all.length; i++) if (Arrays.asList(all[i]).contains(s)) return Order.values()[i];
		return null;
	}

	/** Whether the word before this place makes the next one a word too: « une virgule ». */
	private boolean bare(String text, int at) {
		int end = at;
		while (end > 0 && text.charAt(end - 1) == ' ') end--;
		int from = end;
		while (from > 0 && Character.isLetter(text.charAt(from - 1))) from--;
		if (from < end) return bare.contains(text.substring(from, end).toLowerCase(Locale.ROOT));
		// « l’ » and « d’ » keep their apostrophe.
		return from > 1 && "'’".indexOf(text.charAt(from - 1)) >= 0 && Character.isLetter(text.charAt(from - 2));
	}

	/** The words heard with the signs they name, each with the spaces it wants, and a capital after an end. */
	String signed(String heard, boolean capitals) {
		if (language < 0) return heard;
		Matcher m = pattern.matcher(heard);
		StringBuilder r = new StringBuilder();
		int from = 0;
		while (m.find()) {
			Sign s = null;
			for (int i = 0; s == null; i++) if (m.group(i + 1) != null) s = signs.get(i);
			if (s.guarded && bare(heard, m.start())) continue;
			if (s.last && !ends(heard, m.end())) continue;
			add(r, heard.substring(from, m.start()).trim(), capitals);
			sign(r, s.sign);
			from = m.end();
		}
		add(r, heard.substring(from).trim(), capitals);
		return r.toString();
	}

	/** Whether nothing follows, or another sign that nothing can take for a word. */
	private boolean ends(String heard, int at) {
		String rest = heard.substring(at).trim();
		if (rest.isEmpty()) return true;
		Matcher m = pattern.matcher(rest);
		if (!m.lookingAt()) return false;
		for (int i = 0; ; i++) if (m.group(i + 1) != null) return !signs.get(i).last;
	}

	private void add(StringBuilder r, String words, boolean capitals) {
		if (words.isEmpty()) return;
		char c = r.length() == 0 ? '\n' : r.charAt(r.length() - 1);
		// « 3 virgule 5 » is a number.
		boolean number =
			c == ',' && r.length() > 1 && Character.isDigit(r.charAt(r.length() - 2)) && Character.isDigit(words.charAt(0));
		if (r.length() > 0 && !number && Apart.wanted(r.toString(), "")) r.append(' ');
		r.append(capitals && r.length() > 0 && ENDS.indexOf(c) >= 0 ? raised(words) : words);
	}

	private void sign(StringBuilder r, String s) {
		char c = s.charAt(0);
		boolean first = r.length() == 0;
		if (french && FRENCH.indexOf(c) >= 0) r.append(NO_BREAK);
		else if (!first && CLOSES.indexOf(c) < 0 && JOINS.indexOf(c) < 0 && Apart.wanted(r.toString(), "")) r.append(
			c == '\n' ? "" : " "
		);
		r.append(s);
		if (french && c == '«') r.append(NO_BREAK);
	}

	static String raised(String s) {
		int n = Character.charCount(s.codePointAt(0));
		return Hotstrings.upper(s.substring(0, n)) + s.substring(n);
	}

	/** A text said after this line, with the space it needs: none before a new line, nor after « ( », an apostrophe or a quote just opened. */
	static String after(String line, String text) {
		if (text.isEmpty() || text.charAt(0) == '\n') return text;
		// The space a sign brings is the one that is already there.
		if (
			text.charAt(0) == NO_BREAK && (line.isEmpty() || Character.isWhitespace(line.charAt(line.length() - 1)))
		) return text.substring(1);
		boolean quoted = line.endsWith("\"") && line.replace("\"", "").length() % 2 != line.length() % 2;
		return !quoted && Apart.wanted(line, text) ? " " + text : text;
	}
}
