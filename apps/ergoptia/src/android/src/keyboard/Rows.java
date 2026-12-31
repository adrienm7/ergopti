package keyboard;

import android.content.Context;
import android.graphics.Canvas;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.BaseAdapter;
import android.widget.LinearLayout;
import android.widget.TextView;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;

/**
 * The layouts to read, one under the other whatever the width: the whole name, under it the language, on the right what
 * sorts the list, then the mark of the one in use, always at the same place.
 */
final class Rows extends BaseAdapter {

	interface Host {
		void chosen(Store.Item t);

		/** All that is known of a layout, for who holds it. */
		void told(Store.Item t, View near);
	}

	/** The least height of a layout: two lines of text and the air around them, in dp. */
	static final int HIGH = Shared.Tuning.LISTS_LINE;
	private static final int MARK = Shared.Tuning.LISTS_MARK,
		AIR = Shared.Tuning.LISTS_AIR;
	private static final int TITLE = 0,
		LAYOUT = 1;

	/** The mark of the layout in use: its place is kept on every line, so that nothing moves from one to the next. */
	private final class Mark extends View {

		private boolean on;
		private int ink;

		Mark() {
			super(c);
		}

		@Override
		protected void onDraw(Canvas canvas) {
			if (on) Icons.draw(canvas, Icons.DONE, getWidth() / 2f, getHeight() / 2f, getWidth(), ink, false);
		}
	}

	private final Context c;
	/** The titles, which are texts, and the layouts under each. */
	private final List<Object> lines = new ArrayList<Object>();
	private final String current;
	private final Palette colors;
	private final Host host;
	private final int gap;
	private final float dp;

	Rows(Context c, String current, Palette colors, int gap, Host host) {
		this.c = c;
		this.current = current;
		this.colors = colors;
		this.gap = gap;
		this.host = host;
		dp = c.getResources().getDisplayMetrics().density;
	}

	void show(List<Groups.Group> groups) {
		lines.clear();
		for (Groups.Group g : groups) {
			if (!g.title.isEmpty()) lines.add(g.title);
			lines.addAll(g.items);
		}
		notifyDataSetChanged();
	}

	/** The name of a language, with a capital: it stands alone. */
	static String language(String code) {
		String name = new Locale(code).getDisplayLanguage(Locale.FRENCH);
		return name.isEmpty() ? name : name.substring(0, 1).toUpperCase(Locale.FRENCH) + name.substring(1);
	}

	/** What stands under the name: a way of typing with a language says how it writes too. */
	private static String about(Store.Item t) {
		String said = language(t.lang);
		return isBig(t) ? said + " · " + t.source : said.isEmpty() ? t.source : said;
	}

	static boolean isBig(Store.Item t) {
		return t.id.startsWith(Big.NAMED);
	}

	@Override
	public int getCount() {
		return lines.size();
	}

	@Override
	public Object getItem(int i) {
		return lines.get(i);
	}

	@Override
	public long getItemId(int i) {
		return i;
	}

	@Override
	public int getViewTypeCount() {
		return 2;
	}

	@Override
	public int getItemViewType(int i) {
		return lines.get(i) instanceof String ? TITLE : LAYOUT;
	}

	@Override
	public boolean areAllItemsEnabled() {
		return false;
	}

	/** The layouts take the taps, not their line of the list. */
	@Override
	public boolean isEnabled(int i) {
		return false;
	}

	@Override
	public View getView(int i, View old, ViewGroup g) {
		if (getItemViewType(i) == TITLE) {
			TextView t = old == null ? title() : (TextView) old;
			t.setText((String) lines.get(i));
			return t;
		}
		LinearLayout l = old == null ? cell() : (LinearLayout) old;
		show(l, (Store.Item) lines.get(i));
		return l;
	}

	private TextView title() {
		TextView t = new TextView(c);
		t.setTextSize(15);
		t.setTypeface(android.graphics.Typeface.DEFAULT_BOLD);
		t.setTextColor(Palette.readable(colors.dim, colors.back, Palette.TEXT));
		t.setPadding(gap, 2 * gap, gap, gap);
		if (android.os.Build.VERSION.SDK_INT >= 28) t.setAccessibilityHeading(true);
		return t;
	}

	private LinearLayout cell() {
		LinearLayout l = new LinearLayout(c),
			texts = new LinearLayout(c);
		int air = (int) (AIR * dp),
			mark = (int) (MARK * dp);
		l.setGravity(Gravity.CENTER_VERTICAL);
		Page.apart(l, gap);
		l.setPadding(gap, air, gap, air);
		l.setMinimumHeight((int) (HIGH * dp));
		texts.setOrientation(LinearLayout.VERTICAL);
		TextView name = new TextView(c),
			under = new TextView(c),
			note = new TextView(c);
		name.setTextSize(17);
		under.setTextSize(14);
		note.setTextSize(14);
		texts.addView(name);
		texts.addView(under);
		l.addView(texts, new LinearLayout.LayoutParams(0, -2, 1));
		l.addView(note);
		l.addView(new Mark(), new LinearLayout.LayoutParams(mark, mark));
		return l;
	}

	private void show(LinearLayout l, final Store.Item t) {
		boolean on = t.id.equals(current);
		int fill = on ? colors.chosen(colors.back) : colors.back,
			ink = on ? colors.chosenInk(colors.back) : Palette.readable(colors.ink, fill, Palette.TEXT);
		ViewGroup texts = (ViewGroup) l.getChildAt(0);
		TextView name = (TextView) texts.getChildAt(0),
			under = (TextView) texts.getChildAt(1),
			note = (TextView) l.getChildAt(1);
		String said = about(t);
		name.setText(t.name);
		name.setTextColor(ink);
		under.setText(said);
		under.setTextColor(on ? ink : Palette.readable(colors.dim, fill, Palette.TEXT));
		note.setText(t.note);
		note.setTextColor(ink);
		note.setVisibility(t.note.isEmpty() ? View.GONE : View.VISIBLE);
		Mark mark = (Mark) l.getChildAt(2);
		mark.on = on;
		mark.ink = ink;
		mark.invalidate();
		l.setBackground(Ui.shape(fill, Page.round(c)));
		l.setSelected(on);
		l.setContentDescription(t.name + ", " + said + (t.note.isEmpty() ? "" : ", " + t.note) + (on ? ", choisie" : ""));
		Ui.tap(
			l,
			new View.OnClickListener() {
				public void onClick(View v) {
					host.chosen(t);
				}
			}
		);
		l.setOnLongClickListener(
			new View.OnLongClickListener() {
				public boolean onLongClick(View v) {
					host.told(t, v);
					return true;
				}
			}
		);
	}
}
