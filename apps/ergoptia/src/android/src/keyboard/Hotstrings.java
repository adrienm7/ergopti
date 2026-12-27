package keyboard;

import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/** The hotstring rules of the Ergopti engine (matcher.ts of the browser package), without the overlap rule. */
final class Hotstrings {

	static final int WORD = 1,
		AUTO = 2,
		FOLD = 4,
		STRICT = 8;
	static final String MAGIC = "★",
		ENDS = " \t\n\r★,;.!?:";
	private static final String QUOTES = "“”«\u00a0\u202f‘’‚„‹「『»›";

	static final class Entry {

		String trigger, output, lower;
		int flags, priority, seq;
	}

	static final class Edit {

		/** Characters to remove before the caret, text to insert, what an undo gives back. */
		int remove;
		String insert, restore, trigger;
	}

	private static final class Hit {

		Entry e;
		String out, typed;
	}

	private final Map<String, List<Entry>> auto = new HashMap<String, List<Entry>>(),
		end = new HashMap<String, List<Entry>>();
	final List<Entry> all = new ArrayList<Entry>();
	/** The entries by their trigger in small letters, so that a letter reads only those it begins; null until asked. */
	private Entry[] sorted;
	/** For the last character of the triggers of each map, their lengths: a key that ends none of them needs no search. */
	private final Map<Character, java.util.BitSet> autoEnds = new HashMap<Character, java.util.BitSet>(),
		endEnds = new HashMap<Character, java.util.BitSet>();
	/** The letters from which a word announces its hotstrings. */
	static final int SHORTEST = 2;

	void add(String trigger, String output, int flags, int priority) {
		Entry e = new Entry();
		e.trigger = trigger;
		e.output = output;
		e.flags = flags;
		e.priority = priority;
		e.seq = all.size();
		e.lower = lower(trigger);
		all.add(e);
		Map<String, List<Entry>> m = (flags & AUTO) != 0 ? auto : end;
		String k = e.lower.replace('ς', 'σ');
		List<Entry> l = m.get(k);
		if (l == null) {
			l = new ArrayList<Entry>();
			m.put(k, l);
		}
		l.add(e);
		if (l.size() > 1) Collections.sort(
			l,
			new Comparator<Entry>() {
				public int compare(Entry a, Entry b) {
					return a.priority != b.priority ? b.priority - a.priority : a.seq - b.seq;
				}
			}
		);
		if (!k.isEmpty()) {
			Map<Character, java.util.BitSet> ends = (flags & AUTO) != 0 ? autoEnds : endEnds;
			java.util.BitSet lengths = ends.get(k.charAt(k.length() - 1));
			if (lengths == null) ends.put(k.charAt(k.length() - 1), (lengths = new java.util.BitSet()));
			lengths.set(k.length());
		}
		sorted = null;
	}

	/** Under this, a character has one capital and one small letter, whatever stands around it. */
	private static final char SIMPLE = '\u0130';

	private static String map(String s, boolean up) {
		int same = 0;
		while (same < s.length() && s.charAt(same) < SIMPLE && s.charAt(same) == simple(s.charAt(same), up)) same++;
		if (same == s.length()) return s;
		StringBuilder b = new StringBuilder(s.length()).append(s, 0, same);
		for (int i = same; i < s.length(); ) {
			if (s.charAt(i) < SIMPLE) {
				b.append(simple(s.charAt(i++), up));
				continue;
			}
			int c = s.codePointAt(i),
				n = Character.charCount(c);
			String p = s.substring(i, i + n),
				q = up ? p.toUpperCase(java.util.Locale.ROOT) : p.toLowerCase(java.util.Locale.ROOT);
			b.append(q.length() == p.length() ? q : p);
			i += n;
		}
		return b.toString();
	}

	private static char simple(char c, boolean up) {
		return up ? Character.toUpperCase(c) : Character.toLowerCase(c);
	}

	static String lower(String s) {
		return map(s, false);
	}

	static String upper(String s) {
		return map(s, true);
	}

	static String title(String s) {
		if (s.isEmpty()) return s;
		int n = Character.charCount(s.codePointAt(0));
		return upper(s.substring(0, n)) + s.substring(n);
	}

