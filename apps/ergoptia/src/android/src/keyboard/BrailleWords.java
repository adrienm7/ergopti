package keyboard;

import java.util.Arrays;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/**
 * Reads a word of contracted braille, whose cells are letters, groups of letters or whole words by what stands around
 * them. A port of braille-words.cjs, which says why; BrailleWordsTest compares the two.
 */
final class BrailleWords {

	static final String ANY = "any";
	private static final String VOWELS = "aeiouyàâäéèêëîïôöùûüœæ";
	/** Fewer cells than this are a sign of their own, which takes no ending and joins no other word. */
	private static final int JOINED = Shared.Tuning.BRAILLE_JOINED;

	private final BrailleCode code;
	private final Way.Known known;
	/** Whether the words may be asked: not before they are read. */
	private boolean ready;
	private final Map<String, String> parts = new HashMap<String, String>();

	BrailleWords(BrailleCode code, Way.Known known) {
		this.code = code;
		this.known = known;
	}

	static boolean letters(String text) {
		for (int i = 0; i < text.length(); i++) if (!Character.isLetter(text.charAt(i))) return false;
		return !text.isEmpty();
	}

	/** With a capital to its first letter. */
	static String title(String text) {
		for (int i = 0; i < text.length(); i++) if (Character.isLetter(text.charAt(i))) return (
			text.substring(0, i) + Hotstrings.upper(text.substring(i, i + 1)) + text.substring(i + 1)
		);
		return text;
	}

	private static String dots(List<String> cells) {
		StringBuilder b = new StringBuilder();
		for (String c : cells) b.append(b.length() == 0 ? "" : " ").append(c);
		return b.toString();
	}

	private static List<String> from(List<String> cells, int at) {
		return cells.subList(at, cells.size());
	}

	private static boolean ends(List<String> cells, String[] own) {
		return cells.size() > own.length && from(cells, cells.size() - own.length).equals(Arrays.asList(own));
	}

	private int likely(String text) {
		return !ready || text == null ? 0 : known.likely(Hotstrings.lower(text));
	}

	/** The likelier of two texts, the first when neither is a word. */
	private String likelier(String best, String text) {
		return likely(text) > likely(best) ? text : best;
	}

	/** The text of the cells between two spaces, or null when they have none. */
	String read(List<String> cells) {
		ready = known.ready();
		parts.clear();
		return part(cells);
	}

	private String part(List<String> cells) {
		String dots = dots(cells);
		if (!parts.containsKey(dots)) {
			String text = whole(dots);
			if (text == null) text = closed(cells);
			parts.put(dots, text == null ? opened(cells) : text);
		}
		return parts.get(dots);
	}

	private String whole(String dots) {
		String word = code.words.get(dots);
		return word == null ? code.pairs.get(dots) : word;
	}

	/** The sign that ends the text of these cells, unless the word needs its cell. */
	private String closed(List<String> cells) {
		for (Map.Entry<String, String> c : code.closes.entrySet()) {
			String[] own = c.getKey().split(" ");
			if (!ends(cells, own)) continue;
			String before = part(cells.subList(0, cells.size() - own.length));
			if (before == null || (code.groups.containsKey(c.getKey()) && inWord(cells, before))) continue;
			return before + c.getValue();
		}
		return null;
	}

	/** Whether the last cell belongs to the word: « musicien », not « musici? ». */
	private boolean inWord(List<String> cells, String before) {
		int word = likely(plain(cells));
		return before.length() < JOINED ? word > 0 : word > likely(before);
	}

	/** What stands before the first letter: a sign, capitals, the sign of the letters or of the numbers. */
	private String opened(List<String> cells) {
		String first = cells.get(0);
		List<String> rest = from(cells, 1);
		if (rest.isEmpty()) return inside(cells);
		String signed = signed(cells);
		if (signed != null) return signed;
		if (code.opens.containsKey(first)) return after(code.opens.get(first), part(rest));
		if (first.equals(code.number) && code.digits.containsKey(rest.get(0))) return numbered(rest);
		if (first.equals(code.letter)) {
			if (rest.get(0).equals(code.letter)) return opened(rest);
			String text = spelled(rest);
			return text == null ? grouped(rest, "") : text;
		}
		if (first.equals(code.emphasis)) return part(rest);
		if (!first.equals(code.capital)) return inside(cells);
		boolean all = rest.get(0).equals(code.capital);
		if (all && rest.size() == 1) return null;
		String text = named(all ? from(rest, 1) : rest);
		return text == null ? null : all ? Hotstrings.upper(text) : title(text);
	}

