package keyboard;

import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.text.InputType;
import android.view.Gravity;
import android.view.View;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.HorizontalScrollView;
import android.widget.LinearLayout;
import android.widget.TextView;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.Map;

/** What the page of the themes shows besides its switches: the ready-made themes, that of the night, and how to share one. */
final class ThemePages {

	private final Ui ui;
	private final SharedPreferences prefs;
	/** Makes the whole page again, in the colors just chosen. */
	private final Act worn;
	private final int across;
	/** The themes the user likes and those worn last, the latest first: their names, with commas. */
	static final String LIKED = "themesLiked",
		LAST = "themesLast";
	/** The group in sight; none, the first themes of each. */
	String kind = "";
	private LinearLayout chips;
	private ThemeCards tiles;
	private final KeyboardView.Host host;

	/** @param width That of the page, in dp. @param host What the small keyboards belong to; they are never pressed. */
	ThemePages(Ui ui, int width, KeyboardView.Host host, Act worn) {
		this.host = host;
		across = Math.max(Shared.Tuning.THEMES_ACROSS, width / Shared.Tuning.THEMES_CARD);
		this.ui = ui;
		this.worn = worn;
		prefs = ui.prefs;
	}

	/** The ready-made themes: a field that looks for one by its name, their groups to choose from, then the tiles. */
	void ready() {
		// The search of the settings only reads the lines of the page.
		if (ui.lines != null) {
			ui.known(Shared.Texts.THEMES_SEARCH, Shared.Themes.GROUPS_NAME, ui.column());
			return;
		}
		Drawings.show(ui.a);
		LinearLayout block = new LinearLayout(ui.a),
			card = ui.column();
		block.setOrientation(LinearLayout.VERTICAL);
		ui.put(block);
		ui.into(block);
		final EditText field = ui.field(Shared.Texts.THEMES_SEARCH, false);
		field.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS);
		ui.put(kinds());
		tiles = new ThemeCards(ui, host);
		ui.put(tiles);
		ui.into(card);
		fill("");
		field.addTextChangedListener(
			new Dialogues.Typed() {
				@Override
				void typed(String text) {
					fill(Finder.plain(text.trim()));
				}
			}
		);
	}

	/** The pictures came: those in sight show theirs. */
	void drawn() {
		if (tiles != null) tiles.again();
	}

	/** One chip for each group, on a line that slides, the one in use in sight. */
	private View kinds() {
		HorizontalScrollView slides = new HorizontalScrollView(ui.a);
		slides.setHorizontalScrollBarEnabled(false);
		slides.setContentDescription(Shared.Texts.THEMES_KINDS);
		chips = new LinearLayout(ui.a);
		slides.addView(chips);
		chip("", Shared.Texts.THEMES_ALL);
		chip(LIKED, Shared.Texts.THEMES_LIKED);
		chip(LAST, Shared.Texts.THEMES_LAST);
		for (int g = 0; g < Shared.Themes.GROUPS_ID.length; g++) chip(
			Shared.Themes.GROUPS_ID[g],
			Shared.Themes.GROUPS_NAME[g]
		);
		slides.post(
			new Runnable() {
				public void run() {
					seen();
				}
			}
		);
		return slides;
	}

	private void chip(final String id, String name) {
		TextView t = ui.text(name, 15, ui.ink, true);
		t.setTag(id);
		t.setGravity(Gravity.CENTER);
		t.setMinHeight(ui.px(Ui.TARGET));
		t.setPadding(ui.px(16), 0, ui.px(16), 0);
		Ui.tap(
			t,
			new Act() {
				void run() {
					choose(id);
				}
			}
		);
		LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(-2, -2);
		p.setMargins(0, ui.px(8), ui.px(8), ui.px(8));
		chips.addView(t, p);
	}

	private void choose(String id) {
		kind = id;
		fill("");
		seen();
	}

	/** Slides the chips until the one in use shows. */
	private void seen() {
		View on = chips.findViewWithTag(kind);
		((HorizontalScrollView) chips.getParent()).scrollTo(Math.max(0, on.getLeft() - ui.px(Ui.TARGET)), 0);
	}

	/** The tiles of the group in use, or the first ones of each; with a text, all those whose name holds it. */
	private void fill(String sought) {
		boolean every = kind.isEmpty() && sought.isEmpty();
		for (int i = 0; i < chips.getChildCount(); i++) {
			TextView t = (TextView) chips.getChildAt(i);
			boolean on = sought.isEmpty() && kind.equals(t.getTag());
			ui.press(t, on ? ui.hot : ui.soft, ui.px(Ui.TARGET / 2f));
			t.setTextColor(on ? ui.onHot : ui.ink);
			t.setSelected(on);
			boolean list = LIKED.equals(t.getTag()) || LAST.equals(t.getTag());
			t.setVisibility(on || !list || !kept(prefs, (String) t.getTag()).isEmpty() ? View.VISIBLE : View.GONE);
		}
		tiles.clear();
		if (every) group(LIKED, Shared.Texts.THEMES_LIKED, kept(prefs, LIKED), true);
		else if (sought.isEmpty() && kind.equals(LIKED)) group(LIKED, Shared.Texts.THEMES_LIKED, kept(prefs, LIKED), false);
		else if (sought.isEmpty() && kind.equals(LAST)) group(LAST, Shared.Texts.THEMES_LAST, kept(prefs, LAST), false);
		for (int g = 0; g < Shared.Themes.GROUPS_ID.length; g++) {
			String id = Shared.Themes.GROUPS_ID[g];
			if (!every && sought.isEmpty() && !kind.equals(id)) continue;
			List<Integer> found = new ArrayList<Integer>();
			for (int i = 0; i < Palette.READY.length; i++) if (
				Shared.Themes.READY_GROUP[i].equals(id) && Finder.plain(Palette.READY_NAMES[i]).contains(sought)
			) found.add(i);
			group(id, Shared.Themes.GROUPS_NAME[g], found, every);
		}
		if (tiles.getChildCount() == 0) tiles.addView(ui.text(Shared.Texts.THEMES_NOT_FOUND, 15, ui.dim, false));
	}

	/** @param first Whether only the first ones show. */
	private void group(String id, String name, List<Integer> found, boolean first) {
		if (found.isEmpty()) return;
		boolean cut = first && found.size() > across;
		title(id, name, cut ? found.size() : 0);
		lay(cut ? found.subList(0, across) : found);
	}

	/** The themes of one of the user's lists, those this version has. */
	static List<Integer> kept(SharedPreferences prefs, String list) {
		List<Integer> all = new ArrayList<Integer>();
		for (String id : prefs.getString(list, "").split(",")) {
			int i = Arrays.asList(Palette.READY).indexOf(id);
			if (i >= 0) all.add(i);
		}
		return all;
	}

	/**
	 * Puts a theme first in a list, or takes it out of it; what another version knew is skipped. The same cases judge it on
	 * iOS (theme_list_vectors.json).
	 */
	static String with(String list, String id, boolean in, int most, List<String> known) {
		List<String> all = new ArrayList<String>();
		if (in) all.add(id);
		for (String one : list.split(",")) if (all.size() < most && !one.equals(id) && known.contains(one)) all.add(one);
		return android.text.TextUtils.join(",", all);
	}

	private String with(String list, String id, boolean in, int most) {
		return with(prefs.getString(list, ""), id, in, most, Arrays.asList(Palette.READY));
	}

	/** @param more How many the group holds when only its first ones follow, else 0. */
	private void title(final String id, String name, int more) {
		LinearLayout line = new LinearLayout(ui.a);
		line.setGravity(Gravity.CENTER_VERTICAL);
		line.setMinimumHeight(ui.px(Ui.TARGET));
		TextView title = ui.text(name, 15, ui.ink, true);
		title.setPadding(ui.px(4), 0, ui.px(4), 0);
		if (android.os.Build.VERSION.SDK_INT >= 28) title.setAccessibilityHeading(true);
		line.addView(title, new LinearLayout.LayoutParams(0, -2, 1));
		if (more > 0) {
			TextView all = ui.text(Shared.Texts.THEMES_SEE_ALL.replace("{count}", "" + more), 15, ui.hot, true);
			all.setGravity(Gravity.CENTER);
			all.setMinHeight(ui.px(Ui.TARGET));
			all.setPadding(ui.px(12), 0, ui.px(12), 0);
			all.setContentDescription(name + " : " + all.getText());
			ui.press(all, 0, ui.px(14));
			Ui.tap(
				all,
				new Act() {
					void run() {
						choose(id);
					}
				}
			);
			line.addView(all);
		}
		tiles.addView(line);
	}

	/** Rows of tiles of one width, each row as high as the longest name in it asks for. */
	private void lay(List<Integer> found) {
		LinearLayout row = null;
		for (int i = 0; i < ((found.size() + across - 1) / across) * across; i++) {
			if (i % across == 0) tiles.addView((row = new LinearLayout(ui.a)));
			LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.MATCH_PARENT, 1);
			p.setMargins(ui.px(4), ui.px(4), ui.px(4), ui.px(4));
			row.addView(i < found.size() ? tile(found.get(i)) : new View(ui.a), p);
		}
	}

	private View tile(int i) {
		final String id = Palette.READY[i];
		boolean now = id.equals(Palette.theme(prefs));
		TextView tile = tiles.card(id, Palette.READY_NAMES[i], now);
		tile.setTextColor(ui.ink);
		Ui.tap(
			tile,
			new Act() {
				void run() {
					prefs
						.edit()
						.putString("theme", id)
						.remove("cHot")
						.putString(LAST, with(LAST, id, true, Shared.Tuning.THEMES_RECENT))
						.apply();
					worn.run();
				}
			}
		);
		FrameLayout both = new FrameLayout(ui.a);
		both.addView(tile, new FrameLayout.LayoutParams(-1, -1));
		both.addView(heart(id, Palette.READY_NAMES[i]), new FrameLayout.LayoutParams(-2, -2, Gravity.BOTTOM | Gravity.END));
		return both;
	}

	/** The heart beside a name: full, the theme is among those the user likes. */
	private View heart(final String id, final String name) {
		final FrameLayout h = new FrameLayout(ui.a);
		h.setMinimumWidth(ui.px(Ui.TARGET));
		h.setMinimumHeight(ui.px(Ui.TARGET));
		ui.press(h, 0, ui.px(Ui.TARGET / 2f));
		likes(h, id, name);
		Ui.tap(
			h,
			new Act() {
				void run() {
					prefs
						.edit()
						.putString(LIKED, with(LIKED, id, !h.isSelected(), Integer.MAX_VALUE))
						.apply();
					likes(h, id, name);
					chips
						.findViewWithTag(LIKED)
						.setVisibility(kind.equals(LIKED) || !kept(prefs, LIKED).isEmpty() ? View.VISIBLE : View.GONE);
				}
			}
		);
		return h;
	}

	private void likes(FrameLayout h, String id, String name) {
		boolean on = kept(prefs, LIKED).contains(Arrays.asList(Palette.READY).indexOf(id));
		h.setSelected(on);
		h.setContentDescription((on ? Shared.Texts.THEMES_UNLIKE : Shared.Texts.THEMES_LIKE).replace("{theme}", name));
		h.removeAllViews();
		Ui.Picture heart = new Ui.Picture(ui.a, Icons.HEART, on ? ui.hot : ui.dim, ui.px(20));
		heart.full = on;
		h.addView(heart, new FrameLayout.LayoutParams(-2, -2, Gravity.CENTER));
	}

	/** The theme worn while Android is dark. */
	void night() {
		int own = Palette.themes();
		List<String> ids = new ArrayList<String>(),
			names = new ArrayList<String>();
		ids.add("");
		names.add(Shared.Texts.THEMES_NIGHT_SAME);
		for (int i = 0; i < own; i++) {
			ids.add(Palette.THEMES[i]);
			names.add(Palette.THEME_NAMES[i]);
		}
		ids.addAll(Arrays.asList(Palette.READY));
		names.addAll(Arrays.asList(Palette.READY_NAMES));
		ui.choice(
			Shared.Texts.THEMES_NIGHT,
			Shared.Texts.THEMES_NIGHT_HINT,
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
					board().setPrimaryClip(ClipData.newPlainText(Shared.Texts.THEMES_CLIP, text()));
					ui.say(Shared.Texts.THEMES_COPIED);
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
		CharSequence s = c == null ? null : c.getItemAt(0).coerceToText(ui.a);
		return s == null ? "" : s.toString();
	}
}
