package keyboard;

import android.app.Activity;
import android.view.View;
import android.widget.TextView;

/** The languages of the page « Suggestions »: choosing one is all there is to do, its words come by themselves. */
final class LanguageRows {

	private final Activity a;
	private final TextView[] status = new TextView[Languages.ALL.length];

	LanguageRows(final Activity a, Ui ui) {
		this.a = a;
		ui.card(
			"Langues que j’écris",
			"La langue de la phrase est reconnue pendant la frappe : les mots proposés et les corrections la suivent."
		);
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
						}
					}
				)
			);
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
		}
	}
}
