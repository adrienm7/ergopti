package keyboard;

import android.view.View;
import ergopti.search.SearchEntry;
import ergopti.search.SearchIndex;
import ergopti.search.SearchResult;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/**
 * Every line of every page of the settings, found by what someone calls it. The pages themselves tell it their lines
 * while they are drawn, so a new setting is found without a list to keep; those another setting hides are known too.
 * The search itself is the shared engine; what people call each setting is a file of the shared data.
 */
final class Finder {

	/** One line of a page. */
	static final class Line {

		final int page;
		final String title, section, name, help, words;
		/** The setting that hides this line for now, or an empty text. */
		final String behind;
		/** The same name may stand twice in a page: which one it is, from 0. */
		final int nth;

		Line(int page, String title, String section, String name, String help, String words, String behind, int nth) {
			this.page = page;
			this.title = title;
			this.section = section;
			this.name = name;
			this.help = help;
			this.words = words;
			this.behind = behind;
			this.nth = nth;
		}
	}

	/** One answer: a line, whether the search is sure of it, and the parts of its name to mark. */
	static final class Found {

		final Line line;
		final boolean sure;
		final List<int[]> marks;

		Found(Line line, boolean sure, List<int[]> marks) {
			this.line = line;
			this.sure = sure;
			this.marks = marks;
		}
	}

	/** Stands between two names of choices. */
	static final String BETWEEN = "\n";

	/** What the pages say of their lines while they are drawn. */
	abstract static class Listener {

		String section = "";

		/** @param words What else finds it: the names of its choices, with BETWEEN between two. */
		abstract void line(String name, String help, String words, View v);

		/** A line that is not drawn, and the name of the setting it waits for. */
		void hidden(String name, String help, String behind) {}
	}

	/** The pages read, one after the other, and their lines. */
	final List<Line> all = new ArrayList<Line>();
	private SearchIndex index;

	static final int MOST = Shared.Tuning.FINDER_MOST;
	private static final int MAYBES = Shared.Tuning.FINDER_MAYBES;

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

	/** The languages people may ask in: that of the pages first. */
	private static final String[] ASKED_IN = { "fr", "en" };
	/** The file of what people call the settings, whose columns are the label in each language, then the names in each. */
	static final String CALLED = "settings-search.tsv";
	private static final String NAMES = "\\|";

	private static List<String> list(String joined, String between) {
		return joined.isEmpty() ? Collections.<String>emptyList() : Arrays.asList(joined.split(between));
	}

	/**
	 * Gets ready to search the lines read so far; long enough on an old phone to stay off the screen's thread.
	 * @param called The text of CALLED.
	 * @param near The letters around each letter of the layout in use.
	 */
	void prepare(String called, Map<Character, String> near) {
		Map<String, List<String[]>> byLabel = new HashMap<String, List<String[]>>();
		for (String row : called.split("\n")) {
			String[] columns = row.split("\t", -1);
			List<String[]> same = byLabel.get(columns[0]);
			if (same == null) byLabel.put(columns[0], (same = new ArrayList<String[]>()));
			same.add(columns);
		}
		List<SearchEntry> entries = new ArrayList<SearchEntry>();
		for (int i = 0; i < all.size(); i++) {
			Line l = all.get(i);
			List<String[]> known = byLabel.get(l.name);
			for (int k = 0; k < ASKED_IN.length; k++) {
				// A line no file names has only the words of its page.
				if (k > 0 && known == null) continue;
				List<String> names = new ArrayList<String>();
				if (known != null) for (String[] columns : known) names.addAll(list(columns[ASKED_IN.length + k], NAMES));
				String section = l.section.equals(l.title) ? l.title : l.section + " " + l.title;
				entries.add(
					k == 0
						? new SearchEntry(String.valueOf(i), ASKED_IN[k], l.name, l.help, section, names, list(l.words, BETWEEN))
						: new SearchEntry(
								String.valueOf(i),
								ASKED_IN[k],
								known.get(0)[k],
								"",
								"",
								names,
								Collections.<String>emptyList()
							)
				);
			}
		}
		index = new SearchIndex(entries, near);
	}

	/** Whether it can answer. */
	boolean ready() {
		return index != null;
	}

	/** The lines that answer, the best first: those the search is sure of, then a few it is not. */
	List<Found> find(String asked) {
		List<Found> sure = new ArrayList<Found>(),
			maybe = new ArrayList<Found>();
		for (SearchResult r : index.search(asked, MOST)) {
			List<int[]> marks = r.language.equals(ASKED_IN[0]) ? r.inTitle : Collections.<int[]>emptyList();
			Found f = new Found(all.get(Integer.parseInt(r.id)), r.sure, marks);
			if (r.sure) sure.add(f);
			else if (maybe.size() < MAYBES) maybe.add(f);
		}
		sure.addAll(maybe);
		return sure;
	}

	/** The keys that write letters, as a keyboard of the United States prints them: the layouts name them so. */
	private static final String[][] KEYS = {
		{ "KeyQ", "KeyW", "KeyE", "KeyR", "KeyT", "KeyY", "KeyU", "KeyI", "KeyO", "KeyP" },
		{ "KeyA", "KeyS", "KeyD", "KeyF", "KeyG", "KeyH", "KeyJ", "KeyK", "KeyL", "Semicolon" },
		{ "KeyZ", "KeyX", "KeyC", "KeyV", "KeyB", "KeyN", "KeyM", "Comma", "Period", "Slash" },
	};
	/** The keys around one, as rows below it then keys to its right: each row stands a little to the right of the one above. */
	private static final int[][] AROUND = {
		{ 0, -1 },
		{ 0, 1 },
		{ -1, 0 },
		{ -1, 1 },
		{ 1, -1 },
		{ 1, 0 },
	};

	/** The letters around each letter of a layout; none for a board of big keys, where a finger misses otherwise. */
	static Map<Character, String> near(Layout l) {
		Map<Character, String> r = new HashMap<Character, String>();
		if (l.big != null) return r;
		for (int row = 0; row < KEYS.length; row++) for (int at = 0; at < KEYS[row].length; at++) {
			String letter = l.at(KEYS[row][at], 0);
			if (!Layout.letter(letter) || letter.length() != 1) continue;
			StringBuilder around = new StringBuilder();
			for (int[] step : AROUND) {
				int y = row + step[0],
					x = at + step[1];
				if (y < 0 || y == KEYS.length || x < 0 || x == KEYS[y].length) continue;
				String other = l.at(KEYS[y][x], 0);
				if (Layout.letter(other) && other.length() == 1) around.append(other);
			}
			r.put(letter.charAt(0), around.toString());
		}
		return r;
	}
}
