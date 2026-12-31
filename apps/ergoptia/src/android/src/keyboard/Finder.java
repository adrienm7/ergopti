package keyboard;

import android.view.View;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.List;

/**
 * Every line of every page of the settings, found by a few words. The pages themselves tell it their lines while they
 * are drawn, so a new setting is found without a list to keep; those another setting hides are known too.
 */
final class Finder {

	/** One line of a page. */
	static final class Line {

		final int page;
		final String section, name, help;
		/** The setting that hides this line for now, or an empty text. */
		final String behind;
		/** The name under which it is stored, or null for what is no single setting; whether it is a switch. */
		final String key;
		final boolean isSwitch;
		/** Whether this system lacks it: it comes after what can be changed. */
		final boolean isMissing;
		/** The same name may stand twice in a page: which one it is, from 0. */
		final int nth;
		/** Whether it is the page itself, which is none of its own lines. */
		final boolean isPage;
		private final String asName, asRest;

		Line(
			int page,
			String title,
			Listener said,
			String name,
			String help,
			String words,
			String behind,
			int nth,
			boolean isPage
		) {
			this.page = page;
			section = said.section;
			key = said.key;
			isSwitch = said.isSwitch;
			isMissing = said.isMissing;
			this.name = name;
			this.help = help;
			this.behind = behind;
			this.nth = nth;
			this.isPage = isPage;
			asName = " " + plain(name);
			asRest = " " + plain(help + " " + section + " " + title + " " + said.words + " " + words);
		}
	}

	/** What the pages say of their lines while they are drawn. */
	abstract static class Listener {

		/** The section, and the words of every day that find all its lines. */
		String section = "",
			words = "";
		/** The setting of the next line, whether it is a switch, and whether this system lacks it. */
		String key;
		boolean isSwitch, isMissing;

		/** @param words What else finds it: the names of its choices. */
		abstract void line(String name, String help, String words, View v);

		/** A line that is not drawn, and the name of the setting it waits for. */
		void hidden(String name, String help, String behind) {}
	}

	/** The pages read, one after the other, and their lines. */
	final List<Line> all = new ArrayList<Line>();
	/** The least letters of a word that may hold one mistake. */
	private static final int FORGIVEN = Shared.Tuning.FINDER_FORGIVEN;
	static final int MOST = Shared.Tuning.FINDER_MOST;
	/** How much of a word is tried when nothing holds it whole: from its longest part to the shortest that means something. */
	private static final int LONGEST_PART = Shared.Tuning.FINDER_LONGEST_PART,
		SHORTEST_PART = Shared.Tuning.FINDER_SHORTEST_PART;

	/** What reads the lines of a page while it is drawn. */
	Listener reading(final int page, final String title) {
		return new Listener() {
			void line(String name, String help, String words, View v) {
				keep(name, help, words, "");
			}

			@Override
			void hidden(String name, String help, String behind) {
				keep(name, help, "", behind);
			}

			private void keep(String name, String help, String words, String behind) {
				int n = 0;
				for (Line l : all) if (l.page == page && l.name.equals(name) && l.behind.isEmpty()) n++;
				all.add(new Line(page, title, this, name, help, words, behind, n, false));
			}
		};
	}

	/** A page itself is found like its lines, by its name, what it holds and the words of every day. */
	void page(int page, String title, String help, String words) {
		Listener said = reading(page, title);
		said.words = words;
		all.add(new Line(page, title, said, title, help, "", "", 0, true));
	}

	/** What finds the view of one line again when its page is drawn. */
	static final class Aim extends Listener {

		private final String name;
		private int left;
		View found;

		/** The first line of this name. */
		Aim(String name) {
			this.name = name;
		}

		Aim(Line l) {
			name = l.behind.isEmpty() ? l.name : l.behind;
			left = l.behind.isEmpty() ? l.nth : 0;
		}

		void line(String name, String help, String words, View v) {
			if (found == null && name.equals(this.name) && left-- == 0) found = v;
		}
	}

