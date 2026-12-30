package keyboard;

import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.view.View;
import android.widget.LinearLayout;
import android.widget.TextView;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.Map;

/** What the page of the themes shows besides its switches: the ready-made themes, that of the night, and how to share one. */
final class ThemePages {

	private static final int ACROSS = 3;
	private final Ui ui;
	private final SharedPreferences prefs;
	/** Makes the whole page again, in the colors just chosen. */
	private final Act worn;

	ThemePages(Ui ui, Act worn) {
		this.ui = ui;
		this.worn = worn;
		prefs = ui.prefs;
	}

	/** Every ready-made theme, group by group, each drawn in its own colors. */
	void ready() {
		String now = Palette.theme(prefs);
		for (int g = 0; g < Shared.Themes.GROUPS_ID.length; g++) {
			TextView title = ui.text(Shared.Themes.GROUPS_NAME[g], 15, ui.ink, true);
			title.setPadding(ui.px(4), ui.px(14), ui.px(4), ui.px(4));
			// One block for each group: the card draws a line between two blocks.
			LinearLayout group = new LinearLayout(ui.a);
			group.setOrientation(LinearLayout.VERTICAL);
			group.setPadding(0, 0, 0, ui.px(8));
			group.addView(title);
			List<View> tiles = new ArrayList<View>();
			for (int i = 0; i < Palette.READY.length; i++) {
				if (!Shared.Themes.READY_GROUP[i].equals(Shared.Themes.GROUPS_ID[g])) continue;
				final String id = Palette.READY[i];
				View tile = new ThemeTile(
					ui.a,
					Palette.READY_NAMES[i],
					Palette.of(ui.a, id),
					id.equals(now),
					id.equals(now) ? ui.hot : ui.dim
				);
				Ui.tap(
					tile,
					new Act() {
						void run() {
							prefs.edit().putString("theme", id).remove("cHot").apply();
							worn.run();
						}
					}
				);
				tiles.add(tile);
			}
			lay(tiles, group);
			ui.put(group);
		}
	}

	/** Rows of tiles of one width, each row as high as the longest name in it asks for. */
	private void lay(List<View> tiles, LinearLayout group) {
		LinearLayout row = null;
		for (int i = 0; i < ((tiles.size() + ACROSS - 1) / ACROSS) * ACROSS; i++) {
			if (i % ACROSS == 0) group.addView((row = new LinearLayout(ui.a)));
			LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.MATCH_PARENT, 1);
			p.setMargins(ui.px(4), ui.px(4), ui.px(4), ui.px(4));
			row.addView(i < tiles.size() ? tiles.get(i) : new View(ui.a), p);
		}
	}

	/** The theme worn while Android is dark. */
	void night() {
		int own = Palette.themes();
		List<String> ids = new ArrayList<String>(),
			names = new ArrayList<String>();
		ids.add("");
		names.add("Le même que le jour");
		for (int i = 0; i < own; i++) {
			ids.add(Palette.THEMES[i]);
			names.add(Palette.THEME_NAMES[i]);
		}
		ids.addAll(Arrays.asList(Palette.READY));
		names.addAll(Arrays.asList(Palette.READY_NAMES));
		ui.choice(
			"Thème de nuit",
			"Porté quand Android passe en sombre",
			Palette.NIGHT,
			ids.toArray(new String[0]),
			names.toArray(new String[0]),
			Shared.Defaults.THEME_NIGHT,
			worn
		);
	}

	/** Copies the theme, sends it, or wears the one that was copied. */
	void share() {
		ui.link(
			Shared.Texts.THEMES_COPY,
			Shared.Texts.THEMES_COPY_HINT,
			"",
			new Act() {
				void run() {
					board().setPrimaryClip(ClipData.newPlainText("Thème du clavier", text()));
					ui.say("Thème copié");
				}
			}
		);
		ui.link(
			Shared.Texts.THEMES_SEND,
			"",
			"",
			new Act() {
				void run() {
					ui.a.startActivity(
						Intent.createChooser(
							new Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, text()),
							Shared.Texts.THEMES_SEND
						)
					);
				}
			}
		);
		ui.link(
			Shared.Texts.THEMES_PASTE,
			Shared.Texts.THEMES_PASTE_HINT,
			"",
			new Act() {
				void run() {
					Map<String, Object> theme = ThemeText.read(copied());
					if (theme == null) {
						ui.say(Shared.Texts.THEMES_NONE);
						return;
					}
					ThemeText.wear(prefs, theme);
					worn.run();
				}
			}
		);
	}

	private String text() {
		return ThemeText.write(prefs, Palette.of(ui.a));
	}

	private ClipboardManager board() {
		return (ClipboardManager) ui.a.getSystemService(Context.CLIPBOARD_SERVICE);
	}

	private String copied() {
		ClipData c = board().getPrimaryClip();
		CharSequence s = c == null || c.getItemCount() == 0 ? null : c.getItemAt(0).coerceToText(ui.a);
		return s == null ? "" : s.toString();
	}
}
