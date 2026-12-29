package keyboard;

import android.content.Context;
import android.graphics.Canvas;
import android.text.TextUtils;
import android.view.Gravity;
import android.view.MotionEvent;
import android.view.View;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import java.util.List;

/** The pinned copies as lines the user drags by their handle, or moves with two arrows, a screen reader included. */
final class ClipOrder extends LinearLayout {

	private final List<Clips.Clip> clips;
	private final Palette colors;
	private final LinearLayout lines;
	private final ScrollView scroll;
	private final int gap, high;
	private final float dp;

	/** @param done What the user touches once it is over; the ranks are given by then. */
	ClipOrder(Context c, Palette colors, List<Clips.Clip> clips, int gap, View done) {
		super(c);
		this.clips = clips;
		this.colors = colors;
		this.gap = gap;
		dp = getResources().getDisplayMetrics().density;
		high = (int) (Page.TOUCH * dp);
		setOrientation(VERTICAL);
		setBackgroundColor(colors.back);
		setClickable(true);
		Page.apart(this, gap);
		LinearLayout top = new LinearLayout(c);
		top.setGravity(Gravity.CENTER_VERTICAL);
		TextView t = text("Glisser une ligne par sa poignée", colors.contrastOnBack());
		top.addView(t, new LayoutParams(0, -2, 1));
		top.addView(done);
		addView(top, new LayoutParams(-1, high));
		scroll = new ScrollView(c);
		lines = new LinearLayout(c);
		lines.setOrientation(VERTICAL);
		Page.apart(lines, gap);
		for (Clips.Clip k : clips) lines.addView(new Line(c, k), new LayoutParams(-1, high));
		scroll.addView(lines);
		addView(scroll, new LayoutParams(-1, 0, 1));
	}

	private TextView text(String s, int ink) {
		TextView t = new TextView(getContext());
		t.setText(s);
		t.setTextSize(16);
		t.setTextColor(ink);
		t.setSingleLine();
		t.setEllipsize(TextUtils.TruncateAt.END);
		return t;
	}

	private final class Line extends LinearLayout {

		Line(Context c, Clips.Clip k) {
			super(c);
			setGravity(Gravity.CENTER_VERTICAL);
			setBackground(colors.edged(colors.key, Page.round(c), dp));
			String s = k.picture.isEmpty() ? Clips.brief(Clips.seen(Store.prefs(c), k)) : k.kind().title;
			String said = k.name.isEmpty() ? s : k.name + " → " + s;
			addView(new Handle(c, this), new LayoutParams(high, high));
			addView(text(said, Palette.readable(colors.ink, colors.key, Palette.TEXT)), new LayoutParams(0, -2, 1));
			addView(arrow(Icons.ARROW_UP, "Monter : " + said, -1), new LayoutParams(high, high));
			addView(arrow(Icons.ARROW_DOWN, "Descendre : " + said, 1), new LayoutParams(high, high));
		}

		private View arrow(String icon, String name, final int by) {
			View v = new Drawing(getContext(), icon);
			v.setContentDescription(name);
			Ui.tap(
				v,
				new OnClickListener() {
					public void onClick(View x) {
						int at = lines.indexOfChild(Line.this);
						if (at + by >= 0 && at + by < clips.size()) shift(Line.this, at, at + by);
					}
				}
			);
			return v;
		}
	}

	private class Drawing extends View {

		private final String icon;

		Drawing(Context c, String icon) {
			super(c);
			this.icon = icon;
		}

		@Override
		protected void onDraw(Canvas c) {
			int ink = Palette.readable(colors.ink, colors.key, Palette.TEXT);
			Icons.draw(c, icon, getWidth() / 2f, getHeight() / 2f, 22 * dp, ink, false);
		}
	}

	/** What the finger holds: the line follows it, and changes place with those it passes. */
	private final class Handle extends Drawing {

		private final Line line;
		private float from;

		Handle(Context c, Line line) {
			super(c, Icons.HANDLE);
			this.line = line;
			// The arrows do the same for a screen reader.
			setImportantForAccessibility(IMPORTANT_FOR_ACCESSIBILITY_NO);
		}

		@Override
		public boolean onTouchEvent(MotionEvent e) {
			float y = e.getRawY();
			switch (e.getActionMasked()) {
				case MotionEvent.ACTION_DOWN:
					from = y;
					getParent().requestDisallowInterceptTouchEvent(true);
					line.setElevation(6 * dp);
					return true;
				case MotionEvent.ACTION_MOVE:
					int step = high + gap,
						by = Math.round((y - from) / step),
						at = lines.indexOfChild(line),
						to = Math.max(0, Math.min(clips.size() - 1, at + by));
					if (to != at) {
						shift(line, at, to);
						from += (to - at) * step;
					}
					line.setTranslationY(y - from);
					return true;
				default:
					line.setTranslationY(0);
					line.setElevation(0);
					performClick();
					return true;
			}
		}

		/** The end of a drag, for what listens to touches. */
		@Override
		public boolean performClick() {
			return super.performClick();
		}
	}

	/** Moves the others around a line, which never leaves the list as a finger may hold it, and gives every copy its rank. */
	private void shift(View line, int at, int to) {
		int by = to > at ? 1 : -1;
		for (int i = at; i != to; i += by) {
			View other = lines.getChildAt(i + by);
			lines.removeView(other);
			lines.addView(other, i);
		}
		clips.add(to, clips.remove(at));
		for (int i = 0; i < clips.size(); i++) clips.get(i).rank = i + 1;
	}
}
