package keyboard;

import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.TreeMap;

/** The page « Mes changements »: every setting that is no longer the usual one, on the page where it stands. */
final class ChangesPage {

	interface Host {
		/** Reads the lines of one page; false once there is none left. */
		boolean read(Finder into, int page);

		String title(int page);

		void open(Finder.Line l);
	}

	private final Ui ui;
	private final Host host;

	ChangesPage(Ui ui, Host host) {
		this.ui = ui;
		this.host = host;
	}

	void draw() {
		// The settings that no page holds are said by what they belong to.
		Map<String, Object> others = new HashMap<String, Object>();
		for (Map.Entry<String, ?> e : ui.prefs.getAll().entrySet())
			if (ConfigFile.holds(e.getKey()) && ConfigFile.changed(ui.prefs, e.getKey())) others.put(
				e.getKey(),
				e.getValue()
			);
		if (others.isEmpty()) {
			ui.note(Shared.Texts.SETTINGS_CHANGES_NONE);
			return;
		}
		// The search reads every page to look in it: this page is no exception, and holds no line of its own.
		if (ui.lines != null) return;
		Finder all = new Finder();
		for (int page = 0; host.read(all, page); page++);
		Map<Integer, Boolean> begun = new TreeMap<Integer, Boolean>();
		for (final Finder.Line l : all.all) {
			// A setting of each mode has one line, whatever the modes it was changed in.
			if (l.key == null || others.remove(l.key) == null) continue;
			if (begun.put(l.page, true) == null) ui.card(host.title(l.page));
			ui.changed(
				l.name,
				Changes.now(l.key, ui.prefs.getAll().get(l.key)),
				l.key,
				new Act() {
					void run() {
						host.open(l);
					}
				}
			);
		}
		List<String> rest = Changes.between(new HashMap<String, Object>(), others);
		if (rest.isEmpty()) return;
		ui.card(Shared.Texts.SETTINGS_CHANGES_OTHERS);
		for (String s : rest) ui.note(s);
	}
}
