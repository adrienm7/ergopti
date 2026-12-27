package keyboard;

import android.content.Context;
import android.content.SharedPreferences;
import android.text.InputType;
import android.view.Gravity;
import android.view.View;
import android.widget.AdapterView;
import android.widget.EditText;
import android.widget.HorizontalScrollView;
import android.widget.LinearLayout;
import android.widget.ListView;
import android.widget.TextView;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.List;

/** The list of layouts, with a search, a language and an order. The keyboard and the settings show the same one. */
final class Chooser extends LinearLayout {

	interface Host {
		void chosen(String id);

		/** Where the keyboard cannot type in its own list, the search opens elsewhere; null where it can. */
		Runnable search();
	}

	static final String[] FILTERS = { "Toutes", "Françaises", "Anglaises", "Écrivent les deux" };
	private static final String[] FILTER_LANGUAGES = { "", "fr", "en", "" };
	private static final int BOTH = 3;
	private static final String[] ORDERS = { "Récentes", "Nom" };
	private static final String FILTER = "pickFilter",
		ORDER = "pickOrder";

	private final Host host;
	private final int ink, strong, plain, chip;
	private final float dp;
	private final SharedPreferences prefs;
	private final List<Store.Item> all,
		shown = new ArrayList<Store.Item>();
	private final Rows rows;
	private final TextView count;
	private final LinearLayout filters = new LinearLayout(getContext()),
		orders = new LinearLayout(getContext());
	private final ListView list;
	private String words = "";

	Chooser(Context c, Host host, int back, int chip, int ink, int strong) {
		super(c);
		this.host = host;
		this.ink = ink;
		this.strong = strong;
		this.chip = chip;
		plain = back;
		dp = getResources().getDisplayMetrics().density;
		prefs = Store.prefs(c);
		all = Store.items(c);
		setOrientation(VERTICAL);
		setBackgroundColor(back);
		setClickable(true);
		LinearLayout top = new LinearLayout(c);
		top.setGravity(Gravity.CENTER_VERTICAL);
		top.setPadding(px(12), px(6), px(12), 0);
		top.addView(search(), new LayoutParams(0, px(Ui.TARGET), 1));
		count = text("", 13);
		count.setPadding(px(10), 0, 0, 0);
		top.addView(count);
		addView(top);
		addView(strip(filters));
		addView(strip(orders));
		list = new ListView(c);
		list.setFastScrollEnabled(true);
		list.setDivider(null);
		rows = new Rows(c, shown, prefs.getString("layout", Store.LAYOUT), ink, strong);
		list.setAdapter(rows);
		list.setOnItemClickListener(
			new AdapterView.OnItemClickListener() {
				public void onItemClick(AdapterView<?> a, View v, int i, long id) {
					Chooser.this.host.chosen(shown.get(i).id);
				}
			}
		);
		addView(list, new LayoutParams(-1, 0, 1));
		fill();
	}

	private int px(float v) {
		return Math.round(v * dp);
	}

	private TextView text(String s, float size) {
		TextView t = new TextView(getContext());
		t.setText(s);
		t.setTextSize(size);
		t.setTextColor(ink);
		return t;
	}

	private View search() {
		final Runnable elsewhere = host.search();
		String hint = "Chercher un nom, une langue";
		if (elsewhere != null) {
			TextView t = text(hint, 16);
			t.setGravity(Gravity.CENTER_VERTICAL);
			t.setPadding(px(14), 0, px(14), 0);
			t.setBackground(Ui.shape(chip, px(12)));
			Ui.tap(
				t,
				new Act() {
					void run() {
						elsewhere.run();
					}
				}
			);
			return t;
		}
		EditText t = new EditText(getContext());
		t.setHint(hint);
		t.setTextSize(16);
		t.setTextColor(ink);
		t.setHintTextColor(ink);
		t.setSingleLine();
		t.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS);
		t.setPadding(px(14), 0, px(14), 0);
		t.setBackground(Ui.shape(chip, px(12)));
		t.addTextChangedListener(
			new Dialogues.Typed() {
				void typed(String s) {
					words = Words.fold(s.trim());
					fill();
				}
			}
		);
		return t;
	}

	private View strip(LinearLayout inside) {
		HorizontalScrollView h = new HorizontalScrollView(getContext());
		h.setHorizontalScrollBarEnabled(false);
		inside.setPadding(px(8), px(4), px(8), 0);
		h.addView(inside);
		return h;
	}

	/** One choice of a strip; the current one takes the accent. */
	private void chip(LinearLayout to, String name, final String key, final int i, String said) {
		boolean on = prefs.getInt(key, 0) == i;
		TextView t = text(name, 14);
		t.setGravity(Gravity.CENTER);
		t.setMinHeight(px(Ui.TARGET));
		t.setMinWidth(px(Ui.TARGET));
		t.setPadding(px(14), 0, px(14), 0);
		t.setBackground(Ui.shape(on ? strong : chip, px(19)));
		t.setTextColor(on ? Palette.readable(plain, strong, Palette.SIGN) : ink);
		t.setSelected(on);
		t.setContentDescription(said + name);
		LayoutParams p = new LayoutParams(-2, -2);
		p.setMargins(px(4), 0, px(4), 0);
		to.addView(t, p);
		Ui.tap(
			t,
			new Act() {
				void run() {
					prefs.edit().putInt(key, i).apply();
					fill();
					list.setSelection(0);
				}
			}
		);
	}

	/** Makes the strips and the list again from the choices. */
	private void fill() {
		filters.removeAllViews();
		orders.removeAllViews();
		for (int i = 0; i < FILTERS.length; i++) chip(filters, FILTERS[i], FILTER, i, "Afficher : ");
		for (int i = 0; i < ORDERS.length + Scores.NAMES.length; i++) chip(
			orders,
			i < ORDERS.length ? ORDERS[i] : Scores.NAMES[i - ORDERS.length],
			ORDER,
			i,
			"Trier : "
		);
		final int filter = Math.min(prefs.getInt(FILTER, 0), BOTH),
			order = prefs.getInt(ORDER, 0);
		final String language = FILTER_LANGUAGES[filter];
		final Scores scores = Scores.of(getContext());
		shown.clear();
		for (Store.Item t : all) {
			if (!language.isEmpty() && !t.lang.equals(language)) continue;
			if (filter == BOTH && !(scores.writes(t.id, "fr") && scores.writes(t.id, "en"))) continue;
			if (!Words.fold(t.name + " " + t.source + " " + Rows.language(t.lang)).contains(words)) continue;
			t.note = order < ORDERS.length ? "" : scores.shown(t.id, language, order - ORDERS.length);
			shown.add(t);
		}
		// Store.items gives the last used first; the sort is stable, so equals keep that order.
		if (order > 0) Collections.sort(
			shown,
			new Comparator<Store.Item>() {
				public int compare(Store.Item a, Store.Item b) {
					return order < ORDERS.length
						? a.name.compareToIgnoreCase(b.name)
						: scores.compare(a.id, b.id, language, order - ORDERS.length);
				}
			}
		);
		count.setText(String.valueOf(shown.size()));
		rows.notifyDataSetChanged();
	}

	/** The layouts now listed, in order. */
	List<Store.Item> listed() {
		return shown;
	}
}
