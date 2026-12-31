package keyboard;

import android.app.AlertDialog;
import android.content.DialogInterface;
import android.text.InputType;
import android.widget.EditText;
import android.widget.LinearLayout;
import java.util.List;

/** The page « Appui long »: what each key gives. */
final class HeldPage {

	private final Ui ui;
	private final Act again;

	HeldPage(Ui ui, Act again) {
		this.ui = ui;
		this.again = again;
	}

	void draw() {
		final Layout l = Store.layout(ui.a);
		ui.card(
			Shared.Texts.HELD_TITLE,
			Shared.Texts.HELD_INTRO.replace("{layout}", l.name) +
				". Un appui sur une ligne, ou sur le dessin du clavier, le change."
		);
		int changed = 0;
		List<String> codes = new java.util.ArrayList<String>(l.rows.keySet());
		// The letters, which have accents, then the digits and the signs.
		java.util.Collections.sort(
			codes,
			new java.util.Comparator<String>() {
				private String place(String code) {
					String s = l.at(code, 0);
					return s == null ? "" : (Layout.letter(s) ? "0" : "1") + Words.fold(s) + s;
				}

				public int compare(String a, String b) {
					return place(a).compareTo(place(b));
				}
			}
		);
		for (final String code : codes) {
			String now = l.at(code, 0);
			// A dead key, Space and the keys of the big boards do something else when they are held.
			if (now == null || Layout.isDead(now) || now.trim().isEmpty() || Way.is(now) || Guess.is(now)) continue;
			boolean own = Held.own(ui.prefs, l.id, code) != null;
			if (own) changed++;
			ui.link(
				l.show(now),
				own ? "Choisi" : "",
				shown(l, code, now),
				new Act() {
					void run() {
						ask(code);
					}
				}
			);
		}
		if (changed > 0) ui.button(
			Shared.Texts.KEYS_RESET,
			false,
			new Act() {
				void run() {
					ui.prefs
						.edit()
						.remove(Held.KEYS + l.id)
						.apply();
					again.run();
				}
			}
		);
	}

	/** What a key offers on the keyboard in use, its accents first. */
	private List<String> usual(Layout l, String code, String now) {
		List<String> languages = InUse.languages(ui.a, "");
		return Held.usual(l, code, now, languages == null ? java.util.Collections.<String>emptyList() : languages);
	}

	/** The signs of a key, whatever the order of use. */
	private String shown(Layout l, String code, String now) {
		String own = Held.own(ui.prefs, l.id, code);
		StringBuilder b = new StringBuilder();
		for (String s : own == null ? usual(l, code, now) : Held.parted(own))
			b.append(b.length() == 0 ? "" : " ").append(l.show(s));
		return b.length() == 0 ? "Rien" : b.toString();
	}

	/** Asks for the signs of a key. */
	void ask(final String code) {
		final Layout l = Store.layout(ui.a);
		String now = l.at(code, 0),
			own = Held.own(ui.prefs, l.id, code);
		LinearLayout v = new LinearLayout(ui.a),
			column = ui.column();
		v.setOrientation(LinearLayout.VERTICAL);
		v.setPadding(ui.px(20), ui.px(8), ui.px(20), 0);
		ui.into(v);
		ui.note(
			"Jusqu’à " +
				Held.MOST +
				" signes ou petits textes, séparés par une espace. Le premier est choisi si le doigt ne bouge pas."
		);
		final EditText t = ui.field("Par exemple é è ê", false);
		ui.into(column);
		t.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS);
		t.setContentDescription(Shared.Texts.HELD_SIGNS);
		t.setText(own != null ? own : written(usual(l, code, now)));
		new AlertDialog.Builder(ui.a)
			.setTitle(Shared.Texts.HELD_OF.replace("{key}", l.show(now)))
			.setView(v)
			.setNegativeButton("Annuler", null)
			.setNeutralButton(
				"D’origine",
				new DialogInterface.OnClickListener() {
					public void onClick(DialogInterface d, int w) {
						Held.choose(ui.prefs, l.id, code, null);
						again.run();
					}
				}
			)
			.setPositiveButton(
				"Enregistrer",
				new DialogInterface.OnClickListener() {
					public void onClick(DialogInterface d, int w) {
						try {
							String mine = Personal.ofUse(ui.a);
							Held.choose(ui.prefs, mine, code, t.getText().toString());
							Personal.tell(ui, l.id, mine);
						} catch (java.io.IOException e) {
							ui.say(Shared.Texts.APP_PAGES_FAILED.replace("{why}", String.valueOf(e.getMessage())));
						} catch (org.json.JSONException e) {
							throw new IllegalStateException("own key", e);
						}
						again.run();
					}
				}
			)
			.show();
	}

	/** A dead key has no sign to write in a field, nor has a space. */
	private static String written(List<String> signs) {
		StringBuilder b = new StringBuilder();
		for (String s : signs)
			if (!Layout.isDead(s) && !s.trim().isEmpty()) b.append(b.length() == 0 ? "" : " ").append(s.trim());
		return b.toString();
	}
}
