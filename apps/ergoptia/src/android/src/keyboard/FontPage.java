package keyboard;

import android.app.AlertDialog;
import android.content.DialogInterface;
import android.graphics.Typeface;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.AdapterView;
import android.widget.BaseAdapter;
import android.widget.LinearLayout;
import android.widget.ListView;
import android.widget.TextView;
import java.io.IOException;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;

/** The choice of the font of the keys: each is seen on a few keys, with what it is for and who drew it. */
final class FontPage {

	/** One line of the list. */
	private static final class Line {

		final String id, name, help;

		Line(String id, String name, String help) {
			this.id = id;
			this.name = name;
			this.help = help;
		}
	}

	private final Ui ui;
	private final Act browse, again;
	private final String[] ids, names;
	private final Palette look;

	/**
	 * @param ids The choices of the shared settings, with their names.
	 * @param browse Opens a font file.
	 * @param again Draws the page again.
	 */
	FontPage(Ui ui, String name, String help, String[] ids, String[] names, Act browse, Act again) {
		this.ui = ui;
		this.ids = ids;
		this.names = names;
		this.browse = browse;
		this.again = again;
		look = Palette.of(ui.a);
		ui.link(
			name,
			help,
			Fonts.called(ui.a, chosen(), ids, names),
			names,
			new Act() {
				void run() {
					choose();
				}
			}
		);
	}

	private String chosen() {
		return ui.prefs.getString(Fonts.FONT, Shared.Defaults.FONT);
	}

	private void choose() {
		List<Line> l = new ArrayList<Line>();
		List<Fonts.Carried> carried = Fonts.carried(ui.a);
		for (int i = 0; i < ids.length; i++) {
			String help = "";
			for (Fonts.Carried f : carried) if (f.id.equals(ids[i])) help = f.help + "\n" + f.credit;
			l.add(new Line(ids[i], names[i], help));
		}
		final Map<String, String> phone = Fonts.phone();
		AlertDialog.Builder d = new AlertDialog.Builder(ui.a)
			.setTitle(Shared.Texts.FONTS_TITLE)
			.setNegativeButton("Fermer", null)
			.setNeutralButton(
				Shared.Texts.FONTS_BROWSE,
				new DialogInterface.OnClickListener() {
					public void onClick(DialogInterface x, int i) {
						browse.run();
					}
				}
			);
		if (!phone.isEmpty()) d.setPositiveButton(
			Shared.Texts.FONTS_PHONE,
			new DialogInterface.OnClickListener() {
				public void onClick(DialogInterface x, int i) {
					List<Line> l = new ArrayList<Line>();
					for (Map.Entry<String, String> f : phone.entrySet()) l.add(new Line(f.getValue(), f.getKey(), ""));
					list(new AlertDialog.Builder(ui.a).setTitle(Shared.Texts.FONTS_PHONE).setNegativeButton("Fermer", null), l);
				}
			}
		);
		list(d, l);
	}

	/** Shows these fonts; only those in sight are opened. */
	private void list(AlertDialog.Builder d, final List<Line> lines) {
		ListView all = new ListView(ui.a);
		all.setDivider(null);
		all.setAdapter(
			new BaseAdapter() {
				public int getCount() {
					return lines.size();
				}

				public Line getItem(int i) {
					return lines.get(i);
				}

				public long getItemId(int i) {
					return i;
				}

				public View getView(int i, View old, ViewGroup in) {
					return line(lines.get(i));
				}
			}
		);
		d.setView(all);
		final AlertDialog shown = d.create();
		all.setOnItemClickListener(
			new AdapterView.OnItemClickListener() {
				public void onItemClick(AdapterView<?> p, View v, int i, long id) {
					shown.dismiss();
					ui.prefs.edit().putString(Fonts.FONT, lines.get(i).id).apply();
					again.run();
				}
			}
		);
		shown.show();
		for (int i = 0; i < lines.size(); i++) if (lines.get(i).id.equals(chosen())) all.setSelection(i);
	}

	private View line(Line f) {
		boolean on = f.id.equals(chosen());
		LinearLayout l = new LinearLayout(ui.a);
		l.setOrientation(LinearLayout.VERTICAL);
		l.setGravity(Gravity.CENTER_VERTICAL);
		l.setMinimumHeight(ui.px(Page.TOUCH));
		l.setPadding(ui.px(20), ui.px(10), ui.px(20), ui.px(10));
		l.addView(ui.text((on ? "✓ " : "") + f.name, 16, ui.ink, true));
		l.addView(keys(Fonts.family(ui.a, f.id)));
		if (!f.help.isEmpty()) l.addView(ui.text(f.help, 13.5f, ui.dim, false));
		l.setSelected(on);
		l.setContentDescription(
			f.name +
				(on ? ", " + Shared.Texts.FONTS_CHOSEN : "") +
				(f.help.isEmpty() ? "" : ", " + f.help.replace("\n", ", "))
		);
		return l;
	}

	/** A few keys of the theme in use, written with this font. */
	private View keys(Typeface face) {
		LinearLayout l = new LinearLayout(ui.a);
		// Keys stand on one line, whatever the font their letter comes from.
		l.setBaselineAligned(false);
		l.setPadding(0, ui.px(4), 0, ui.px(4));
		l.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS);
		for (String s : Shared.Texts.FONTS_SHOWN) {
			TextView t = ui.text(s, 0, look.ink, false);
			// A drawing of a key, whose letter fills it whatever the size of the texts.
			t.setTextSize(android.util.TypedValue.COMPLEX_UNIT_DIP, Shared.Tuning.FONTS_TEXT);
			t.setTypeface(face, ui.prefs.getBoolean("heavy", Shared.Defaults.HEAVY) ? Typeface.BOLD : Typeface.NORMAL);
			t.setTag(PageFont.OWN);
			t.setGravity(Gravity.CENTER);
			t.setBackground(Ui.shape(look.key, ui.px(Shared.Tuning.FONTS_ROUND)));
			LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(
				ui.px(Shared.Tuning.FONTS_WIDE),
				ui.px(Shared.Tuning.FONTS_HIGH)
			);
			p.rightMargin = ui.px(Shared.Tuning.FONTS_GAP);
			l.addView(t, p);
		}
		return l;
	}

	/** Reads the font file that the user chose. */
	static void chosen(Reglages a, android.net.Uri file) throws IOException {
		java.io.InputStream in = a.open(file);
		try {
			Fonts.keep(a, in);
		} finally {
			in.close();
		}
	}
}
