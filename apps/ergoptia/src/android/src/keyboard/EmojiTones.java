package keyboard;

import android.content.Context;
import android.graphics.Rect;
import android.view.View;
import android.view.ViewGroup;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import java.util.List;

/** The skin tones of one emoji, next to it; a tap beside them closes them. */
final class EmojiTones extends FrameLayout {

	interface Host {
		void tone(Emoji e, String written);
	}

	private static final int TONES = 5;
	private final View near;
	private final ScrollView panel;
	private final int margin;

	EmojiTones(Context c, Palette colors, final Emoji e, List<String> written, View near, final Host host) {
		super(c);
		this.near = near;
		float dp = getResources().getDisplayMetrics().density;
		int cell = (int) (EmojiRows.CELL * dp),
			pad = (int) (4 * dp);
		margin = pad;
		setOnClickListener(
			new OnClickListener() {
				public void onClick(View v) {
					close();
				}
			}
		);
		setContentDescription("Fermer les couleurs de peau");
		LinearLayout rows = new LinearLayout(c);
		rows.setOrientation(LinearLayout.VERTICAL);
		rows.setPadding(pad, pad, pad, pad);
		LinearLayout row = null;
		// Two persons have a tone each: one row for each tone of the first, under the emoji without any.
		int columns = written.size() > TONES + 1 ? TONES : TONES + 1,
			first = written.size() > TONES + 1 ? 1 : 0;
		for (int i = 0; i < written.size(); i++) {
			if (row == null || (i - first) % columns == 0) rows.addView((row = new LinearLayout(c)));
			EmojiRows.Cell b = new EmojiRows.Cell(c, colors);
			b.show(e, written.get(i));
			b.emoji = null; // No corner here.
			final String text = written.get(i);
			b.setOnClickListener(
				new OnClickListener() {
					public void onClick(View v) {
						close();
						host.tone(e, text);
					}
				}
			);
			row.addView(b, new LinearLayout.LayoutParams(cell, cell));
		}
		panel = new ScrollView(c);
		panel.setBackground(Ui.shape(colors.key, 12 * dp));
		panel.setElevation(6 * dp);
		panel.addView(rows);
		addView(panel, new LayoutParams(-2, -2));
	}

	void close() {
		((FrameLayout) getParent()).removeView(this);
	}

	/** Above the emoji when there is room, else under it, else over it. */
	@Override
	protected void onLayout(boolean changed, int l, int t, int r, int b) {
		// This view covers its parent, so a place in one is a place in the other.
		Rect it = new Rect(0, 0, near.getWidth(), near.getHeight());
		((ViewGroup) getParent()).offsetDescendantRectToMyCoords(near, it);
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
