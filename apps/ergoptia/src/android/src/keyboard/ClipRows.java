package keyboard;

import android.content.Context;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.BaseAdapter;
import android.widget.LinearLayout;
import android.widget.TextView;
import java.util.ArrayList;
import java.util.List;

/** The copied texts as rows of a list, in the style the user chose; the pinned ones come first. */
final class ClipRows extends BaseAdapter {

	/** The least width of a card, and the least number of them in a row. */
	private static final int CARD = 170,
		LEAST = 2;

	private static final class Row {

		final String title;
		final List<Clips.Clip> clips = new ArrayList<Clips.Clip>();

		Row(String title) {
			this.title = title;
		}
	}

	private final Context context;
	private final Palette colors;
	private final Clips clips;
	private final ClipApps apps;
	private final ClipCell.Host host;
	private final int style, columns, gap;
	private final float dp;
	private final List<Row> rows = new ArrayList<Row>();

	ClipRows(Context c, Palette colors, Clips clips, ClipApps apps, int style, int width, int gap, ClipCell.Host host) {
		context = c;
		this.colors = colors;
		this.clips = clips;
		this.apps = apps;
		this.style = style;
		this.host = host;
		dp = c.getResources().getDisplayMetrics().density;
		this.gap = gap;
		columns = style == ClipCell.CARDS ? Math.max(LEAST, (int) ((width + gap) / (CARD * dp + gap))) : 1;
	}

	/** Shows these texts, the pinned ones being first. */
	void show(List<Clips.Clip> l) {
		rows.clear();
		String title = "";
		Row last = null;
		// The day of the line before, from its midnight to the next: a date is long to write, and thousands share one.
		long from = 0,
			to = 0;
		for (Clips.Clip k : l) {
			// The other styles hold more without titles: the pin on the first ones says why they are first.
			if (style == ClipCell.DAYS && (k.pinned ? title.isEmpty() : k.at < from || k.at >= to)) {
				if (!k.pinned) {
					from = ClipFilter.midnight(k.at, 0);
					to = ClipFilter.midnight(k.at, 1);
				}
				title = k.pinned ? "Épinglés" : ClipTimes.day(k.at);
				rows.add(new Row(title));
				last = null;
			}
			if (last == null || last.clips.size() == columns) rows.add((last = new Row(null)));
			last.clips.add(k);
		}
		notifyDataSetChanged();
	}

	@Override
	public int getCount() {
		return rows.size();
	}

	@Override
	public Object getItem(int i) {
		return rows.get(i);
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
		return rows.get(i).title == null ? 0 : 1;
	}

	@Override
	public boolean areAllItemsEnabled() {
		return false;
	}

	/** The cells take the taps, not their row. */
	@Override
	public boolean isEnabled(int i) {
		return false;
	}

	@Override
	public View getView(int i, View old, ViewGroup g) {
		Row r = rows.get(i);
		if (r.title != null) {
			TextView t = old == null ? heading() : (TextView) old;
			t.setText(r.title);
			return t;
		}
		LinearLayout l = (LinearLayout) old;
		if (l == null) {
			l = new LinearLayout(context);
			Page.apart(l, gap);
			for (int k = 0; k < columns; k++) {
				ClipCell cell = new ClipCell(context, colors, clips, apps, style, gap, host);
				int high = style == ClipCell.DAYS ? -2 : cell.high();
				l.addView(cell, new LinearLayout.LayoutParams(0, high, 1));
			}
		}
		for (int k = 0; k < columns; k++) {
			boolean full = k < r.clips.size();
			l.getChildAt(k).setVisibility(full ? View.VISIBLE : View.INVISIBLE);
			if (full) ((ClipCell) l.getChildAt(k)).show(r.clips.get(k));
		}
		return l;
	}

	private TextView heading() {
		TextView t = new TextView(context);
		t.setTextSize(14);
		t.setTextColor(colors.contrastOnBack());
		t.setGravity(Gravity.CENTER_VERTICAL);
		if (android.os.Build.VERSION.SDK_INT >= 28) t.setAccessibilityHeading(true);
		return t;
	}
}