	static boolean wordChar(int c) {
		if (QUOTES.indexOf(c) >= 0) return false;
		return (
			c > 127 || c == '@' || c == '_' || (c >= '0' && c <= '9') || (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z')
		);
	}

	private Hit best(String text, Map<String, List<Entry>> from, Map<Character, java.util.BitSet> ends) {
		if (text.isEmpty()) return null;
		String last = lower(text.substring(text.offsetByCodePoints(text.length(), -1)));
		java.util.BitSet lengths = ends.get(last.replace('ς', 'σ').charAt(last.length() - 1));
		if (lengths == null) return null;
		int most = Math.min(lengths.length() - 1, text.length());
		// Small letters keep the length: the end of the text is put in small letters once, for every trigger.
		String tail = lower(text.substring(text.length() - most)).replace('ς', 'σ');
		for (int n = lengths.previousSetBit(most); n > 0; n = lengths.previousSetBit(n - 1)) {
			int at = text.length() - n;
			if (
				at > 0 && Character.isLowSurrogate(text.charAt(at)) && Character.isHighSurrogate(text.charAt(at - 1))
			) continue;
			List<Entry> l = from.get(tail.substring(most - n));
			if (l == null) continue;
			String typed = text.substring(at);
			for (Entry e : l) {
				if ((e.flags & WORD) != 0 && at > 0 && wordChar(text.codePointBefore(at))) continue;
				String out = null;
				if ((e.flags & STRICT) != 0) {
					if (typed.equals(e.trigger)) out = e.output;
				} else if ((e.flags & FOLD) != 0) out = e.output;
				else if (typed.equals(e.lower)) out = e.output;
				else if (typed.equals(title(e.lower))) out = title(e.output);
				else if (typed.equals(upper(e.lower))) out = upper(e.output);
				if (out == null) continue;
				Hit h = new Hit();
				h.e = e;
				h.out = out;
				h.typed = typed;
				return h;
			}
		}
		return null;
	}

	/** The output in the casing `typed`, the beginning of the trigger, announces; null when typing the rest would replace nothing. */
	static String cased(Entry e, String typed) {
		if ((e.flags & FOLD) != 0) return e.output;
		if ((e.flags & STRICT) != 0) return e.trigger.startsWith(typed) ? e.output : null;
		String l = lower(typed);
		return typed.equals(l)
			? e.output
			: typed.equals(title(l))
				? title(e.output)
				: typed.equals(upper(l))
					? upper(e.output)
					: null;
	}

	/** The trigger as it stands once its rest is typed in the same casing. */
	static String shown(Entry e, String typed) {
		String rest = e.trigger.length() > typed.length() ? e.trigger.substring(typed.length()) : "";
		return (
			typed +
			(typed.length() > 1 &&
			typed.equals(upper(typed)) &&
			!typed.equals(lower(typed)) &&
			(e.flags & (FOLD | STRICT)) == 0
				? upper(rest)
				: rest)
		);
	}

	private static String bare(String s) {
		return s.endsWith(MAGIC) ? s.substring(0, s.length() - 1) : s;
	}

	/** What typing `key` after `before` replaces, or null when the key is typed as it is. */
	Edit match(String before, String key) {
		Hit im = best(before + key, auto, autoEnds),
			en = null;
		String body = before,
			space = "";
		if (key.length() == 1 && ENDS.contains(key)) {
			if ((key.equals(":") || key.equals(";")) && (before.endsWith("\u00a0") || before.endsWith("\u202f"))) {
				body = before.substring(0, before.length() - 1);
				space = before.substring(before.length() - 1);
			}
			en = best(body, end, endEnds);
		}
		Edit d = new Edit();
		if (
			en != null &&
			(im == null ||
				en.typed.length() > im.typed.length() ||
				(en.typed.length() == im.typed.length() && en.e.priority > im.e.priority))
		) {
			if (en.out.equals(en.typed)) return null;
			String echo = key.equals(MAGIC) ? "" : space + key;
			d.remove = en.typed.length() + space.length();
			d.insert = en.out + echo;
			d.restore = bare(en.typed) + echo;
			d.trigger = en.typed;
			return d;
		}
		if (im == null || im.out.equals(im.typed)) return null;
		d.remove = im.typed.length() - key.length();
		d.insert = im.out;
		d.restore = bare(im.typed);
		d.trigger = im.typed;
		return d;
	}

	/** Puts the entries in order now, on the thread that read them. */
	void ready() {
		sorted();
	}

	private synchronized Entry[] sorted() {
		if (sorted != null) return sorted;
		sorted = all.toArray(new Entry[0]);
		java.util.Arrays.sort(
			sorted,
			new Comparator<Entry>() {
				public int compare(Entry a, Entry b) {
					return a.lower.compareTo(b.lower);
				}
			}
		);
		return sorted;
	}

	/** Where the first trigger that is not before `w` stands. */
	private static int first(Entry[] by, String w) {
		int low = 0,
			high = by.length;
		while (low < high) {
			int middle = (low + high) >>> 1;
			if (by[middle].lower.compareTo(w) < 0) low = middle + 1;
			else high = middle;
		}
		return low;
	}

	/** Up to `max` entries whose trigger begins with the word being typed. */
	List<Entry> suggest(String word, int max) {
		List<Entry> r = new ArrayList<Entry>();
		if (word.length() < SHORTEST) return r;
		String w = lower(word);
		List<Entry> c = new ArrayList<Entry>();
		Entry[] by = sorted();
		for (int i = first(by, w); i < by.length && by[i].lower.startsWith(w); i++) {
			Entry e = by[i];
			if (cased(e, word) != null && e.output.indexOf('\n') < 0 && !e.output.equals(e.trigger)) c.add(e);
		}
		Collections.sort(
			c,
			new Comparator<Entry>() {
				public int compare(Entry a, Entry b) {
					return a.priority != b.priority
						? b.priority - a.priority
						: a.trigger.length() != b.trigger.length()
							? a.trigger.length() - b.trigger.length()
							: a.seq - b.seq;
				}
			}
		);
		for (Entry e : c) {
			boolean seen = false;
			for (Entry x : r) seen |= x.output.equals(e.output);
			if (!seen) r.add(e);
			if (r.size() == max) break;
		}
		return r;
	}
}
