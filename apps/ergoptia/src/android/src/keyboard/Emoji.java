package keyboard;

import android.content.Context;
import android.graphics.Paint;
import java.io.IOException;
import java.text.Normalizer;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.List;
import java.util.Locale;

/** One emoji of the list of Unicode, and the search among all of them. */
final class Emoji {

	/** The names of the skin tones, in the order of their characters. */
	private static final String[] TONES = {
		"peau claire",
		"peau moyennement claire",
		"peau légèrement mate",
		"peau mate",
		"peau foncée",
	};
	/** Words of the search that stand in every sentence and would bring an emoji each time. */
	private static final String VAGUE =
		" tres plus bien tout tous avec dans pour sans chez super comme fait bon bonne grand petit very with good well this that have from your what like nice more over open down back left right ";
	private static final int FIRST_TONE = 0x1f3fb;
	/** The least letters of a word that names an emoji. */
	static final int SHORTEST = 3;
	/** The least letters of a keyword that names an emoji. */
	private static final int KEYWORD = 4;

	/** What the font of the phone can draw; a test gives its own. */
	interface Font {
		boolean draws(String emoji);
	}

	/** A group of Unicode, with the emojis the font can draw. */
	static final class Group {

		final String name;
		final List<Emoji> emojis = new ArrayList<Emoji>();

		Group(String name) {
			this.name = name;
		}
	}

	/** The whole list: it never changes while the keyboard runs. */
	static final class Catalog {

		final List<Group> groups = new ArrayList<Group>();
		private final List<Emoji> all = new ArrayList<Emoji>();
		private final Font font;
		private boolean searchable;

		Catalog(String list, Font font) {
			this.font = font;
			Group g = null;
			int line = 0;
			for (String l : list.split("\n")) {
				if (l.startsWith("# ")) {
					// The first line gives the versions.
					if (line++ > 0) groups.add((g = new Group(l.substring(2))));
					continue;
				}
				String[] f = l.split("\t");
				Emoji e = new Emoji(all.size(), f[0], f[1], f.length > 2 ? f[2].split(" ") : new String[0]);
				all.add(e);
				e.shown = font.draws(e.text);
				if (e.shown) g.emojis.add(e);
			}
		}

		/** Adds the words of the search, one line for each emoji of the list. */
		void words(String text) {
			String[] lines = text.split("\n");
			if (lines.length != all.size()) throw new IllegalArgumentException(
				lines.length + " lines of words for " + all.size() + " emojis"
			);
			for (Emoji e : all) {
				String l = lines[e.at];
				int bar = l.indexOf('|');
				e.names = " " + l.substring(0, bar).replace(";", " ; ") + " ";
				e.words = " " + l.substring(bar + 1) + " ";
			}
			naming = naming();
			searchable = true;
		}

		/**
		 * The hash of every word that names an emoji by itself, in order. A letter asks whether its word is one: nearly
		 * always it is not, and the names of all the emojis need no reading to say so. Two words of one hash only cost the
		 * full search.
		 */
		private int[] naming;

		private int[] naming() {
			int[] found = new int[1 << 12];
			int count = 0;
			for (Emoji e : all)
				for (String text : new String[] { e.names, e.words })
					for (int from = 1, to; (to = text.indexOf(' ', from)) >= 0; from = to + 1) {
						if (to == from || text.charAt(from) == ';') continue;
						// A word of a longer name says too little; a keyword says enough from four letters on.
						boolean alone =
							text == e.words
								? to - from >= KEYWORD
								: (from == 1 || text.charAt(from - 2) == ';') &&
									(to == text.length() - 1 || text.charAt(to + 1) == ';');
						if (!alone) continue;
						if (count == found.length) found = Arrays.copyOf(found, 2 * count);
						found[count++] = text.substring(from, to).hashCode();
					}
			Arrays.sort(found, 0, count);
			int kept = 0;
			for (int i = 0; i < count; i++) if (i == 0 || found[i] != found[i - 1]) found[kept++] = found[i];
			return Arrays.copyOf(found, kept);
		}

		/** The emojis a word names by itself, the usual ones first; none for a word that says too little. */
		List<Emoji> named(String word, EmojiUses uses, int most) {
			List<Emoji> r = new ArrayList<Emoji>();
			String w = Words.fold(word);
			if (!searchable || w.length() < SHORTEST || Arrays.binarySearch(naming, w.hashCode()) < 0) return r;
			if (VAGUE.contains(" " + w + " ")) return r;
			for (Emoji e : find(w, uses)) {
				if (r.size() == most) break;
				if (
					e.names.contains("; " + w + " ;") ||
					e.names.startsWith(" " + w + " ;") ||
					e.names.endsWith("; " + w + " ") ||
					(w.length() >= KEYWORD && e.words.contains(" " + w + " "))
				) r.add(e);
			}
			return r;
		}

