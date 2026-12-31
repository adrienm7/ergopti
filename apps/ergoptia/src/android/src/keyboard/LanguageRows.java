package keyboard;

import android.app.Activity;
import android.view.View;
import android.widget.TextView;
import java.util.Locale;

/** The languages of the page « Suggestions »: choosing one is all there is to do, its words come by themselves. */
final class LanguageRows {

	private final Activity a;
	private final TextView[] status = new TextView[Languages.ALL.length];
	/** For each language, whether its mistakes are corrected: shown once the language is chosen. */
	private final View[] fixes = new View[Languages.ALL.length];

	LanguageRows(final Activity a, Ui ui) {
		this.a = a;
		// With a list, each keyboard has its languages: here they are only told.
		boolean listed = InUse.listed(ui.prefs);
		if (listed) ui.note(Shared.Texts.KEYBOARDS_LANGUAGES_THERE);
		for (int i = 0; i < status.length; i++) {
			String code = Languages.ALL[i][0];
			if (listed && !Predictor.uses(a, code)) continue;
			if (listed) {
				status[i] = ui.text("", 13.5f, ui.dim, false);
				((android.widget.LinearLayout) ui.row(Languages.ALL[i][1], "", null).getChildAt(0)).addView(status[i]);
			} else status[i] = ui.under(
				ui.toggle(
					Languages.ALL[i][1],
					"",
					Predictor.LANGUAGE + code,
					Predictor.usual(a, code),
					new Act() {
						void run() {
							Languages.sync(a);
							tell();
						}
					}
				)
			);
			String fix = "Corriger en " + Languages.ALL[i][1].toLowerCase(Locale.FRENCH),
				help = "Sinon, les corrections sont seulement proposées";
			// The search leads to the language as long as this line waits for it.
			Finder.Listener lines = ui.lines;
			if (lines != null && !Predictor.uses(a, code)) {
				lines.hidden(fix, help, Languages.ALL[i][1]);
				ui.lines = null;
			}
			fixes[i] = (View) ui.toggle(fix, help, Predictor.FIXES + code, true, null).getParent();
			ui.lines = lines;
		}
		tell();
		Languages.changed = new Runnable() {
			public void run() {
				tell();
			}
		};
	}

	private void tell() {
		for (int i = 0; i < status.length; i++) {
			if (status[i] == null) continue;
			String s = Languages.status(a, Languages.ALL[i][0]);
			status[i].setText(s);
			status[i].setVisibility(s.isEmpty() ? View.GONE : View.VISIBLE);
			fixes[i].setVisibility(Predictor.uses(a, Languages.ALL[i][0]) ? View.VISIBLE : View.GONE);
		}
	}
}
