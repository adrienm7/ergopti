package keyboard;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.view.Gravity;
import android.view.HapticFeedbackConstants;
import android.view.View;
import android.view.ViewGroup;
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
final class Emojis extends LinearLayout implements EmojiTones.Host {

	interface Host {
		/** Writes an emoji in the application. */
		void emoji(String e);
		void close();
		/** Erases in the application, even while a search is open. */
		void erase();
		/** The keys write in the search, or in the application again when it is null. */
		void search(EmojiSearch s);
	}

	/** How the groups of Unicode are called and drawn here, in its order. */
	private static final String[][] GROUPS = {
		{ "Smileys & Emotion", "Smileys et émotions", Icons.EMOJI },
		{ "People & Body", "Personnes et corps", Icons.PERSON },
		{ "Animals & Nature", "Animaux et nature", Icons.LEAF },
		{ "Food & Drink", "Nourriture et boissons", Icons.CUP },
		{ "Travel & Places", "Voyages et lieux", Icons.CAR },
		{ "Activities", "Activités", Icons.BALL },
		{ "Objects", "Objets", Icons.BULB },
		{ "Symbols", "Symboles", Icons.HEART },
		{ "Flags", "Drapeaux", Icons.FLAG },
	};
	private static final String MOST = "Les plus utilisés";
	/** Rows of the most used emojis, and of the results above the keys. */
	private static final int MOST_ROWS = 3,
		FOUND_ROWS = 2;
	/** The smallest side of a button, the height of the top row and that of the groups. */
	private static final int TOUCH = 44,
		TOP = 52;
	private static final int REPEAT_MS = 60;

	private final Host host;
	private final Palette colors;
	private final float dp;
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
	private final EmojiSearch search;
	private List<Emoji> found = new ArrayList<Emoji>();
	private boolean searching;
	private int current = -1;

