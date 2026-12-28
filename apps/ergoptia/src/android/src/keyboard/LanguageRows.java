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
		for (int i = 0; i < status.length; i++) {
			String code = Languages.ALL[i][0];
			status[i] = ui.under(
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
			fixes[i] = (View) ui
				.toggle(
					"Corriger en " + Languages.ALL[i][1].toLowerCase(Locale.FRENCH),
					"Sinon, les corrections sont seulement proposées",
					Predictor.FIXES + code,
					true,
					null
				)
				.getParent();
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
			String s = Languages.status(a, Languages.ALL[i][0]);
			status[i].setText(s);
			status[i].setVisibility(s.isEmpty() ? View.GONE : View.VISIBLE);
			fixes[i].setVisibility(Predictor.uses(a, Languages.ALL[i][0]) ? View.VISIBLE : View.GONE);
		}
	}
}
