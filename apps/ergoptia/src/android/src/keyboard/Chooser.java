package keyboard;

import android.content.Context;
import android.content.SharedPreferences;
import android.text.InputType;
import android.view.Gravity;
import android.view.View;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.ListView;
import android.widget.TextView;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.List;

/**
 * The list of layouts: one line to search, filter and sort, then as many layouts as fit. Over the keys it is higher than
 * they are, and has no bar below; the settings show the same one in a window.
 */
final class Chooser extends Page {

	interface Host extends Page.Host {
		void chosen(String id);
	}

	static final String[] FILTERS = { "Toutes", "Françaises", "Anglaises", "Les deux", "Grandes touches" };
	private static final String[] FILTER_HELP = {
		"",
		"Pensées pour le français",
		"Pensées pour l’anglais",
		"Écrivent tous les signes du français et de l’anglais",
		"Peu de touches, bien plus grandes, et d’autres façons d’écrire",
	};
	private static final String[] FILTER_LANGUAGES = { "", "fr", "en", "", "" };
	private static final int BOTH = 3,
		BIG = 4;
	static final String[] ORDERS = { "Récentes", "Nom" };
	private static final String[] ORDER_HELP = { "La dernière utilisée d’abord", "De A à Z" };
	private static final String FILTER = "pickFilter",
		ORDER = "pickOrder";
	/** The share of the screen the list may take over an application, and the results always seen above the keys. */
	private static final float TALL = .7f;
	private static final int FOUND = 3;
	/** The widest the lines get, in dp: a longer one loses the eye between a name and its mark. */
	private static final int READ = Shared.Tuning.LISTS_WIDTH;

	private final Host host;
	private final boolean inside;
	private final SharedPreferences prefs;
	private final List<Store.Item> all,
		shown = new ArrayList<Store.Item>();
	private final Rows rows;
	private final TextView count, state, empty;
	private final Picture filter, sort;
	private final LinearLayout active;
	private final ListView list;
	private final FrameLayout body;
	private PageInput search;
	private Field field;
	private Picture clear;
	private String words = "";

	/** @param inside Over the keys, which then write in the search; or in the settings, where another keyboard may. */
	Chooser(Context c, final Host host, Palette colors, int width, boolean inside) {
		super(c, colors, width);
		this.host = host;
		this.inside = inside;
		prefs = Store.prefs(c);
		all = Store.items(c);
		LinearLayout top = row();
		addView(top, new LayoutParams(-1, (int) (TOUCH * dp)));
		if (inside) top.addView(
			picture(
				Icons.LEFT,
				"Retour aux lettres",
				new OnClickListener() {
					public void onClick(View v) {
						host.close();
					}
				}
			)
		);
		count = new TextView(c);
		count.setTextSize(14);
		count.setGravity(Gravity.CENTER);
		count.setTextColor(Palette.readable(colors.dim, colors.key, Palette.TEXT));
		count.setAccessibilityLiveRegion(ACCESSIBILITY_LIVE_REGION_POLITE);
		FrameLayout asked = inside ? field() : written();
		FrameLayout.LayoutParams end = new FrameLayout.LayoutParams(-2, -1, Gravity.END);
		end.setMarginEnd(gap);
		asked.addView(count, end);
		top.addView(asked);
		filter = picture(
			Icons.FILTER,
			"Filtrer",
			new OnClickListener() {
				public void onClick(View v) {
					pick(filter, FILTER, FILTERS, FILTER_HELP, null, null);
				}
			}
		);
		sort = picture(
			Icons.SORT,
			"Trier",
			new OnClickListener() {
				public void onClick(View v) {
					pick(sort, ORDER, ORDERS, ORDER_HELP, Scores.NAMES, Scores.HELP);
				}
			}
		);
		top.addView(filter);
		top.addView(sort);
		active = row();
		state = new TextView(c);
		state.setTextSize(15);
		state.setTextColor(colors.contrastOnBack());
		active.addView(state, new LayoutParams(0, -2, 1));
		active.addView(
			picture(
				Icons.CROSS,
				"Tout afficher, les récentes d’abord",
				new OnClickListener() {
					public void onClick(View v) {
						prefs.edit().putInt(FILTER, 0).putInt(ORDER, 0).apply();
						again();
					}
				}
			)
		);
		addView(active, new LayoutParams(-1, (int) (TOUCH * dp)));
		body = new FrameLayout(c);
		addView(body, new LayoutParams(-1, 0, 1));
		final int read = (int) (READ * dp);
		list = new ListView(c) {
			@Override
			protected void onMeasure(int wide, int high) {
				int side = Math.max(0, (MeasureSpec.getSize(wide) - read) / 2);
				if (getPaddingLeft() != side) setPadding(side, 0, side, 0);
				super.onMeasure(wide, high);
			}
		};
		// The bar that scrolls fast stays at the edge of the screen, under the thumb.
		list.setScrollBarStyle(SCROLLBARS_OUTSIDE_OVERLAY);
		list.setFastScrollEnabled(true);
		list.setDivider(null);
		list.setSelector(new android.graphics.drawable.ColorDrawable(0));
		list.setItemsCanFocus(true);
		rows = new Rows(
			c,
			prefs.getString("layout", Shared.Defaults.LAYOUT),
			colors,
			gap,
			new Rows.Host() {
				public void chosen(Store.Item t) {
					host.chosen(t.id);
				}

				public void told(Store.Item t, View near) {
					tell(t, near);
				}
			}
		);
		list.setAdapter(rows);
		body.addView(list, new FrameLayout.LayoutParams(-1, -1));
		empty = new TextView(c);
		empty.setTextSize(16);
		empty.setGravity(Gravity.CENTER);
		empty.setTextColor(colors.contrastOnBack());
		String none = "Aucune disposition ne correspond.";
		empty.setText(none);
		body.addView(empty, new FrameLayout.LayoutParams(-1, -1));
		fill();
	}