	/** `counts` is false where the application asks to learn nothing. */
	Emojis(Context c, final Host host, Palette colors, int width, boolean counts) {
		super(c);
		this.host = host;
		this.colors = colors;
		this.counts = counts;
		dp = getResources().getDisplayMetrics().density;
		catalog = Emoji.catalog(c);
		uses = new EmojiUses(Store.prefs(c));
		setOrientation(VERTICAL);
		setBackgroundColor(colors.back);
		setClickable(true);
		rows = new EmojiRows(
			c,
			colors,
			uses,
			width,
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
		search = new EmojiSearch(
			this,
			new Runnable() {
				public void run() {
					fill();
				}
			}
		);

		LinearLayout top = new LinearLayout(c);
		top.setGravity(Gravity.CENTER_VERTICAL);
		addView(top, new LayoutParams(-1, (int) (TOP * dp)));
		TextView letters = new TextView(c);
		letters.setText("abc");
		letters.setTextSize(16);
		letters.setGravity(Gravity.CENTER);
		letters.setTextColor(Palette.readable(colors.ink, colors.special, Palette.TEXT));
		letters.setBackground(Ui.shape(colors.special, 10 * dp));
		letters.setContentDescription("Retour aux lettres");
		letters.setMinWidth((int) (52 * dp));
		letters.setOnClickListener(
			new OnClickListener() {
				public void onClick(View v) {
					host.close();
				}
			}
		);
		top.addView(letters, margins(new LayoutParams(-2, (int) (TOUCH * dp))));
		FrameLayout around = new FrameLayout(c);
		top.addView(around, margins(new LayoutParams(0, (int) (TOUCH * dp), 1)));
		field = new Field(c);
		field.setOnClickListener(
			new OnClickListener() {
				public void onClick(View v) {
					search();
				}
			}
		);
		around.addView(field, new FrameLayout.LayoutParams(-1, -1));
		clear = new Picture(c, Icons.CROSS, "Fermer la recherche", colors.key);
		clear.setVisibility(GONE);
		clear.setOnClickListener(
			new OnClickListener() {
				public void onClick(View v) {
					browse();
				}
			}
		);
		around.addView(clear, new FrameLayout.LayoutParams((int) (TOUCH * dp), -1, Gravity.END));
		Picture erase = new Picture(c, Icons.BACK, "Effacer dans le texte", colors.special);
		erase.setOnClickListener(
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
		top.addView(erase, margins(new LayoutParams((int) (52 * dp), (int) (TOUCH * dp))));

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
		tab(MOST, Icons.CLOCK, width);
		for (String[] g : GROUPS) tab(g[1], g[2], width);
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

	private LayoutParams margins(LayoutParams p) {
		p.setMargins((int) (4 * dp), 0, (int) (4 * dp), 0);
		return p;
	}

	private void tab(String title, String icon, int width) {
		Picture t = new Picture(getContext(), icon, title, colors.back);
		t.tab = true;
		final int section = tabs.getChildCount();
		t.setOnClickListener(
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

	/** The height the search needs, its keys not counted. */
	int height() {
		return (int) ((TOP + FOUND_ROWS * EmojiRows.CELL) * dp);
	}

	boolean searching() {
		return searching;
	}

	private void search() {
		if (searching) return;
		Emoji.searchable(getContext());
		searching = true;
		clear.setVisibility(VISIBLE);
		bar.setVisibility(GONE);
		host.search(search);
		fill();
	}

	private void browse() {
		searching = false;
		clear.setVisibility(GONE);
		bar.setVisibility(VISIBLE);
		search.clear();
		host.search(null);
	}

	/** The list again: what the search finds, or everything. */
	private void fill() {
		String typed = search.getEditable().toString();
		field.show(typed);
		rows.clear();
		boolean asked = Emoji.split(typed).length > 0;
		if (searching) {
			found = asked ? catalog.find(typed, uses) : most;
			rows.add(null, found);
		} else {
			rows.add(MOST, most);
			for (int i = 0; i < GROUPS.length; i++) {
				Emoji.Group g = catalog.groups.get(i);
				if (!g.name.equals(GROUPS[i][0])) throw new IllegalStateException("group " + g.name);
				rows.add(GROUPS[i][1], g.emojis);
			}
		}
		sticky.setVisibility(searching ? GONE : VISIBLE);
		boolean none = searching && found.isEmpty();
		empty.setVisibility(none ? VISIBLE : GONE);
		empty.setText(none ? "Aucun emoji pour « " + typed.trim() + " »" : "");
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
		bar.smoothScrollTo(t.getLeft() - (bar.getWidth() - t.getWidth()) / 2, 0);
	}

	/** Writes the first emoji found, what the Enter key does in a search. */
	void first() {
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
		body.addView(new EmojiTones(getContext(), colors, e, l, cell, this), new FrameLayout.LayoutParams(-1, -1));
		return true;
	}

	@Override
	public void tone(Emoji e, String written) {
		uses.choose(e, written);
		rows.notifyDataSetChanged();
		write(e);
	}

	/** A button with a drawing. A chosen tab is filled, so that its color is not the only sign. */
	private final class Picture extends View {

		private final String icon;
		private boolean tab;
		private final Paint fill = new Paint(Paint.ANTI_ALIAS_FLAG);
		private final int behind;

		Picture(Context c, String icon, String name, int behind) {
			super(c);
			this.icon = icon;
			this.behind = behind;
			setContentDescription(name);
			setFocusable(true);
		}

		@Override
		protected void onDraw(Canvas c) {
			float x = getWidth() / 2f,
				y = getHeight() / 2f,
				side = tab ? 4 * dp : 0;
			boolean on = isSelected();
			int color = on ? colors.accent : isPressed() ? colors.pressed : behind;
			fill.setColor(color);
			c.drawRoundRect(side, side, getWidth() - side, getHeight() - side, 10 * dp, 10 * dp, fill);
			Icons.draw(
				c,
				icon,
				x,
				y,
				24 * dp,
				on ? colors.accentInk : Palette.readable(colors.ink, color, Palette.TEXT),
				false
			);
		}

		@Override
		protected void drawableStateChanged() {
			super.drawableStateChanged();
			invalidate();
		}
	}

	/** The search field: the keys write in it, so it only shows the text and the cursor. */
	private final class Field extends TextView {

		private final Paint line = new Paint();
		private final int ink = Palette.readable(colors.ink, colors.key, Palette.TEXT);

		Field(Context c) {
			super(c);
			setSingleLine();
			setTextSize(16);
			setGravity(Gravity.CENTER_VERTICAL);
			setBackground(Ui.shape(colors.key, 10 * dp));
			setPadding((int) (40 * dp), 0, (int) (TOUCH * dp), 0);
			line.setColor(colors.mark);
			line.setStrokeWidth(2 * dp);
		}

		void show(String typed) {
			boolean hint = typed.isEmpty();
			setText(hint ? "Rechercher un emoji" : typed);
			setTextColor(hint ? Palette.readable(colors.dim, colors.key, Palette.TEXT) : ink);
			setContentDescription(hint ? "Rechercher un emoji" : "Recherche d’emoji : " + typed);
			invalidate();
		}

		@Override
		protected void onDraw(Canvas c) {
			super.onDraw(c);
			Icons.draw(c, Icons.SEARCH, getScrollX() + 22 * dp, getHeight() / 2f, 20 * dp, ink, false);
			if (!searching || getLayout() == null) return;
			float x =
					getPaddingLeft() +
					(search.getEditable().length() == 0 ? 0 : getLayout().getPrimaryHorizontal(search.cursor())),
				half = 11 * dp;
			c.drawLine(x, getHeight() / 2f - half, x, getHeight() / 2f + half, line);
		}
	}
}
