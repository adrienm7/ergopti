package keyboard;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.drawable.ColorDrawable;
import android.graphics.drawable.StateListDrawable;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.BaseAdapter;
import android.widget.LinearLayout;
import android.widget.TextView;
import java.util.ArrayList;
import java.util.List;

/** The emojis as rows of a list: each section is a title, then rows of as many emojis as the width holds. */
final class EmojiRows extends BaseAdapter {

	/** The side of an emoji, that a finger must hit, and the size of its drawing. */
	static final int CELL = 48,
		DRAWN = 30;
	private static final int LEAST = 6,
		MOST = 12;
	private static final int TITLE = 0,
		EMOJIS = 1;

	private static final class Row {

		final String title;
		final List<Emoji> emojis;

		Row(String title, List<Emoji> emojis) {
			this.title = title;
			this.emojis = emojis;
		}
	}

	/**
	 * One emoji, whole: a text cuts at its own width what some fonts draw beyond it, and at the cell what a phone without
	 * that emoji writes as two. It is centered on what is really drawn, smaller when it would not fit. A small corner says
	 * that it has skin tones.
	 */
	static final class Cell extends TextView {

		Emoji emoji;
		private final Paint corner = new Paint(Paint.ANTI_ALIAS_FLAG);
		private final android.graphics.Path shape = new android.graphics.Path();
		private final android.graphics.Rect ink = new android.graphics.Rect();

		Cell(Context c, Palette colors) {
			super(c);
			float dp = getResources().getDisplayMetrics().density;
			setGravity(Gravity.CENTER);
			setIncludeFontPadding(false);
			setTextSize(TypedValue.COMPLEX_UNIT_PX, DRAWN * dp);
			setTextColor(colors.contrastOnBack());
			StateListDrawable d = new StateListDrawable();
			d.addState(new int[] { android.R.attr.state_pressed }, Ui.shape(colors.pressed, Page.round(c)));
			d.addState(new int[] { android.R.attr.state_focused }, Ui.shape(colors.special, Page.round(c)));
			setBackground(d);
			corner.setColor(colors.contrastOnBack());
		}

		void show(Emoji e, String written) {
			emoji = e;
			setTypeface(EmojiStyle.of(written));
			setText(written);
			setContentDescription(e.named(written));
		}

		private void whole(Canvas c, String text) {
			if (text.isEmpty()) return;
			float dp = getResources().getDisplayMetrics().density,
				size = DRAWN * dp;
			Paint p = getPaint();
			p.setTextSize(size);
			p.setColor(getCurrentTextColor());
			p.setTextAlign(Paint.Align.LEFT);
			p.getTextBounds(text, 0, text.length(), ink);
			float left = Math.min(0, ink.left),
				right = Math.max(p.measureText(text), ink.right),
				fits = Math.min(
					1,
					Math.min(
						(getWidth() - 2 * AROUND * dp) / (right - left),
						(getHeight() - 2 * AROUND * dp) / Math.max(1, ink.height())
					)
				);
			p.setTextSize(size * fits);
			c.drawText(text, getWidth() / 2f - ((left + right) / 2) * fits, getHeight() / 2f - ink.exactCenterY() * fits, p);
			p.setTextSize(size);
		}

		@Override
		protected void onDraw(Canvas c) {
			whole(c, getText().toString());
			if (emoji == null || !emoji.toned()) return;
			float dp = getResources().getDisplayMetrics().density,
				x = getWidth() - 5 * dp,
				y = getHeight() - 5 * dp,
				side = 5 * dp;
			shape.rewind();
			shape.moveTo(x, y - side);
			shape.lineTo(x, y);
			shape.lineTo(x - side, y);
			shape.close();
			c.drawPath(shape, corner);
		}
	}

	/** What stays free around an emoji in its cell, in dp. */
	private static final int AROUND = 2;

	final int columns;
	private final Context context;
	private final Palette colors;
	private final EmojiUses uses;
	private final View.OnClickListener tap;
	private final View.OnLongClickListener hold;
	private final float dp;
	private final List<Row> rows = new ArrayList<Row>();
	private final List<Integer> starts = new ArrayList<Integer>();

	EmojiRows(
		Context c,
		Palette colors,
		EmojiUses uses,
		int width,
		View.OnClickListener tap,
		View.OnLongClickListener hold
	) {
		context = c;
		this.colors = colors;
		this.uses = uses;
		this.tap = tap;
		this.hold = hold;
		dp = c.getResources().getDisplayMetrics().density;
		columns = Math.max(LEAST, Math.min(MOST, (int) (width / (CELL * dp))));
	}

	void clear() {
		rows.clear();
		starts.clear();
	}

	/** Adds a section; without a title for the results of a search. */
	void add(String title, List<Emoji> emojis) {
		starts.add(rows.size());
		if (title != null) rows.add(new Row(title, null));
		for (int i = 0; i < emojis.size(); i += columns) rows.add(
			new Row(title, emojis.subList(i, Math.min(emojis.size(), i + columns)))
		);
	}

	/** The row where a section begins. */
	int start(int section) {
		return starts.get(section);
	}

	/** The section a row belongs to. */
	int section(int row) {
		int s = 0;
		while (s + 1 < starts.size() && starts.get(s + 1) <= row) s++;
		return s;
	}

	String title(int row) {
		return row < rows.size() ? rows.get(row).title : null;
	}

	TextView heading() {
		TextView t = new TextView(context);
		t.setTextSize(14);
		t.setTextColor(colors.contrastOnBack());
		t.setBackground(new ColorDrawable(colors.back));
		t.setGravity(Gravity.CENTER_VERTICAL);
		t.setPadding(0, (int) (4 * dp), 0, (int) (4 * dp));
		if (android.os.Build.VERSION.SDK_INT >= 28) t.setAccessibilityHeading(true);
		return t;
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
		return rows.get(i).emojis == null ? TITLE : EMOJIS;
	}

	@Override
	public boolean areAllItemsEnabled() {
		return false;
	}

	/** The emojis take the taps, not their row. */
	@Override
	public boolean isEnabled(int i) {
		return false;
	}

	@Override
	public View getView(int i, View old, ViewGroup g) {
		Row r = rows.get(i);
		if (r.emojis == null) {
			TextView t = old == null ? heading() : (TextView) old;
			t.setText(r.title);
			return t;
		}
		LinearLayout l = (LinearLayout) old;
		if (l == null) {
			l = new LinearLayout(context);
			for (int k = 0; k < columns; k++) {
				Cell c = new Cell(context, colors);
				Ui.tap(c, tap);
				c.setOnLongClickListener(hold);
				l.addView(c, new LinearLayout.LayoutParams(0, (int) (CELL * dp), 1));
			}
		}
		for (int k = 0; k < columns; k++) {
			Cell c = (Cell) l.getChildAt(k);
			boolean full = k < r.emojis.size();
			c.setVisibility(full ? View.VISIBLE : View.INVISIBLE);
			if (!full) continue;
			Emoji e = r.emojis.get(k);
			c.show(e, uses.written(e));
			c.setLongClickable(e.toned());
		}
		return l;
	}
}
