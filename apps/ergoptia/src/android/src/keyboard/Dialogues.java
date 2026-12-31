package keyboard;

import android.app.AlertDialog;
import android.content.DialogInterface;
import android.graphics.Color;
import android.text.Editable;
import android.text.InputType;
import android.text.TextWatcher;
import android.view.Gravity;
import android.view.View;
import android.widget.AdapterView;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.ListView;
import android.widget.ScrollView;
import android.widget.SeekBar;
import android.widget.TextView;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/** The windows the settings open: the layouts, one key, one color, the last row. */
final class Dialogues {

	private final Ui ui;

	Dialogues(Ui ui) {
		this.ui = ui;
	}

	private LinearLayout column() {
		LinearLayout l = new LinearLayout(ui.a);
		l.setOrientation(LinearLayout.VERTICAL);
		l.setPadding(ui.px(20), ui.px(10), ui.px(20), 0);
		return l;
	}

	interface Chosen {
		/** @param layout Its identity, or null for the button beside the list. */
		void chosen(String layout);
	}

	/** The list for the layout of the screen. */
	void layouts(final Act then) {
		layouts(
			ui,
			null,
			new Chosen() {
				public void chosen(String layout) {
					Store.choose(ui.a, layout);
					then.run();
				}
			}
		);
	}

	/** The list, for whoever asks; `none` names the button that chooses no layout, when there is one. */
	static void layouts(Ui ui, String none, final Chosen then) {
		final AlertDialog[] d = new AlertDialog[1];
		Chooser v = new Chooser(
			ui.a,
			new Chooser.Host() {
				public void chosen(String id) {
					d[0].dismiss();
					then.chosen(id);
				}

				public void close() {
					d[0].dismiss();
				}

				public void typing(PageInput s) {}
			},
			Palette.of(ui.a),
			ui.a.getResources().getDisplayMetrics().widthPixels,
			false
		);
		AlertDialog.Builder b = new AlertDialog.Builder(ui.a)
			.setTitle("Dispositions")
			.setMessage("Mesures du Comparateur : dix doigts sur un clavier d’ordinateur.")
			.setView(v)
			.setNegativeButton("Fermer", null);
		if (none != null) b.setNeutralButton(
			none,
			new DialogInterface.OnClickListener() {
				public void onClick(DialogInterface x, int w) {
					then.chosen(null);
				}
			}
		);
		d[0] = b.create();
		d[0].show();
	}

	/** Only the text matters after a change. */
	abstract static class Typed implements TextWatcher {

		abstract void typed(String s);

		@Override
		public void beforeTextChanged(CharSequence s, int a, int b, int c) {}

		@Override
		public void onTextChanged(CharSequence s, int a, int b, int c) {}

		@Override
		public void afterTextChanged(Editable e) {
			typed(e.toString());
		}
	}

