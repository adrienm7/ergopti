package keyboard;

import android.content.ActivityNotFoundException;
import android.content.Intent;
import android.content.SharedPreferences;
import android.provider.Settings;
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

	/** Two lines for each key: tapped, then held. */
	static void roles(Ui ui) {
		for (int i = 0; i < Roles.KEYS.length; i++) {
			String id = Roles.KEYS[i],
				name = Roles.KEY_NAMES[i];
			ui.choice(name + ", tapée", "", Roles.tapKey(id), Roles.TAPS, Roles.TAP_NAMES, Roles.advised(id, false), null);
			ui.choice(
				name + ", maintenue",
				"",
				Roles.holdKey(id),
				Roles.HOLDS,
				Roles.HOLD_NAMES,
				Roles.advised(id, true),
				null
			);
		}
		ui.note(
			"Android garde pour lui les raccourcis du système, comme Alt et Tab : une touche maintenue ne les fait pas. Verr. Maj allume encore son voyant."
		);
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
