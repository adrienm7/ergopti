package keyboard;

import android.content.Context;
import android.graphics.Paint;
import android.util.Log;
import java.io.File;
import java.io.IOException;
import java.text.Normalizer;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.Locale;

/** One emoji of the list of Unicode, and the search among all of them. */
final class Emoji {

	/** The names of the skin tones, in the order of their characters. */
	private static final String[] TONES = Shared.Emoji.TONES;
	/** Words of the search that stand in every sentence and would bring an emoji each time. */
	static final String VAGUE =
		" tres plus bien tout tous avec dans pour sans chez super comme fait bon bonne grand petit very with good well this that have from your what like nice more over open down back left right ";
	private static final int FIRST_TONE = 0x1f3fb;
	/** The least letters of a word that names an emoji. */
	static final int SHORTEST = Shared.Tuning.EMOJI_SEARCH_SHORTEST;
	/** The least letters of a keyword that names an emoji. */
	private static final int KEYWORD = Shared.Tuning.EMOJI_SEARCH_KEYWORD;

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
		private EmojiNames names;

		Catalog(String list, Font font) {
			this.font = font;
			Group g = null;
			int line = 0;
			for (int from = 0, to; from < list.length(); from = to + 1) {
				to = list.indexOf('\n', from);
				if (to < 0) to = list.length();
				if (list.startsWith("# ", from)) {
					// The first line gives the versions.
					if (line++ > 0) groups.add((g = new Group(list.substring(from + 2, to))));
					continue;
				}
				int name = list.indexOf('\t', from) + 1,
					tones = list.indexOf('\t', name) + 1;
				boolean toned = tones > 0 && tones <= to;
				Emoji e = new Emoji(
					all.size(),
					list.substring(from, name - 1),
					list.substring(name, toned ? tones - 1 : to),
					toned ? list.substring(tones, to) : ""
				);
				all.add(e);
				e.shown = font.draws(e.text);
				if (e.shown) g.emojis.add(e);
			}
		}

		/** Adds the words of the search. */
		void words(byte[] file) {
			names = new EmojiNames(file, all.size());
		}

		/** The emojis a word names by itself, the usual ones first; none for a word that says too little. */
		List<Emoji> named(String word, EmojiUses uses, int most) {
			List<Emoji> r = new ArrayList<Emoji>();
			String w = Words.fold(word);
			// A word of a longer name says too little; a keyword says enough from four letters on.
			boolean keyword = w.length() >= KEYWORD;
			if (names == null || w.length() < SHORTEST || !names.alone(w, keyword) || VAGUE.contains(" " + w + " ")) return r;
			byte[] slots = names.found(w, true);
			for (Emoji e : find(w, uses)) {
				if (r.size() == most) break;
				int own = slots[e.at] & 0xff;
				if (names.length(e.at, own) == 1 || (keyword && (own & EmojiNames.KEYWORDS) != 0)) r.add(e);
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
			if (e.toned()) for (String t : e.tones.split(" ")) if (font.draws(t)) l.add(t);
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
			if (asked.length == 0 || names == null) return new ArrayList<Emoji>();
			byte[][] wholes = new byte[asked.length][],
				starts = new byte[asked.length][];
			for (int i = 0; i < asked.length; i++) {
				wholes[i] = names.found(asked[i], true);
				starts[i] = names.found(asked[i], false);
			}
			for (Emoji e : all) {
				if (!e.shown) continue;
				boolean whole = e.has(wholes);
				if (whole || e.has(starts)) l.add(
					new Found(
						e,
						whole,
						uses.score(e.text),
						EmojiUses.usual(e.text),
						names.length(e.at, e.all(whole ? wholes : starts))
					)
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
	/** Between spaces: they are only told apart for the emoji held. */
	private final String tones;
	private boolean shown;

	private Emoji(int at, String text, String name, String tones) {
		this.at = at;
		this.text = text;
		this.name = name;
		this.tones = tones;
	}

	private static Catalog catalog;
	/** Whether it is the list the names follow. */
	private static boolean named;

	/** Lets go of the list: a page that is open keeps its own. */
	static synchronized void forget() {
		catalog = null;
	}

	/** The list of this phone, read once. */
	static synchronized Catalog catalog(Context c) {
		if (catalog == null) {
			final Paint p = new Paint();
			Font font = new Font() {
				public boolean draws(String emoji) {
					return p.hasGlyph(emoji);
				}
			};
			String came = list(c);
			catalog = came == null ? null : new Catalog(came, font);
			// A list with other groups is for another application: its names then follow no list either.
			named = catalog != null && Emojis.takes(catalog);
			if (!named) catalog = new Catalog(read(c, "emoji-list.txt"), font);
		}
		return catalog;
	}

	/** The same list, ready for a search. */
	static synchronized Catalog searchable(Context c) {
		Catalog l = catalog(c);
		File names = names(c);
		if (l.names == null && named && names != null) try {
			l.words(LanguageFile.part(names, NAMES));
		} catch (IOException | RuntimeException e) {
			// The pages go on without the search, until the file comes again.
			Log.w("Clavier", "emoji names", e);
		}
		return l;
	}

	/** The parts of the file of the names: the list they follow, then the names. */
	private static final int LIST = 0,
		NAMES = 1;

	private static File names(Context c) {
		return LanguageFiles.stored(c, "emoji-names", FileCatalog.ALL);
	}

	/** The list the names were made with, since they follow its order; null until they are there. */
	private static String list(Context c) {
		File names = names(c);
		if (names != null) try {
			return new String(LanguageFile.part(names, LIST), "UTF-8");
		} catch (IOException e) {
			Log.w("Clavier", "list of the emojis", e);
		}
		return null;
	}

	private static String read(Context c, String file) {
		try {
			return Store.asset(c, file);
		} catch (IOException e) {
			throw new IllegalStateException(file, e);
		}
	}

	boolean toned() {
		return !tones.isEmpty();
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

	/** Whether each of the words asked is in the names or in the keywords. */
	private boolean has(byte[][] asked) {
		for (byte[] slots : asked) if (slots[at] == 0) return false;
		return true;
	}

	/** The names that have all the words asked. */
	private int all(byte[][] asked) {
		int r = -1;
		for (byte[] slots : asked) r &= slots[at];
		return r;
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
