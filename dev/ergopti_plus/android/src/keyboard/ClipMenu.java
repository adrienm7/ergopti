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

	private TextView text(String s, float size, int ink) {
		TextView t = new TextView(getContext());
		t.setText(s);
		t.setTextSize(size);
		t.setTextColor(Palette.readable(ink, colors.special, Palette.TEXT));
		return t;
	}

	/** Names what follows. */
	ClipMenu title(String s) {
		TextView t = text(s, 14, colors.ink);
		t.setTypeface(android.graphics.Typeface.DEFAULT_BOLD);
		t.setPadding(margin, margin, margin, margin / 2);
		if (android.os.Build.VERSION.SDK_INT >= 28) t.setAccessibilityHeading(true);
		lines.addView(t);
		return this;
	}

	/** Something to read. */
	ClipMenu said(String s) {
		TextView t = text(s, 15, colors.ink);
		t.setPadding(margin, margin / 4, margin, margin / 4);
		lines.addView(t);
		return this;
	}

	/** One of several choices, with what it means; the one in use wears a check mark. */
	ClipMenu line(String name, String help, final boolean on, final Runnable then) {
		LinearLayout l = new LinearLayout(getContext());
		l.setOrientation(LinearLayout.VERTICAL);
		l.setGravity(Gravity.CENTER_VERTICAL);
		l.setMinimumHeight((int) (Page.TOUCH * dp));
		l.setPadding(margin, margin / 2, margin, margin / 2);
		l.addView(text((on ? "✓ " : "") + name, 16, colors.ink));
		if (!help.isEmpty()) l.addView(text(help, 13, colors.dim));
		l.setBackground(Ui.shape(colors.special, Page.round(getContext())));
		l.setSelected(on);
		l.setContentDescription(name + (on ? ", choisi" : "") + (help.isEmpty() ? "" : ", " + help));
		Ui.tap(
			l,
			new OnClickListener() {
				public void onClick(View v) {
					close();
					then.run();
				}
			}
		);
		lines.addView(l, new LinearLayout.LayoutParams(-1, -2));
		return this;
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
		t.setBackground(Ui.shape(fill, Page.round(getContext())));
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