	private static String after(String sign, String text) {
		return text == null ? null : sign + text;
	}

	/** What follows a sign of two cells: « €50 ». */
	private String signed(List<String> cells) {
		String sign = cells.size() > 2 ? code.pairs.get(dots(cells.subList(0, 2))) : null;
		if (sign == null || letters(sign)) return null;
		// « bleu » begins with the cells of « € ».
		String word = code.groups.containsKey(cells.get(0)) ? plain(cells) : null;
		if (word != null && (!ready || likely(word) > 0)) return null;
		return after(sign, part(from(cells, 2)));
	}

	/** After a capital: a name, which nothing abbreviates, unless the contracted word is known. */
	private String named(List<String> cells) {
		String text = part(cells);
		if (!ready || !code.spelledNames || likely(text) > 0) return text;
		String name = spelled(cells);
		return name == null ? text : name;
	}

	/** Letter by letter. */
	private String spelled(List<String> cells) {
		if (cells.isEmpty()) return "";
		String first = cells.get(0);
		if (cells.size() > 1 && first.equals(code.capital) && !code.letters.containsKey(first)) {
			boolean all = cells.get(1).equals(first);
			String text = spelled(from(cells, all ? 2 : 1));
			return text == null ? null : all ? Hotstrings.upper(text) : title(text);
		}
		StringBuilder b = new StringBuilder();
		for (String c : cells) {
			String letter = code.letters.get(c);
			if (letter == null) return null;
			b.append(letter);
		}
		return b.toString();
	}

	/** Digits, up to the cell that is none. */
	private String numbered(List<String> cells) {
		StringBuilder b = new StringBuilder();
		int at = 0;
		for (; at < cells.size(); at++) {
			String digit = code.digits.get(cells.get(at));
			if (digit == null) {
				digit = code.letters.get(cells.get(at));
				boolean goesOn = at + 1 < cells.size() && code.digits.containsKey(cells.get(at + 1));
				if (!goesOn || !(",".equals(digit) || ".".equals(digit))) break;
			}
			b.append(digit);
		}
		List<String> rest = from(cells, at);
		if (rest.isEmpty()) return b.toString();
		String dots = dots(rest),
			text = code.closes.get(dots);
		if (text == null) text = code.pairs.get(dots);
		if (text == null) text = rest.get(0).equals(code.letter) ? spelled(from(rest, 1)) : part(rest);
		return after(b.toString(), text);
	}

	/** A word, or several held by a hyphen or an apostrophe. */
	private String inside(List<String> cells) {
		for (int at = 1; at < cells.size() - 1; at++) {
			String parts = divided(cells, at);
			if (parts != null) return parts;
			String mark = code.letters.get(cells.get(at));
			if ("'".equals(mark)) return elided(cells.subList(0, at), from(cells, at + 1));
			if (!"-".equals(mark) || (at == 1 && code.prefixes.contains(cells.get(0)))) continue;
			String before = part(cells.subList(0, at));
			return before == null ? null : after(before + mark, part(from(cells, at + 1)));
		}
		return plain(cells);
	}

	/** « and/or », « McDonald »: a sign or a capital within the word, where the code leaves its cell free. */
	private String divided(List<String> cells, int at) {
		String cell = cells.get(at);
		if (code.letters.containsKey(cell)) return null;
		if (code.groups.containsKey(cell)) for (BrailleCode.Group g : code.groups.get(cell))
			if (is(g, cells, at)) return null;
		String sign = code.pairs.get(dots(cells.subList(at, at + 2)));
		if (sign == null && !cell.equals(code.capital)) return null;
		List<String> start = cells.subList(0, at),
			end = from(cells, sign == null ? at : at + 2);
		String before = start.size() < JOINED ? grouped(start, "") : part(start);
		return before == null || end.isEmpty() ? null : after(before + (sign == null ? "" : sign), part(end));
	}