	private static final String HINT = "Nom, langue";

	/** The search the keys below write in. */
	private FrameLayout field() {
		search = new PageInput(
			this,
			new Runnable() {
				public void run() {
					field.show();
					typed(search.toString());
				}
			}
		);
		field = new Field(search, HINT, Icons.SEARCH);
		Ui.tap(
			field,
			new OnClickListener() {
				public void onClick(View v) {
					write(true);
				}
			}
		);
		clear = new Picture(Icons.CROSS, Shared.Texts.KEYBOARD_CLOSE_SEARCH, colors.key);
		Ui.tap(
			clear,
			new OnClickListener() {
				public void onClick(View v) {
					search.set("");
					write(false);
				}
			}
		);
		return around(field, clear);
	}

	/** The search of the settings, which is a field like another. */
	private FrameLayout written() {
		EditText t = new EditText(getContext());
		int ink = Palette.readable(colors.ink, colors.key, Palette.TEXT);
		t.setHint(HINT);
		t.setTextSize(16);
		t.setTextColor(ink);
		t.setHintTextColor(Palette.readable(colors.dim, colors.key, Palette.TEXT));
		t.setSingleLine();
		t.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS);
		t.setPadding(gap, 0, (int) (TOUCH * dp), 0);
		t.setBackground(colors.edged(colors.key, round, dp));
		t.addTextChangedListener(
			new Dialogues.Typed() {
				void typed(String s) {
					Chooser.this.typed(s);
				}
			}
		);
		FrameLayout f = new FrameLayout(getContext());
		f.setLayoutParams(new LayoutParams(0, (int) (TOUCH * dp), 1));
		f.addView(t, new FrameLayout.LayoutParams(-1, -1));
		return f;
	}

	private void typed(String s) {
		words = Words.fold(s.trim());
		again();
	}

	private void write(boolean on) {
		clear.setVisibility(on ? VISIBLE : GONE);
		((FrameLayout.LayoutParams) count.getLayoutParams()).setMarginEnd(on ? (int) (TOUCH * dp) + gap : gap);
		field.live(on);
		host.typing(on ? search : null);
		fill();
	}

	@Override
	int height() {
		return gap + line(TOUCH) + line(FOUND * Rows.HIGH);
	}

	@Override
	int full(int keys) {
		return Math.max(keys, Math.round(TALL * getResources().getDisplayMetrics().heightPixels));
	}

	/** Chooses the first layout found. */
	@Override
	void entered() {
		if (!shown.isEmpty()) host.chosen(shown.get(0).id);
	}

	/** What a menu offers, each with what it means; those under a title come from the analysis. */
	private void pick(View near, final String key, String[] names, String[] help, String[] more, String[] moreHelp) {
		ClipMenu m = new ClipMenu(getContext(), colors, near);
		int now = prefs.getInt(key, 0);
		for (int i = 0; i < names.length; i++) m.line(names[i], help[i], i == now, picked(key, i));
		if (more != null) {
			m.title("Selon l’analyse");
			for (int i = 0; i < more.length; i++) m.line(
				more[i],
				moreHelp[i],
				names.length + i == now,
				picked(key, names.length + i)
			);
		}
		m.over(this, body);
	}

	private Runnable picked(final String key, final int i) {
		return new Runnable() {
			public void run() {
				prefs.edit().putInt(key, i).apply();
				again();
			}
		};
	}

	/** All that is known of a layout. */
	private void tell(Store.Item t, View near) {
		ClipMenu m = new ClipMenu(getContext(), colors, near);
		m.title(t.name);
		m.said("Langue : " + Rows.language(t.lang));
		m.said("Source : " + t.source);
		Scores scores = Scores.of(getContext());
		for (int i = 0; i < Scores.NAMES.length; i++) m.said(Scores.NAMES[i] + " : " + scores.figure(t.id, t.lang, i));
		m.over(this, body);
	}

	private void again() {
		fill();
		list.setSelection(0);
	}

	/** Makes the list again from the choices, and says which ones are not the usual ones. */
	private void fill() {
		final int filtered = Math.min(prefs.getInt(FILTER, 0), BIG),
			order = prefs.getInt(ORDER, 0);
		final String language = FILTER_LANGUAGES[filtered];
		final Scores scores = Scores.of(getContext());
		shown.clear();
		for (Store.Item t : all) {
			if (!language.isEmpty() && !t.lang.equals(language)) continue;
			if (filtered == BOTH && !(scores.writes(t.id, "fr") && scores.writes(t.id, "en"))) continue;
			if (filtered == BIG && !Rows.isBig(t)) continue;
			if (!Words.fold(t.name + " " + t.source + " " + Rows.language(t.lang)).contains(words)) continue;
			t.note = order < ORDERS.length ? "" : scores.figure(t.id, language, order - ORDERS.length);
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
		// What is typed is a name first: a layout found by its source or its language comes after those it names.
		if (!words.isEmpty()) Collections.sort(
			shown,
			new Comparator<Store.Item>() {
				public int compare(Store.Item a, Store.Item b) {
					return Boolean.compare(!Words.fold(a.name).contains(words), !Words.fold(b.name).contains(words));
				}
			}
		);
		// The results of a search, and what a sort puts in order, are one list.
		List<Groups.Group> groups =
			order > 0 || !words.isEmpty()
				? Groups.whole(shown)
				: Groups.of(
						shown,
						prefs.getString("layout", Shared.Defaults.LAYOUT),
						Store.recent(getContext()),
						java.util.Locale.getDefault().getLanguage()
					);
		shown.clear();
		for (Groups.Group g : groups) shown.addAll(g.items);
		count.setText(String.valueOf(shown.size()));
		count.setContentDescription(shown.size() + (shown.size() > 1 ? " dispositions" : " disposition"));
		String by = order < ORDERS.length ? ORDERS[order] : Scores.NAMES[order - ORDERS.length];
		filter.setSelected(filtered > 0);
		filter.setContentDescription("Filtrer : " + FILTERS[filtered]);
		// Without a search it would only hide a part of what the search takes.
		count.setVisibility(words.isEmpty() ? GONE : VISIBLE);
		sort.setSelected(order > 0);
		sort.setContentDescription("Trier : " + by);
		String said =
			(filtered > 0 ? FILTERS[filtered] + " (" + shown.size() + ")" : "") +
			(filtered > 0 && order > 0 ? " · " : "") +
			(order > 0 ? "Tri : " + by.toLowerCase(java.util.Locale.FRENCH) : "");
		state.setText(said);
		// Above the keys every line is a result; the two buttons still tell that something is chosen.
		boolean writes = clear != null && clear.getVisibility() == VISIBLE;
		active.setVisibility((filtered > 0 || order > 0) && !writes ? VISIBLE : GONE);
		empty.setVisibility(shown.isEmpty() ? VISIBLE : GONE);
		rows.show(groups);
	}

	/** The layouts now listed, in order. */
	List<Store.Item> listed() {
		return shown;
	}
}
