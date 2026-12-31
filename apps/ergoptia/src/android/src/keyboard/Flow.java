package keyboard;

import android.content.Context;
import android.view.View;
import android.view.ViewGroup;

/** Lays its views one after the other and goes to the next line when the width is full, whatever the size of the text. */
final class Flow extends ViewGroup {

	private final int gap;

	Flow(Context c, int gap) {
		super(c);
		this.gap = gap;
	}

	@Override
	protected void onMeasure(int w, int h) {
		int width = MeasureSpec.getSize(w);
		for (int i = 0; i < getChildCount(); i++) getChildAt(i).measure(
			MeasureSpec.makeMeasureSpec(width, MeasureSpec.AT_MOST),
			MeasureSpec.UNSPECIFIED
		);
		setMeasuredDimension(width, lay(width, false));
	}

	@Override
	protected void onLayout(boolean changed, int l, int t, int r, int b) {
		lay(r - l, true);
	}

	/** The height the lines take in this width; `put` sets the views there. */
	private int lay(int width, boolean put) {
		boolean mirrored = getLayoutDirection() == LAYOUT_DIRECTION_RTL;
		int x = 0,
			y = 0,
			line = 0;
		for (int i = 0; i < getChildCount(); i++) {
			View v = getChildAt(i);
			int w = v.getMeasuredWidth(),
				h = v.getMeasuredHeight();
			if (x > 0 && x + w > width) {
				x = 0;
				y += line + gap;
				line = 0;
			}
			int left = mirrored ? width - x - w : x;
			if (put) v.layout(left, y, left + w, y + h);
			x += w + gap;
			line = Math.max(line, h);
		}
		return y + line;
	}
}