	/** Both sides of an apostrophe. */
	private String elided(List<String> before, List<String> after) {
		String dots = dots(before),
			start,
			rest;
		if (code.elided) {
			String word = code.words.get(dots);
			start = code.shorts.get(dots);
			// « lorsqu’il »: the sign of the word has lost its last letter.
			if (start == null) start =
				word != null && word.endsWith("e") ? word.substring(0, word.length() - 1) : plain(before);
			rest = part(after);
		} else {
			rest = spelled(after);
			for (String own : code.owns) {
				int cut = own.indexOf('\''),
					size = before.size() - cut;
				// « that’s », « couldn’t »: the sign of the word stays in front of these alone.
				if (size < 1 || !own.substring(cut + 1).equals(rest)) continue;
				String word = code.words.get(dots(before.subList(0, size)));
				if (word != null && own.substring(0, cut).equals(spelled(from(before, size)))) return word + own;
			}
			start = grouped(before, "");
			if (rest == null) rest = grouped(after, "");
		}
		return start == null ? null : after(start + "'", rest);
	}

	/** One word without any sign around it. */
	private String plain(List<String> cells) {
		String word = code.words.get(dots(cells));
		if (word != null) return word;
		String ended = ended(cells),
			grouped = grouped(cells, ""),
			best = ended == null ? grouped : ended;
		if (!ready) return best;
		best = joined(cells, likelier(best, grouped));
		// The same word with one cell read as its letter.
		for (int at = 0; at < cells.size(); at++) if (code.groups.containsKey(cells.get(at))) best = likelier(
			best,
			grouped(cells, at, "")
		);
		return best;
	}

	/** The sign of a word with an ending. */
	private String ended(List<String> cells) {
		for (BrailleCode.Ending e : code.endings) {
			int size = cells.size() - e.cells.length;
			if (size < JOINED || !ends(cells, e.cells)) continue;
			String word = code.words.get(dots(cells.subList(0, size)));
			if (word != null && word.endsWith(e.after) && letters(word)) return (
				word.substring(0, word.length() - e.after.length()) + e.text
			);
		}
		return null;
	}

	private static boolean is(BrailleCode.Group g, List<String> cells, int at) {
		int end = at + g.cells.length;
		return end <= cells.size() && cells.subList(at, end).equals(Arrays.asList(g.cells));
	}

	/** Whether a group may stand at a place, `after` being the text that follows it. */
	private boolean stands(BrailleCode.Group g, List<String> cells, int at, String after) {
		if (at == 0 ? g.left.equals("after") : g.left.equals("start")) return false;
		if (at > 0 && g.left.equals("prefix") && !(at == 1 && code.prefixes.contains(cells.get(0)))) return false;
		for (String kind : g.right) if (follows(kind, after)) return true;
		return false;
	}

	private boolean follows(String kind, String after) {
		if (kind.equals(ANY)) return true;
		if (kind.equals("end")) return after.isEmpty() || after.equals(code.plural);
		if (after.isEmpty()) return false;
		if (kind.equals("letter")) return true;
		boolean vowel = VOWELS.indexOf(after.charAt(0)) >= 0;
		if (kind.equals("vowel")) return vowel;
		return kind.equals("consonant") ? !vowel : kind.indexOf(after.charAt(0)) >= 0;
	}

	/** The same with every sign read as it stands. */
	private String grouped(List<String> cells, String tail) {
		return grouped(cells, -1, tail);
	}

	/** The word by the first meaning each cell may have there, before `tail`; `other` is a cell read as its letter. */
	private String grouped(List<String> cells, int other, String tail) {
		String[] texts = new String[cells.size() + 1];
		texts[cells.size()] = tail;
		for (int at = cells.size() - 1; at >= 0; at--) {
			String cell = cells.get(at),
				letter = code.letters.get(cell);
			List<BrailleCode.Group> groups = at == other ? null : code.groups.get(cell);
			if (groups != null) for (BrailleCode.Group g : groups) {
				int end = at + g.cells.length;
				if (!is(g, cells, at) || texts[end] == null || !stands(g, cells, at, texts[end])) continue;
				texts[at] = g.text + texts[end];
				break;
			}
			if (texts[at] == null && letter != null && texts[at + 1] != null) texts[at] = letter + texts[at + 1];
		}
		return texts[0];
	}

	/** The likelier of a word and of those made of the sign of a word beside other letters. */
	private String joined(List<String> cells, String word) {
		String best = word;
		for (int at = 1; at < cells.size(); at++) {
			List<String> before = cells.subList(0, at),
				after = from(cells, at);
			String start = sign(before),
				end = sign(after);
			if (end != null) best = likelier(best, grouped(before, end));
			if (start != null) best = likelier(best, after(start, grouped(after, "")));
		}
		return best;
	}

	private String sign(List<String> cells) {
		if (cells.size() < JOINED) return null;
		String word = code.words.get(dots(cells));
		return word == null ? ended(cells) : word;
	}
}
