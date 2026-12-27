package keyboard;

import android.content.Context;
import android.graphics.Canvas;
import android.view.Gravity;
import android.view.View;
import android.widget.LinearLayout;
import android.widget.TextView;

/** A few actions, each with its drawing, next to what they act on. */
final class ClipMenu extends Floating {

	private final LinearLayout lines;
	private final Palette colors;

	ClipMenu(Context c, Palette colors, View near) {
		super(c, colors, near, "Fermer le menu");
		this.colors = colors;
		lines = new LinearLayout(c);
		lines.setOrientation(LinearLayout.VERTICAL);
		hold(lines);
	}

	ClipMenu add(final String icon, String name, boolean on, final Runnable then) {
		final int fill = on ? colors.chosen(colors.special) : colors.special,
			ink = on ? colors.chosenInk(colors.special) : Palette.readable(colors.ink, fill, Palette.TEXT);
		TextView t = new TextView(getContext()) {
			@Override
			protected void onDraw(Canvas c) {
				super.onDraw(c);
				Icons.draw(c, icon, 24 * dp, getHeight() / 2f, 20 * dp, ink, false);
			}
		};
		t.setText(name);
		t.setTextSize(16);
		t.setTextColor(ink);
		t.setBackground(Ui.shape(fill, 10 * dp));
		t.setGravity(Gravity.CENTER_VERTICAL);
		t.setPadding((int) (48 * dp), 0, (int) (20 * dp), 0);
		t.setSelected(on);
		Ui.tap(
			t,
			new OnClickListener() {
				public void onClick(View v) {
					close();
					then.run();
				}
			}
		);
		lines.addView(t, new LinearLayout.LayoutParams(-1, (int) (Page.TOUCH * dp)));
		return this;
	}
}
