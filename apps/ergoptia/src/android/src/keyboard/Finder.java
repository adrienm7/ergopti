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
		/** The same name may stand twice in a page: which one it is, from 0. */
		final int nth;
		private final String asName, asRest, asChoices;

		Line(int page, String title, String section, String name, String help, String words, String behind, int nth) {
			this.page = page;
			this.section = section;
			this.name = name;
			this.help = help;
			this.behind = behind;
			this.nth = nth;
			asName = " " + plain(name);
			asRest = " " + plain(help + " " + section + " " + title + " " + words);
			asChoices = " " + plain(words) + " ";
		}
	}

	/** What the pages say of their lines while they are drawn. */
	abstract static class Listener {

		String section = "";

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
				all.add(new Line(page, title, section, name, help, words, behind, n));
			}
		};
	}

	/** What finds the view of one line again when its page is drawn. */
	static final class Aim extends Listener {

		private final String name;
		private int left;
		View found;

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
		return r.size() > MOST ? r.subList(0, MOST) : r;
	}

	/** A plural finds its singular. */
	private static String one(String w) {
		boolean many = w.length() > 3 && (w.endsWith("s") || w.endsWith("x"));
		return many ? w.substring(0, w.length() - 1) : w;
	}

	/**
	 * How well a line answers, 0 when a word is missing. The very word of a choice, asked alone, wants that choice:
	 * « sombre » finds the theme before a line that only names it.
	 */
	private static int mark(Line l, String[] words, int mistakes) {
		int all = 0;
		for (String w : words) {
			int here = l.asName.startsWith(" " + w)
				? 8
				: words.length == 1 && l.asChoices.contains(" " + w + " ")
					? Shared.Tuning.FINDER_CHOICE
					: l.asName.contains(" " + w)
						? 6
						: l.asName.contains(w)
							? 4
							: l.asRest.contains(" " + w)
								? 2
								: l.asRest.contains(w)
									? 1
									: 0;
			if (here == 0 && mistakes > 0 && w.length() >= FORGIVEN) here = near(l.asName, w) ? 2 : near(l.asRest, w) ? 1 : 0;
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
