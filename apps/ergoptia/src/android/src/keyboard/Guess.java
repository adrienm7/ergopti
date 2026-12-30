package keyboard;

import ergopti.dictionary.KeySearch;
import java.util.ArrayList;
import java.util.List;

/**
 * The word being written on keys of several letters: each touch means any letter of its key, and the words of the
 * dictionaries tell which. It only knows what the text holds: a cursor that moved, a text changed by anything else, and
 * the word before it is taken as it stands.
 */
final class Guess {

	/** Comes before the letters of a key in a layout. */
	private static final char GROUP = 2;

	static boolean is(String v) {
		return v != null && v.length() > 1 && v.charAt(0) == GROUP;
	}

	/** The letters of a group, one by one. */
	static List<String> letters(String v) {
		List<String> l = new ArrayList<String>();
		for (int i = 1; i < v.length(); i++) l.add(v.substring(i, i + 1));
		return l;
	}

	/** How a group is drawn. */
	static String show(String v) {
		StringBuilder b = new StringBuilder();
		for (String s : letters(v)) b.append(b.length() == 0 ? "" : " ").append(Hotstrings.upper(s));
		return b.toString();
	}

	/** What the word is written with. */
	interface Host {
		/** The text before the cursor. */
		String before();
		/** The words, or null when they may not be used here: a password, an address, no word read yet. */
		KeySearch search();
		/** The words the keys may have meant at the end of this text. */
		List<KeySearch.Found> found(String before, int count);
		void write(int remove, String text);
	}

	/** How many words are looked at for the bar. */
	static final int MOST = Shared.Tuning.GUESS_MOST;
	/** The same key again within this time goes to its next letter, where no word is looked for. */
	private static final int AGAIN_MS = Shared.Tuning.GUESS_AGAIN_MS;

	private final Host host;
	/** What each key meant, and whether it asked for a capital. */
	private final List<String> keys = new ArrayList<String>();
	private final List<Boolean> capitals = new ArrayList<Boolean>();
	/** What the keys wrote: while the text ends with it, they still stand for it. */
	private String shown = "";
	private List<KeySearch.Found> found = new ArrayList<KeySearch.Found>();
	private String last = "";
	private long lastAt;
	private int turn;

	Guess(Host host) {
		this.host = host;
	}

	/** Whether the word at the cursor is still the one of the keys. */
	boolean live() {
		if (shown.isEmpty()) return false;
		String b = host.before();
		int from = b.length() - shown.length();
		return b.endsWith(shown) && (from == 0 || !Character.isLetter(b.charAt(from - 1)));
	}

	/** How many letters of the text are those of the keys. */
	int length() {
		return shown.length();
	}

	/** The letters at the end of the text. */
	private String word() {
		String b = host.before();
		int i = b.length();
		while (i > 0 && Character.isLetter(b.charAt(i - 1))) i--;
		return b.substring(i);
	}

	/** Takes a touch on a group, or a letter told for certain within a word already guessed; false leaves it to the usual keys. */
	boolean takes(String v, long now) {
		boolean group = is(v);
		if (!group && (v.length() != 1 || !Character.isLetter(v.charAt(0)) || !live())) return false;
		KeySearch search = host.search();
		if (search == null) {
			if (group) spell(v, now);
			return group;
		}
		if (!live()) begin(search);
		add(search, group ? v.substring(1) : v);
		write(search, keys.size() - 1);
		return true;
	}

	/** The letters before the cursor are certain. */
	private void begin(KeySearch search) {
		search.clear();
		keys.clear();
		capitals.clear();
		shown = word();
		for (int i = 0; i < shown.length(); i++) add(search, shown.substring(i, i + 1));
	}

	private void add(KeySearch search, String letters) {
		String small = Hotstrings.lower(letters);
		keys.add(small);
		capitals.add(!small.equals(letters));
		search.add(small);
	}

	/** Without words, the same key goes through its letters. */
	private void spell(String v, long now) {
		List<String> l = letters(v);
		boolean same = Hotstrings.lower(v).equals(last) && now - lastAt < AGAIN_MS;
		turn = same ? (turn + 1) % l.size() : 0;
		last = Hotstrings.lower(v);
		lastAt = now;
		host.write(same ? 1 : 0, l.get(turn));
	}

	/** Writes the likeliest word of the keys, or what they show of a longer one. */
	private void write(KeySearch search, int before) {
		String b = host.before();
		found = host.found(b.substring(0, b.length() - shown.length()), MOST);
		String text;
		if (!found.isEmpty()) {
			text = found.get(0).text;
			if (!found.get(0).whole) text = start(text);
		} else {
			// No word begins so: what stood there stays, and the key gives its first letter.
			String kept = Hotstrings.lower(shown);
			StringBuilder t = new StringBuilder(kept.substring(0, Math.min(before, kept.length())));
			for (int i = t.length(); i < keys.size(); i++) t.append(keys.get(i).charAt(0));
			text = t.toString();
		}
		text = cased(text);
		int remove = shown.length();
		shown = text;
		host.write(remove, text);
	}

	/** The beginning of a longer word, as many letters as there were keys. */
	private String start(String word) {
		int end = 0;
		for (int n = 0; n < keys.size() && end < word.length(); end++) if (Character.isLetter(word.charAt(end))) n++;
		return word.substring(0, end);
	}

	/** With the capitals asked for: the first letter, or all of them. */
	private String cased(String word) {
		if (capitals.isEmpty() || !capitals.get(0)) return word;
		if (capitals.size() > 1 && !capitals.contains(false)) return Hotstrings.upper(word);
		return Hotstrings.upper(word.substring(0, 1)) + word.substring(1);
	}

	/** Takes the last key back; false when the word is not of these keys. */
	boolean back() {
		if (!live()) return false;
		KeySearch search = host.search();
		if (search == null || search.size() != keys.size()) return false;
		search.remove();
		keys.remove(keys.size() - 1);
		capitals.remove(capitals.size() - 1);
		if (keys.isEmpty()) {
			host.write(shown.length(), "");
			shown = "";
			found.clear();
		} else write(search, keys.size());
		return true;
	}

	/** The words the bar offers for these keys, the one written first; none when they are no longer at the cursor. */
	List<String> words() {
		List<String> l = new ArrayList<String>();
		if (live()) for (KeySearch.Found f : found) l.add(cased(f.text));
		return l;
	}
}
