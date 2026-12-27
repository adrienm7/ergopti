package keyboard;

import android.content.Context;
import android.text.SpannableStringBuilder;
import android.text.Spanned;
import android.text.TextUtils;
import android.text.style.ForegroundColorSpan;
import android.text.style.RelativeSizeSpan;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.BaseAdapter;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.TextView;
import java.util.HashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;

/** One line for each layout, in as many columns as the width holds: its name, its language, and what sorts the list. */
final class Rows extends BaseAdapter {

	interface Host {
		void chosen(Store.Item t);

		/** All that is known of a layout, for who holds it. */
		void told(Store.Item t, View near);
	}

	/** The least width of a column, in dp. */
	private static final int COLUMN = 280;
	private static final float SMALL = .82f;

	final int columns;
	private final Context c;
	private final List<Store.Item> items;
	private final String current;
	private final Palette colors;
	private final Host host;
	private final int gap;
	private final float dp;
	/** The boards of big keys met so far, whose keys are drawn beside their name. */
	private final Map<String, Big> boards = new HashMap<String, Big>();

	Rows(Context c, List<Store.Item> items, String current, Palette colors, int width, int gap, Host host) {
		this.c = c;
		this.items = items;
		this.current = current;
		this.colors = colors;
		this.gap = gap;
		this.host = host;
		dp = c.getResources().getDisplayMetrics().density;
		columns = Math.max(1, (int) ((width + gap) / (COLUMN * dp + gap)));
	}

	static String language(String code) {
		return new Locale(code).getDisplayLanguage(Locale.FRENCH);
	}

	@Override
	public int getCount() {
		return (items.size() + columns - 1) / columns;
	}

	@Override
	public Object getItem(int i) {
		return items.get(i * columns);
	}

	@Override
	public long getItemId(int i) {
		return i;
	}

	@Override
	public boolean areAllItemsEnabled() {
		return false;
	}

	/** The layouts take the taps, not their row. */
	@Override
	public boolean isEnabled(int i) {
		return false;
	}

	private View cell() {
		LinearLayout l = new LinearLayout(c);
		l.setGravity(Gravity.CENTER_VERTICAL);
		Page.apart(l, gap);
		l.setPadding(gap, 0, gap, 0);
		l.setMinimumHeight((int) (Page.TOUCH * dp));
		TextView name = new TextView(c),
			note = new TextView(c);
		name.setTextSize(17);
		name.setMaxLines(2);
		name.setEllipsize(TextUtils.TruncateAt.END);
		note.setTextSize(14);
		l.addView(name, new LinearLayout.LayoutParams(0, -2, 1));
		l.addView(note);
		l.addView(new ImageView(c));
		return l;
	}

	@Override
	public View getView(int i, View old, ViewGroup g) {
		LinearLayout row = (LinearLayout) old;
		if (row == null) {
			row = new LinearLayout(c);
			Page.apart(row, gap);
			for (int k = 0; k < columns; k++) row.addView(cell(), new LinearLayout.LayoutParams(0, -1, 1));
		}
		for (int k = 0; k < columns; k++) {
			LinearLayout l = (LinearLayout) row.getChildAt(k);
			int at = i * columns + k;
			l.setVisibility(at < items.size() ? View.VISIBLE : View.INVISIBLE);
			if (at < items.size()) show(l, items.get(at));
		}
		return row;
	}

	static boolean isBig(Store.Item t) {
		return t.id.startsWith(Big.NAMED);
	}

	private Big board(String id) {
		Big b = boards.get(id);
		if (b == null) boards.put(id, (b = Store.layout(c, id).big));
		return b;
	}

	private void show(final LinearLayout l, final Store.Item t) {
		boolean on = t.id.equals(current);
		int fill = on ? colors.chosen(colors.back) : colors.back,
			ink = on ? colors.chosenInk(colors.back) : Palette.readable(colors.ink, fill, Palette.TEXT),
			soft = on ? ink : Palette.readable(colors.dim, fill, Palette.TEXT);
		TextView name = (TextView) l.getChildAt(0),
			note = (TextView) l.getChildAt(1);
		String said = language(t.lang);
		SpannableStringBuilder b = new SpannableStringBuilder((on ? "✓ " : "") + t.name + "  ");
		int from = b.length();
		b.append(said);
		b.setSpan(new RelativeSizeSpan(SMALL), from, b.length(), Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
		b.setSpan(new ForegroundColorSpan(soft), from, b.length(), Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
		name.setText(b);
		name.setTextColor(ink);
		note.setText(t.note);
		note.setTextColor(ink);
		note.setVisibility(t.note.isEmpty() ? View.GONE : View.VISIBLE);
		ImageView picture = (ImageView) l.getChildAt(2);
		boolean big = isBig(t);
		picture.setVisibility(big ? View.VISIBLE : View.GONE);
		picture.setImageDrawable(
			big ? new BoardPicture(board(t.id), dp, soft, Palette.readable(colors.accent, fill, Palette.SIGN)) : null
		);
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
