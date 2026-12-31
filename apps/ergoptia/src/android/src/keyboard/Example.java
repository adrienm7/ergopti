package keyboard;

import java.util.Arrays;

/** Made-up numbers for the pictures of a widget nothing was typed for yet; never on the home screen. */
final class Example {

	/** How much is typed in each hour of the day, and how the pace of the days goes round. */
	private static final int[] BUSY = Shared.Widgets.EXAMPLE_HOURS,
		PACE = Shared.Widgets.EXAMPLE_PACE;

	private Example() {}

	/** Whether the numbers of this widget come from the statistics. */
	static boolean has(String widget) {
		// Each figure of a composed one says itself that it is not there.
		if (widget.equals(Composed.WIDGET)) return false;
		for (String read : Shared.Widgets.WIDGETS_READS[Widgets.index(widget)])
			if (Arrays.asList("days", "hours", Tally.KEYS, Tally.LANGUAGES, Tally.APPS).contains(read)) return true;
		return false;
	}

	/** The days that end today, by the calendar of these figures. */
	static Figures figures(Figures of) {
		Figures f = new Figures();
		f.today = of.today;
		f.weekStart = of.weekStart;
		for (int i = 0; i < Shared.Widgets.EXAMPLE_DAYS; i++) {
			Stats.Day all = new Stats.Day();
			for (int h = 0; h < BUSY.length; h++) {
				Stats.Day d = day(BUSY[h] * PACE[i % PACE.length], i);
				all.add(d);
				if (i >= f.hours.length) continue;
				if (f.hours[i] == null) f.hours[i] = new Stats.Day[BUSY.length];
				if (d.keys > 0) f.hours[i][h] = d;
			}
			f.days[i] = all;
		}
		int n = 0;
		for (String code : Shared.Widgets.FIND_ORDER) f.keys.put(code, 900 / ++n);
		f.languages.put("fr", 71);
		f.languages.put("en", 22);
		f.languages.put("es", 7);
		f.apps.put("com.android.settings", 60);
		f.apps.put("android", 40);
		return f;
	}

	/** A day faster as it is nearer, and an hour that differs from its neighbor: a line has something to show. */
	private static Stats.Day day(int share, int back) {
		Stats.Day d = new Stats.Day();
		d.keys = Shared.Widgets.EXAMPLE_KEYS * share;
		d.errors = d.keys / 25;
		d.produced = share;
		d.replaced = share / 4;
		d.saved[Stats.HOTSTRING] = share / 2;
		d.saved[Stats.COMPLETION] = share / 6;
		d.saved[Stats.CORRECTION] = share / 12;
		d.time =
			(long) d.keys *
			(Shared.Widgets.EXAMPLE_KEY_MS +
				back / 2 +
				Shared.Widgets.EXAMPLE_SLOWER * (share % 5) -
				Shared.Widgets.EXAMPLE_SLOWER * (back % 3));
		return d;
	}
}