	void key(final String code) {
		final String id = ui.prefs.getString("layout", Shared.Defaults.LAYOUT);
		final Layout l = Store.layout(ui.a);
		final EditText[] t = new EditText[4];
		final String[] was = l.rows.containsKey(code) ? l.rows.get(code) : new String[4];
		LinearLayout v = column();
		ui.begin(v);
		String[] names = { "Seule", "Avec Majuscule", "Avec AltGr", Shared.Texts.KEYS_ALTGR_SHIFT };
		for (int i = 0; i < 4; i++) {
			v.addView(ui.text(names[i], 14, ui.dim, false));
			t[i] = ui.field(Layout.isDead(was[i]) ? "Touche morte, gardée si rien n’est écrit" : "Rien", false);
			t[i].setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS);
			t[i].setText(was[i] == null || Layout.isDead(was[i]) ? "" : was[i]);
			t[i].setContentDescription(names[i]);
		}
		ScrollView s = new ScrollView(ui.a);
		s.addView(v);
		new AlertDialog.Builder(ui.a)
			.setTitle("Touche « " + l.show(l.at(code, 0)) + " »")
			.setView(s)
			.setNegativeButton("Annuler", null)
			.setNeutralButton(
				"D’origine",
				new DialogInterface.OnClickListener() {
					public void onClick(DialogInterface d, int w) {
						JSONObject o = Store.own(ui.a, id);
						o.remove(code);
						ui.prefs
							.edit()
							.putString("own_" + id, o.toString())
							.apply();
					}
				}
			)
			.setPositiveButton(
				"Enregistrer",
				new DialogInterface.OnClickListener() {
					public void onClick(DialogInterface d, int w) {
						try {
							JSONArray a = new JSONArray();
							for (int i = 0; i < 4; i++) {
								String x = t[i].getText().toString();
								a.put(!x.isEmpty() ? x : Layout.isDead(was[i]) ? was[i] : JSONObject.NULL);
							}
							JSONObject o = Store.own(ui.a, id);
							o.put(code, a);
							ui.prefs
								.edit()
								.putString("own_" + id, o.toString())
								.apply();
						} catch (JSONException e) {
							throw new IllegalStateException("own key", e);
						}
					}
				}
			)
			.show();
	}

	void color(String name, final String key, int def, final Act then) {
		color(
			name,
			ui.prefs.getInt(key, def),
			new Ui.Number() {
				public void chosen(int color) {
					ui.prefs.edit().putInt(key, color).apply();
					then.run();
				}
			}
		);
	}

	/** Asks for a color, from the one given. */
	void color(String name, int from, final Ui.Number then) {
		final float[] h = new float[3];
		Color.colorToHSV(from, h);
		LinearLayout l = column();
		final View show = new View(ui.a);
		show.setBackground(Ui.shape(Color.HSVToColor(h), ui.px(14)));
		l.addView(show, new LinearLayout.LayoutParams(-1, ui.px(64)));
		String[] names = { "Teinte", "Intensité", "Clarté" };
		for (int i = 0; i < 3; i++) {
			final int k = i;
			TextView t = ui.text(names[i], 15, ui.ink, false);
			t.setPadding(0, ui.px(12), 0, 0);
			l.addView(t);
			SeekBar x = new SeekBar(ui.a);
			x.setMax(360);
			x.setProgress((int) (i == 0 ? h[0] : h[i] * 360));
			x.setMinimumHeight(ui.px(48));
			x.setContentDescription(names[i]);
			l.addView(x, new LinearLayout.LayoutParams(-1, -2));
			x.setOnSeekBarChangeListener(
				new Ui.Slid() {
					public void onProgressChanged(SeekBar z, int w, boolean user) {
						h[k] = k == 0 ? w % 360 : w / 360f;
						show.setBackground(Ui.shape(Color.HSVToColor(h), ui.px(14)));
					}
				}
			);
		}
		new AlertDialog.Builder(ui.a)
			.setTitle(name)
			.setView(l)
			.setNegativeButton("Annuler", null)
			.setPositiveButton(
				"Choisir",
				new DialogInterface.OnClickListener() {
					public void onClick(DialogInterface d, int w) {
						then.chosen(Color.HSVToColor(h));
					}
				}
			)
			.show();
	}

	void models(final String key, final Act then) {
		String[] n = new String[Bottom.MODELS.length];
		for (int i = 0; i < n.length; i++) n[i] = Bottom.MODELS[i][0] + "\n" + Bottom.MODELS[i][1];
		new AlertDialog.Builder(ui.a)
			.setTitle("Rangée du bas")
			.setItems(
				n,
				new DialogInterface.OnClickListener() {
					public void onClick(DialogInterface d, int i) {
						ui.prefs.edit().putString(key, Bottom.MODELS[i][2]).apply();
						then.run();
					}
				}
			)
			.setNegativeButton("Fermer", null)
			.show();
	}

	/** The keys of the last row, one line each, changed in place. */
	void lines(final LinearLayout l, final List<Bottom.Cell> cells, final Act save) {
		l.removeAllViews();
		String[] marks = { "−", "+", "←", "→", "✕" },
			says = { "Moins large", "Plus large", "Vers la gauche", "Vers la droite", "Retirer" };
		for (int i = 0; i < cells.size(); i++) {
			final int n = i;
			final Bottom.Cell c = cells.get(i);
			// The name stands above its five buttons, which would leave it no room beside them at their full size.
			LinearLayout r = new LinearLayout(ui.a);
			r.setGravity(Gravity.END);
			final boolean own = c.id.equals(Bottom.TEXT);
			TextView name = ui.text(c.title(), 15, own ? ui.hot : ui.ink, own);
			name.setPadding(0, ui.px(10), 0, own ? ui.px(10) : 0);
			name.setGravity(Gravity.CENTER_VERTICAL);
			if (own) name.setMinHeight(ui.px(Ui.TARGET));
			l.addView(name, new LinearLayout.LayoutParams(-1, -2));
			if (own) Ui.tap(
				name,
				new Act() {
					void run() {
						own(l, cells, save, c);
					}
				}
			);
			for (int k = 0; k < 5; k++) {
				final int what = k;
				TextView b = ui.text(marks[k], 18, k == 4 ? ui.hot : ui.ink, true);
				b.setGravity(Gravity.CENTER);
				b.setContentDescription(says[k] + " : " + c.title());
				ui.press(b, 0, ui.px(10));
				r.addView(b, new LinearLayout.LayoutParams(ui.px(Ui.TARGET), ui.px(Ui.TARGET)));
				Ui.tap(
					b,
					new Act() {
						void run() {
							if (what == 0) c.w = Math.max(.6f, c.w - .2f);
							else if (what == 1) c.w = Math.min(9, c.w + .2f);
							else if (what == 4) cells.remove(n);
							else {
								int to = n + (what == 2 ? -1 : 1);
								if (to >= 0 && to < cells.size()) Collections.swap(cells, n, to);
							}
							save.run();
							lines(l, cells, save);
						}
					}
				);
			}
			l.addView(r);
		}
		ui.begin(l);
		ui.button(
			"Ajouter un bouton personnalisé",
			false,
			new Act() {
				void run() {
					own(l, cells, save, null);
				}
			}
		);
		ui.button(
			"Ajouter une touche",
			false,
			new Act() {
				void run() {
					new AlertDialog.Builder(ui.a)
						.setItems(
							java.util.Arrays.copyOf(Bottom.NAMES, Bottom.NAMES.length - 1),
							new DialogInterface.OnClickListener() {
								public void onClick(DialogInterface d, int i) {
									cells.add(new Bottom.Cell(Bottom.IDS[i], 1.2f));
									save.run();
									lines(l, cells, save);
								}
							}
						)
						.show();
				}
			}
		);
	}

	/** A key that types a text of the user's choice. */
	private void own(final LinearLayout l, final List<Bottom.Cell> cells, final Act save, final Bottom.Cell was) {
		LinearLayout v = column();
		ui.begin(v);
		final EditText t = ui.field("Texte écrit : @, €, une adresse, une phrase…", true),
			n = ui.field("Étiquette sur la touche (facultatif)", false);
		if (was != null) {
			t.setText(was.text);
			n.setText(was.label);
		}
		new AlertDialog.Builder(ui.a)
			.setTitle("Bouton personnalisé")
			.setView(v)
			.setNegativeButton("Annuler", null)
			.setPositiveButton(
				"Enregistrer",
				new DialogInterface.OnClickListener() {
					public void onClick(DialogInterface d, int w) {
						if (t.getText().length() == 0) {
							ui.say(Shared.Texts.WORKFLOWS_NEEDS_TEXT);
							return;
						}
						Bottom.Cell c = was == null ? new Bottom.Cell(Bottom.TEXT, 1.2f) : was;
						c.text = t.getText().toString();
						c.label = n.getText().toString();
						if (was == null) cells.add(c);
						save.run();
						lines(l, cells, save);
					}
				}
			)
			.show();
	}
}
