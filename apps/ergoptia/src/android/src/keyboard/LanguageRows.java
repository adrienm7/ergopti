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
							LanguageFiles.sync(a);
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
		LanguageFiles.follow(
			new Runnable() {
				public void run() {
					tell();
				}
			}
		);
	}

	/** The button that looks for newer words now, with what came of it and the day of the words. */
	static void fresh(final Activity a, final Ui ui) {
		ui.button(
			Shared.FreshWords.CHECK_NAME,
			false,
			new Act() {
				void run() {
					LanguageFiles.look(a);
				}
			}
		);
		final TextView said = ui.note("");
		said.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);
		Runnable tell = new Runnable() {
			public void run() {
				String dated = LanguageFiles.dated(a),
					now = LanguageFiles.looked(a) + (dated.isEmpty() ? "" : "\n" + dated);
				// A screen reader says again what is written again.
				if (!now.contentEquals(said.getText())) said.setText(now);
			}
		};
		tell.run();
		LanguageFiles.follow(tell);
	}

	/** The languages chosen whose words are still to come, a line for each: how far they are, or what they wait for. */
	static String coming(Activity a) {
		StringBuilder b = new StringBuilder();
		String last = "";
		for (String[] l : Languages.ALL) {
			String s = Languages.status(a, l[0]);
			if (s.isEmpty()) continue;
			// Languages that wait for one thing are named together.
			if (!s.equals(last)) b.append(b.length() == 0 ? "" : "\n")
				.append(l[1])
				.append(" : ")
				.append(s);
			else b.insert(b.lastIndexOf(" : " + s), ", " + l[1]);
			last = s;
		}
		return b.toString();
	}

	/** The names of the languages chosen. */
	static String chosen(Activity a) {
		StringBuilder b = new StringBuilder();
		for (String l : LanguageFiles.languages(a)) b.append(b.length() == 0 ? "" : ", ").append(Languages.named(l));
		return b.length() == 0 ? Shared.FreshWords.SETUP_NONE : b.toString();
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
