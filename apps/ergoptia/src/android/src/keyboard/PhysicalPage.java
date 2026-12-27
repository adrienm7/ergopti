package keyboard;

import android.app.AlertDialog;
import android.content.ActivityNotFoundException;
import android.content.DialogInterface;
import android.content.Intent;
import android.content.SharedPreferences;
import android.provider.Settings;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import java.util.List;

/** What only code can draw on the page of the physical keyboards: each keyboard, each key with two roles, Android's own. */
final class PhysicalPage {

	private PhysicalPage() {}

	/** One card for each keyboard that wrote here: its layout and its shape. */
	static void keyboards(final Ui ui, final Act again) {
		final SharedPreferences p = ui.prefs;
		List<String> all = Keyboards.seen(p);
		if (all.isEmpty()) ui.note("Aucun clavier branché n’a encore écrit ici.");
		for (final String id : all) {
			String own = Keyboards.layout(p, id);
			ui.link(
				p.getString(Keyboards.key(id, Keyboards.NAME), ""),
				"Sa disposition",
				own.equals(Keyboards.SAME) || !Store.has(ui.a, own) ? "Comme à l’écran" : Store.layout(ui.a, own).name,
				new Act() {
					void run() {
						Dialogues.layouts(
							ui,
							"Comme à l’écran",
							new Dialogues.Chosen() {
								public void chosen(String layout) {
									p.edit()
										.putString(Keyboards.key(id, Keyboards.LAYOUT), layout == null ? Keyboards.SAME : layout)
										.apply();
									again.run();
								}
							}
						);
					}
				}
			);
			ui.choice(
				"Sa forme",
				"",
				Keyboards.key(id, Keyboards.SHAPE),
				Places.SHAPES,
				Places.SHAPE_NAMES,
				Places.ISO,
				null
			);
			ui.button(
				"Oublier ce clavier",
				false,
				new Act() {
					void run() {
						Keyboards.forget(p, id);
						again.run();
					}
				}
			);
		}
	}

	/** One line for each key: what it does, and a window with its choices. */
	static void roles(Ui ui, Act again) {
		for (int i = 0; i < Roles.KEYS.length; i++) {
			final String id = Roles.KEYS[i],
				name = Roles.KEY_NAMES[i];
			ui.link(
				name,
				Roles.said(ui.prefs, id),
				"",
				window(
					ui,
					name,
					again,
					new Filler() {
						void fill(Ui w) {
							role(w, id);
						}
					}
				)
			);
		}
		ui.note(
			"Android garde pour lui les raccourcis du système, comme Alt et Tab : une touche maintenue ne les fait pas. Verr. Maj allume encore son voyant."
		);
	}

	/** The layer of navigation, whose many keys stand in a window of their own. */
	static void navigation(Ui ui, Act again) {
		int own = 0;
		for (String key : Navigation.keys()) if (!ui.prefs.getString(Navigation.KEY + key, "").isEmpty()) own++;
		ui.link(
			"Ses touches",
			own == 0
				? "Comme conseillé : flèches, mots, lignes, sélection"
				: own + (own > 1 ? " touches changées" : " touche changée"),
			"",
			window(
				ui,
				"Couche de navigation",
				again,
				new Filler() {
					void fill(Ui w) {
						Navigation.settings(w);
					}
				}
			)
		);
	}

	private abstract static class Filler {

		abstract void fill(Ui w);
	}

	/** Opens a window of rows; the page is drawn again once it closes, since its line says what was chosen. */
	private static Act window(final Ui ui, final String title, final Act again, final Filler filler) {
		return new Act() {
			void run() {
				LinearLayout column = new LinearLayout(ui.a);
				column.setOrientation(LinearLayout.VERTICAL);
				column.setPadding(ui.px(20), ui.px(8), ui.px(20), 0);
				ScrollView scroll = new ScrollView(ui.a);
				scroll.addView(column);
				Ui w = new Ui(ui.a);
				w.begin(column);
				filler.fill(w);
				new AlertDialog.Builder(ui.a)
					.setTitle(title)
					.setView(scroll)
					.setPositiveButton("Fermer", null)
					.setOnDismissListener(
						new DialogInterface.OnDismissListener() {
							public void onDismiss(DialogInterface d) {
								again.run();
							}
						}
					)
					.show();
			}
		};
	}

	private static void role(Ui w, String id) {
		w.choice("Tapée", "", Roles.tapKey(id), Roles.TAPS, Roles.TAP_NAMES, Roles.advised(id, false), null);
		w.choice("Maintenue", "", Roles.holdKey(id), Roles.HOLDS, Roles.HOLD_NAMES, Roles.advised(id, true), null);
		String[] taps = { "Tapée deux fois", "Tapée trois fois" },
			holds = { "Maintenue après une tape", "Maintenue après deux tapes" };
		for (int n = 0; n < Roles.PRESSES.length; n++) {
			int press = Roles.PRESSES[n];
			again(w, taps[n], id, press, false, Roles.TAPS_AGAIN, Roles.TAP_AGAIN_NAMES);
			again(w, holds[n], id, press, true, Roles.HOLDS_AGAIN, Roles.HOLD_AGAIN_NAMES);
		}
		w.note(
			"Avec un choix pour plusieurs tapes, la première action attend la durée de l’appui court, sauf quand la suivante la remplace, comme Copier puis Couper."
		);
	}

	private static void again(Ui w, String name, String id, int press, boolean hold, String[] ids, String[] names) {
		String usual = Roles.shownAgain(w.prefs, id, press, hold);
		w.choice(name, "", Roles.againKey(id, press, hold), ids, names, usual, null);
	}

	/** The page of Android where a keyboard takes one of the layouts given to it. */
	static void system(final Ui ui) {
		ui.link(
			"Clavier physique d’Android",
			"Y choisir la disposition d’un clavier branché",
			"",
			new Act() {
				void run() {
					try {
						ui.a.startActivity(new Intent(Settings.ACTION_HARD_KEYBOARD_SETTINGS));
					} catch (ActivityNotFoundException e) {
						ui.a.startActivity(new Intent(Settings.ACTION_INPUT_METHOD_SETTINGS));
					}
				}
			}
		);
	}
}
