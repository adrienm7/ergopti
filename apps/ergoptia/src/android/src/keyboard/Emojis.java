package keyboard;

import android.content.Context;
import android.view.Gravity;
import android.view.View;
import android.widget.AbsListView;
import android.widget.FrameLayout;
import android.widget.HorizontalScrollView;
import android.widget.LinearLayout;
import android.widget.ListView;
import android.widget.TextView;
import java.util.ArrayList;
import java.util.List;

/**
 * The page of emojis: the most used ones, then every group of Unicode in one list. The search takes the place of the
 * bar of the keyboard, whose keys stay below to type in it.
 */
final class Emojis extends Page implements EmojiTones.Host {

	interface Host extends Page.Host {
		/** Writes an emoji in the application. */
		void emoji(String e);
		/** Erases in the application, even while a search is open. */
		void erase();
	}

	/** How each group of Unicode is drawn here, in its order. */
	private static final String[] ICONS = {
		Icons.EMOJI,
		Icons.PERSON,
		Icons.LEAF,
		Icons.CUP,
		Icons.CAR,
		Icons.BALL,
		Icons.BULB,
		Icons.HEART,
		Icons.FLAG,
	};
	/** The groups of Unicode: their name there, how they are called here, and their icon. */
	private static final String[][] GROUPS = groups();

	private static String[][] groups() {
		String[][] l = new String[ICONS.length][];
		for (int i = 0; i < l.length; i++) l[i] = new String[] {
			Shared.Emoji.GROUPS_ID[i],
			Shared.Emoji.GROUPS_NAME[i],
			ICONS[i],
		};
		return l;
	}

	private static final String MOST = "Les plus utilisés";
	/** Rows of the most used emojis, and of the results above the keys. */
	private static final int MOST_ROWS = 3,
		FOUND_ROWS = 2;
	private static final int REPEAT_MS = 60;

	private final Host host;
	private final Emoji.Catalog catalog;
	private final EmojiUses uses;
	private final boolean counts;
	private final EmojiRows rows;
	private final List<Emoji> most;
	private final FrameLayout body;
	private final ListView list;
	private final TextView sticky, empty;
	private final Field field;
	private final Picture clear;
	private final HorizontalScrollView bar;
	private final LinearLayout tabs;
	private final PageInput search;
	private List<Emoji> found = new ArrayList<Emoji>();
	private boolean searching;
	private int current = -1;

	/** `counts` is false where the application asks to learn nothing. */
	Emojis(Context c, final Host host, Palette colors, int width, boolean counts) {
		super(c, colors, width);
		this.host = host;
		EmojiStyle.open(c);
		this.counts = counts;
		catalog = Emoji.catalog(c);
		uses = new EmojiUses(Store.prefs(c));
		rows = new EmojiRows(
			c,
			colors,
			uses,
			width - 2 * gap,
			new OnClickListener() {
				public void onClick(View v) {
					write(((EmojiRows.Cell) v).emoji);
				}
			},
			new OnLongClickListener() {
				public boolean onLongClick(View v) {
					return tones(v);
				}
			}
		);
		most = uses.most(catalog, MOST_ROWS * rows.columns);
		search = new PageInput(
			this,
			new Runnable() {
				public void run() {
					fill();
				}
			}
		);

		LinearLayout top = row();
		addView(top, new LayoutParams(-1, (int) (TOUCH * dp)));
		top.addView(letters(host));
		field = new Field(search, "Rechercher un emoji", Icons.SEARCH);
		Ui.tap(
			field,
			new OnClickListener() {
				public void onClick(View v) {
					search();
				}
			}
		);
		clear = new Picture(Icons.CROSS, Shared.Texts.KEYBOARD_CLOSE_SEARCH, colors.key);
		Ui.tap(
			clear,
			new OnClickListener() {
				public void onClick(View v) {
					browse();
				}
			}
		);
		top.addView(around(field, clear));
		Picture erase = picture(
			Icons.BACK,
			"Effacer dans le texte",
			new OnClickListener() {
				public void onClick(View v) {
					host.erase();
				}
			}
		);
		erase.setOnLongClickListener(
			new OnLongClickListener() {
				public boolean onLongClick(final View v) {
					new Runnable() {
						public void run() {
							if (!v.isPressed() || !v.isAttachedToWindow()) return;
							host.erase();
							v.postDelayed(this, REPEAT_MS);
						}
					}.run();
					return true;
				}
			}
		);
		top.addView(erase);

		body = new FrameLayout(c);
		addView(body, new LayoutParams(-1, 0, 1));
		list = new ListView(c);
		list.setAdapter(rows);
		list.setDivider(null);
		list.setSelector(new android.graphics.drawable.ColorDrawable(0));
		list.setItemsCanFocus(true);
		body.addView(list, new FrameLayout.LayoutParams(-1, -1));
		sticky = rows.heading();
		sticky.setImportantForAccessibility(IMPORTANT_FOR_ACCESSIBILITY_NO); // The list says it already.
		body.addView(sticky, new FrameLayout.LayoutParams(-1, -2));
		empty = rows.heading();
		empty.setGravity(Gravity.CENTER);
		empty.setTextSize(16);
		empty.setAccessibilityLiveRegion(ACCESSIBILITY_LIVE_REGION_POLITE);
		body.addView(empty, new FrameLayout.LayoutParams(-1, -1));
		bar = new HorizontalScrollView(c);
		bar.setHorizontalScrollBarEnabled(false);
		addView(bar, new LayoutParams(-1, (int) (TOUCH * dp)));
		tabs = new LinearLayout(c);
		bar.addView(tabs);
		tab(MOST, Icons.CLOCK, width - 2 * gap);
		for (String[] g : GROUPS) tab(g[1], g[2], width - 2 * gap);
		list.setOnScrollListener(
			new AbsListView.OnScrollListener() {
				@Override
				public void onScrollStateChanged(AbsListView l, int state) {}

				@Override
				public void onScroll(AbsListView l, int first, int visible, int total) {
					scrolled(first);
				}
			}
		);
		// A tab moves the list without a word to the listener above: only the layout that follows tells.
		list.addOnLayoutChangeListener(
			new OnLayoutChangeListener() {
				public void onLayoutChange(View v, int l, int t, int r, int b, int ol, int ot, int or, int ob) {
					scrolled(list.getFirstVisiblePosition());
				}
			}
		);
		if (catalog.groups.size() != GROUPS.length) throw new IllegalStateException(catalog.groups.size() + " groups");
		fill();
	}