		/** The emoji itself, or null when this font cannot draw it. */
		Emoji get(String text) {
			for (Emoji e : all) if (e.shown && e.text.equals(text)) return e;
			return null;
		}

		/** The emoji without skin tone, then each of its tones that the font can draw. */
		List<String> tones(Emoji e) {
			List<String> l = new ArrayList<String>();
			for (String t : e.tones) if (font.draws(t)) l.add(t);
			if (!l.isEmpty()) l.add(0, e.text);
			return l;
		}

		/**
		 * The emojis that have every word typed, or words that begin so. Whole words come first, then what is used the
		 * most, then the usual ones in their order, then those whose name says little else.
		 */
		List<Emoji> find(String typed, final EmojiUses uses) {
			final String[] asked = split(typed);
			List<Found> l = new ArrayList<Found>();
			if (asked.length == 0) return new ArrayList<Emoji>();
			String[] wholes = new String[asked.length],
				starts = new String[asked.length];
			for (int i = 0; i < asked.length; i++) wholes[i] = (starts[i] = " " + asked[i]) + " ";
			for (Emoji e : all) {
				if (!e.shown) continue;
				boolean whole = e.has(wholes);
				if (whole || e.has(starts)) l.add(
					new Found(e, whole, uses.score(e.text), EmojiUses.usual(e.text), e.length(asked, whole ? " " : ""))
				);
			}
			Collections.sort(l);
			List<Emoji> r = new ArrayList<Emoji>();
			for (Found f : l) r.add(f.emoji);
			return r;
		}
	}

	private static final class Found implements Comparable<Found> {

		final Emoji emoji;
		private final boolean whole;
		private final double used;
		private final int usual, length;

		Found(Emoji emoji, boolean whole, double used, int usual, int length) {
			this.emoji = emoji;
			this.whole = whole;
			this.used = used;
			this.usual = usual;
			this.length = length;
		}

		@Override
		public int compareTo(Found o) {
			if (whole != o.whole) return whole ? -1 : 1;
			if (used != o.used) return Double.compare(o.used, used);
			if (usual != o.usual) return usual - o.usual;
			return length != o.length ? length - o.length : emoji.at - o.emoji.at;
		}
	}

	final String text, name;
	private final int at;
	private final String[] tones;
	private boolean shown;
	private String names, words;

	private Emoji(int at, String text, String name, String[] tones) {
		this.at = at;
		this.text = text;
		this.name = name;
		this.tones = tones;
	}

	private static Catalog catalog;

	/** Lets go of the list: a page that is open keeps its own. */
	static synchronized void forget() {
		catalog = null;
	}

	/** The list of this phone, read once. */
	static synchronized Catalog catalog(Context c) {
		if (catalog == null) {
			final Paint p = new Paint();
			catalog = new Catalog(
				read(c, "emoji-list.txt"),
				new Font() {
					public boolean draws(String emoji) {
						return p.hasGlyph(emoji);
					}
				}
			);
		}
		return catalog;
	}

	/** The same list, ready for a search. */
	static synchronized Catalog searchable(Context c) {
		Catalog l = catalog(c);
		if (!l.searchable) l.words(read(c, "emoji-words.txt"));
		return l;
	}

	private static String read(Context c, String file) {
		try {
			return Store.asset(c, file);
		} catch (IOException e) {
			throw new IllegalStateException(file, e);
		}
	}

	boolean toned() {
		return tones.length > 0;
	}

	/** The name of the emoji as written, with its skin tones. */
	String named(String written) {
		StringBuilder b = new StringBuilder(name);
		for (int i = 0; i < written.length(); i += Character.charCount(written.codePointAt(i))) {
			int tone = written.codePointAt(i) - FIRST_TONE;
			if (tone >= 0 && tone < TONES.length) b.append(", ").append(TONES[tone]);
		}
		return b.toString();
	}

	/** Whether each of these texts is in the names or in the words. */
	private boolean has(String[] asked) {
		for (String w : asked) if (!names.contains(w) && !words.contains(w)) return false;
		return true;
	}

	/** How many words the shortest name with all these words has. */
	private int length(String[] asked, String end) {
		int least = Integer.MAX_VALUE;
		for (String n : names.split(";")) {
			boolean all = true;
			for (String w : asked) all &= n.contains(" " + w + end);
			if (all) least = Math.min(least, n.split(" ").length);
		}
		return least;
	}

	/** The words of a text without accents nor capitals; make-emoji.mjs writes those of the emojis the same way. */
	static String[] split(String s) {
		String t = s.toLowerCase(Locale.ROOT).replace("œ", "oe").replace("æ", "ae").replace("ß", "ss");
		t = Normalizer.normalize(t, Normalizer.Form.NFD)
			.replaceAll("\\p{M}+", "")
			.replaceAll("[^\\p{L}\\p{N}]+", " ")
			.trim();
		return t.isEmpty() ? new String[0] : t.split(" ");
	}
}