	/** Words without accents nor signs, one space between two. */
	static String plain(String s) {
		return Words.fold(s).replaceAll("[^\\p{L}\\p{N}]+", " ").trim();
	}

	/** The lines that hold every word asked, the best first; one mistake a word is forgiven when nothing holds them. */
	List<Line> find(String asked) {
		String[] words = plain(asked).split(" ");
		List<Line> r = new ArrayList<Line>();
		if (words[0].isEmpty()) return r;
		for (int i = 0; i < words.length; i++) words[i] = one(words[i]);
		for (int mistakes = 0; mistakes < 2 && r.isEmpty(); mistakes++) {
			final java.util.Map<Line, Integer> marks = new java.util.IdentityHashMap<Line, Integer>();
			for (Line l : all) {
				int mark = mark(l, words, mistakes);
				if (mark == 0) continue;
				marks.put(l, mark);
				r.add(l);
			}
			Collections.sort(
				r,
				new Comparator<Line>() {
					public int compare(Line a, Line b) {
						return marks.get(b) - marks.get(a);
					}
				}
			);
		}
		// Among the best, what this system lacks comes after what can be changed.
		List<Line> best = new ArrayList<Line>(),
			missing = new ArrayList<Line>();
		for (Line l : r.subList(0, Math.min(MOST, r.size()))) (l.isMissing ? missing : best).add(l);
		best.addAll(missing);
		return best;
	}

	/** The lines that answer best to a part of what was asked, for when nothing holds every word of it. */
	List<Line> maybe(String asked, int most) {
		List<Line> r = new ArrayList<Line>();
		String[] words = plain(asked).split(" ");
		for (int length = LONGEST_PART; length >= SHORTEST_PART && r.size() < most; length--) for (String w : words) {
			if (w.length() < SHORTEST_PART) continue;
			for (Line l : find(w.substring(0, Math.min(length, w.length())))) if (r.size() < most && !r.contains(l)) r.add(l);
		}
		return r;
	}

	/** A plural finds its singular. */
	private static String one(String w) {
		boolean many = w.length() > 3 && (w.endsWith("s") || w.endsWith("x"));
		return many ? w.substring(0, w.length() - 1) : w;
	}

	/** How well a line answers, 0 when a word is missing. */
	private static int mark(Line l, String[] words, int mistakes) {
		int all = 0;
		for (String w : words) {
			int here = l.asName.startsWith(" " + w)
				? 8
				: l.asName.contains(" " + w)
					? 6
					: l.asName.contains(w)
						? 4
						: l.asRest.contains(" " + w)
							? 2
							: l.asRest.contains(w)
								? 1
								: 0;
			if (here == 0 && mistakes > 0 && w.length() >= FORGIVEN) here = begins(l.asName.trim(), w)
				? 3
				: near(l.asName, w)
					? 2
					: near(l.asRest, w)
						? 1
						: 0;
			if (here == 0) return 0;
			all += here;
		}
		return all;
	}

	/** Whether a word of a text begins like this one, but for one letter. */
	private static boolean near(String text, String w) {
		for (String t : text.trim().split(" ")) if (t.length() >= w.length() - 1 && begins(t, w)) return true;
		return false;
	}

	/** One letter changed, missing, added, or two that changed places. */
	private static boolean begins(String t, String w) {
		int i = 0;
		while (i < w.length() && i < t.length() && w.charAt(i) == t.charAt(i)) i++;
		if (i == w.length()) return true;
		String rest = w.substring(i + 1);
		if (t.startsWith(rest, i) || t.startsWith(rest, i + 1) || t.startsWith(w.substring(i), i + 1)) return true;
		return (
			i + 1 < t.length() &&
			w.charAt(i) == t.charAt(i + 1) &&
			w.charAt(i + 1) == t.charAt(i) &&
			t.startsWith(w.substring(i + 2), i + 2)
		);
	}
}