	private void tab(String title, String icon, int width) {
		Picture t = new Picture(icon, title, colors.back);
		t.tab = true;
		final int section = tabs.getChildCount();
		Ui.tap(
			t,
			new OnClickListener() {
				public void onClick(View v) {
					list.setSelection(rows.start(section));
				}
			}
		);
		// When they do not all fit, half a tab at the edge shows that there are others.
		float fit = Math.min(GROUPS.length + 1, (int) (width / (TOUCH * dp)));
		if (fit <= GROUPS.length) fit -= .5f;
		tabs.addView(t, new LayoutParams((int) (width / fit), -1));
	}

	@Override
	int height() {
		return gap + line(TOUCH) + line(FOUND_ROWS * EmojiRows.CELL);
	}

	/** Whether this page has a tab for each group of a list, in its order. */
	static boolean takes(Emoji.Catalog l) {
		if (l.groups.size() != GROUPS.length) return false;
		for (int i = 0; i < GROUPS.length; i++) if (!l.groups.get(i).name.equals(GROUPS[i][0])) return false;
		return true;
	}

	private void search() {
		if (searching) return;
		Emoji.searchable(getContext());
		searching = true;
		clear.setVisibility(VISIBLE);
		bar.setVisibility(GONE);
		host.typing(search);
		field.live(true);
		fill();
	}

	/** The font of the emojis changed. */
	void restyled() {
		rows.notifyDataSetChanged();
	}

	private void browse() {
		searching = false;
		clear.setVisibility(GONE);
		bar.setVisibility(VISIBLE);
		field.live(false);
		search.set("");
		host.typing(null);
	}

	/** The list again: what the search finds, or everything. */
	private void fill() {
		String typed = search.toString();
		field.show();
		rows.clear();
		boolean asked = Emoji.split(typed).length > 0;
		if (searching) {
			found = asked ? catalog.find(typed, uses) : most;
			rows.add(null, found);
		} else {
			rows.add(MOST, most);
			for (int i = 0; i < GROUPS.length; i++) {
				Emoji.Group g = catalog.groups.get(i);
				rows.add(GROUPS[i][1], g.emojis);
			}
		}
		sticky.setVisibility(searching ? GONE : VISIBLE);
		boolean none = searching && found.isEmpty();
		empty.setVisibility(none ? VISIBLE : GONE);
		if (none) {
			// Without their names nothing can be found, whatever is typed.
			String coming = LanguageFiles.status(getContext(), "emoji-names", FileCatalog.ALL);
			empty.setText(
				coming.isEmpty()
					? "Aucun emoji pour « " + typed.trim() + " »"
					: Shared.FreshWords.EMOJIS.replace("{status}", coming)
			);
		}
		rows.notifyDataSetChanged();
		list.setSelection(0);
		scrolled(0);
	}

	/** The title of the group in sight stays at the top, until the next one pushes it away. */
	private void scrolled(int first) {
		if (searching) return;
		int section = rows.section(first);
		sticky.setText(rows.title(first));
		View next = list.getChildAt(1);
		boolean pushed = next != null && first + 1 < rows.getCount() && rows.getItemViewType(first + 1) == 0;
		sticky.setTranslationY(pushed ? Math.min(0, next.getTop() - sticky.getHeight()) : 0);
		if (section == current) return;
		current = section;
		for (int i = 0; i < tabs.getChildCount(); i++) tabs.getChildAt(i).setSelected(i == section);
		View t = tabs.getChildAt(section);
		int x = t.getLeft() - (bar.getWidth() - t.getWidth()) / 2;
		if (android.animation.ValueAnimator.areAnimatorsEnabled()) bar.smoothScrollTo(x, 0);
		else bar.scrollTo(x, 0); // Who turned the animations of Android off sees nothing glide.
	}

	/** Writes the first emoji found. */
	@Override
	void entered() {
		if (!found.isEmpty()) write(found.get(0));
	}

	private void write(Emoji e) {
		if (counts) uses.use(e.text);
		host.emoji(uses.written(e));
	}

	private boolean tones(View cell) {
		Emoji e = ((EmojiRows.Cell) cell).emoji;
		List<String> l = catalog.tones(e);
		if (l.isEmpty()) return false;
		new EmojiTones(getContext(), colors, e, l, cell, this).over(this, body);
		return true;
	}

	@Override
	public void tone(Emoji e, String written) {
		uses.choose(e, written);
		rows.notifyDataSetChanged();
		write(e);
	}
}
