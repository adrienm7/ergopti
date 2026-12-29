package keyboard;

import android.widget.TextView;
import java.text.NumberFormat;
import java.util.Locale;

/** The page of the statistics: what each period adds up to, how it is counted, and the button that erases all of it. */
final class StatsPage {

	private static final int MINUTE_MS = 60000,
		HOUR_MIN = 60,
		PERCENT = 100;
	/** The size of a figure, in sp. */
	private static final int VALUE = 15;

	private StatsPage() {}

	static void rows(final Ui ui, long now, final Act again) {
		for (int i = 0; i < Shared.Statistics.PERIODS_DAYS.length; i++) {
			Stats.Day d = Stats.sum(ui.a, Shared.Statistics.PERIODS_DAYS[i], now);
			heading(ui, Shared.Statistics.PERIODS_NAME[i]);
			for (int f = 0; f < Shared.Statistics.FIGURES_ID.length; f++) ui.row(
				Shared.Statistics.FIGURES_NAME[f],
				"",
				ui.text(value(d, f), VALUE, ui.ink, false)
			);
		}
		ui.card("Comment c’est compté");
		for (int f = 0; f < Shared.Statistics.FIGURES_ID.length; f++) ui.note(
			Shared.Statistics.FIGURES_NAME[f] + " : " + Shared.Statistics.FIGURES_HOW[f]
		);
		ui.card("Effacer");
		ui.button(
			"Effacer les statistiques",
			false,
			new Act() {
				void run() {
					Stats.forget(ui.a);
					again.run();
				}
			}
		);
	}

	private static void heading(Ui ui, String period) {
		TextView t = ui.text(period, VALUE, ui.hot, true);
		if (android.os.Build.VERSION.SDK_INT >= 28) t.setAccessibilityHeading(true);
		t.setPadding(0, ui.px(16), 0, ui.px(4));
		ui.put(t);
	}

	/** One figure as it is read. */
	static String value(Stats.Day d, int figure) {
		NumberFormat n = NumberFormat.getIntegerInstance(Locale.FRANCE);
		String id = Shared.Statistics.FIGURES_ID[figure],
			unit = Shared.Statistics.FIGURES_UNIT[figure];
		if (id.equals("speed")) return Math.round(d.speed()) + unit;
		if (id.equals("keys")) return n.format(d.keys) + unit;
		if (id.equals("errors")) {
			long share = d.keys == 0 ? 0 : Math.round(((double) PERCENT * d.errors) / d.keys);
			return n.format(d.errors) + " (" + share + " %)" + unit;
		}
		if (!id.equals("time")) throw new IllegalArgumentException("figure " + id);
		long min = d.time / MINUTE_MS;
		if (min >= HOUR_MIN) return min / HOUR_MIN + " h " + (min % HOUR_MIN) + " min" + unit;
		return (min == 0 && d.time > 0 ? "< 1 min" : min + " min") + unit;
	}
}
