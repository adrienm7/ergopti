package keyboard;

import android.content.Context;
import android.graphics.Rect;
import android.view.View;
import android.view.ViewGroup;
import android.widget.FrameLayout;
import android.widget.ScrollView;

/** A small panel next to what was held, over the page; a tap beside it closes it. */
class Floating extends FrameLayout {

	final float dp;
	private final View near;
	private final Rect it = new Rect();
	private final ScrollView panel;
	final int margin;

	Floating(Context c, Palette colors, View near, String close) {
		super(c);
		this.near = near;
		dp = getResources().getDisplayMetrics().density;
		margin = Page.gap(c, c.getResources().getDisplayMetrics().widthPixels);
		setContentDescription(close);
		Ui.tap(
			this,
			new OnClickListener() {
				public void onClick(View v) {
					close();
				}
			}
		);
		// Over the bars that float in the page too.
		setElevation(8 * dp);
		panel = new ScrollView(c);
		// A menu longer than the page would look complete without its bar.
		panel.setScrollbarFadingEnabled(false);
		if (android.os.Build.VERSION.SDK_INT >= 29) panel.setVerticalScrollbarThumbDrawable(
			Ui.shape(Palette.readable(colors.dim, colors.special, Palette.SIGN), 2 * dp)
		);
		panel.setBackground(Page.floating(c, colors));
		panel.setElevation(6 * dp);
		addView(panel, new LayoutParams(-2, -2));
	}

	void hold(View content) {
		content.setPadding(margin, margin, margin, margin);
		panel.addView(content);
	}

	/** Covers a part of the page; the place is taken now, as a list may give the view held to another line later. */
	void over(ViewGroup page, FrameLayout body) {
		Rect part = new Rect();
		page.offsetDescendantRectToMyCoords(body, part);
		it.set(0, 0, near.getWidth(), near.getHeight());
		page.offsetDescendantRectToMyCoords(near, it);
		it.offset(-part.left, -part.top);
		Page.cover(body, this);
	}

	void close() {
		((FrameLayout) getParent()).removeView(this);
	}

	/** Above the view when there is room, else under it, else over it. */
	@Override
	protected void onLayout(boolean changed, int l, int t, int r, int b) {
		int w = panel.getMeasuredWidth(),
			h = panel.getMeasuredHeight(),
			x = it.centerX() - w / 2,
			y = it.top - h - margin;
		if (y < 0) y = it.bottom + margin;
		x = Math.max(margin, Math.min(getWidth() - w - margin, x));
		y = Math.max(0, Math.min(getHeight() - h, y));
		panel.layout(x, y, x + w, y + h);
	}
}
