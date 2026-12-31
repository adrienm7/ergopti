package keyboard;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.drawable.GradientDrawable;
import android.text.Layout;
import android.view.Gravity;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewGroup;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.TextView;

/** What takes the place of the keys: the emojis or the copied texts, with the fields and the buttons they share. */
abstract class Page extends LinearLayout {

	interface Host {
		void close();
		/** The keys write in the page, or in the application again when it is null. */
		void typing(PageInput s);
	}

	/** The smallest side of a button. */
	static final int TOUCH = Ui.TARGET;
	private static final int WIDE = 52;
	/** The one distance of every page, in dp: around it, between its rows and in what they hold; less on a narrow screen. */
	private static final int GAP = 12,
		GAP_NARROW = 8,
		NARROW = 400;
	final Palette colors;
	final float dp;
	/** That distance and the corners of the keys, which everything in a page has, in pixels. */
	final int gap;
	final float round;

	static int gap(Context c, int width) {
		float dp = c.getResources().getDisplayMetrics().density;
		return Math.round((width < NARROW * dp ? GAP_NARROW : GAP) * dp);
	}

	static float round(Context c) {
		return (
			Math.min(Store.prefs(c).getInt("round", Shared.Defaults.ROUND), TOUCH / 2) *
			c.getResources().getDisplayMetrics().density
		);
	}

	/** Parts what a line or a column holds by this distance, and nothing at its ends. */
	static void apart(LinearLayout l, int gap) {
		GradientDrawable d = new GradientDrawable();
		d.setSize(gap, gap);
		l.setDividerDrawable(d);
		l.setShowDividers(SHOW_DIVIDER_MIDDLE);
	}

	Page(Context c, Palette colors, int width) {
		super(c);
		this.colors = colors;
		dp = getResources().getDisplayMetrics().density;
		gap = gap(c, width);
		round = round(c);
		setPadding(gap, gap, gap, gap);
		apart(this, gap);
		setOrientation(VERTICAL);
		setBackgroundColor(colors.back);
		setClickable(true);
	}

	/** The height the page needs while the keys below write in it. */
	abstract int height();

	/** The height it takes over keys that are this high, when it is not written in. */
	int full(int keys) {
		return keys;
	}

	/** What the Enter key does while the keys write in the page. */
	abstract void entered();

	/** The height of a row of buttons with what parts it from the next one, for a page that says how high it is. */
	int line(float content) {
		return Math.round(content * dp) + gap;
	}

	LinearLayout row() {
		LinearLayout l = new LinearLayout(getContext());
		l.setGravity(Gravity.CENTER_VERTICAL);
		apart(l, gap);
		return l;
	}

	/** A button with a text, as wide as it needs. */
	TextView button(String text, String description, OnClickListener tap) {
		TextView t = new TextView(getContext());
		t.setText(text);
		t.setTextSize(16);
		t.setGravity(Gravity.CENTER);
		t.setTextColor(Palette.readable(colors.ink, colors.special, Palette.TEXT));
		t.setBackground(colors.edged(colors.special, round, dp));
		t.setContentDescription(description);
		t.setMinWidth((int) (WIDE * dp));
		t.setPadding(gap, 0, gap, 0);
		Ui.tap(t, tap);
		t.setLayoutParams(new LayoutParams(-2, (int) (TOUCH * dp)));
		return t;
	}

	TextView letters(final Host host) {
		return button(
			"abc",
			"Retour aux lettres",
			new OnClickListener() {
				public void onClick(View v) {
					host.close();
				}
			}
		);
	}

	/** A button with a drawing, for the top row. */
	Picture picture(String icon, String name, OnClickListener tap) {
		Picture p = new Picture(icon, name, colors.special);
		Ui.tap(p, tap);
		p.setLayoutParams(new LayoutParams((int) (WIDE * dp), (int) (TOUCH * dp)));
		return p;
	}

	/** The field and the cross that closes its search, in the width that is left. */
	FrameLayout around(Field field, Picture clear) {
		FrameLayout f = new FrameLayout(getContext());
		f.setLayoutParams(new LayoutParams(0, (int) (TOUCH * dp), 1));
		f.addView(field, new FrameLayout.LayoutParams(-1, -1));
		clear.setVisibility(GONE);
		f.addView(clear, new FrameLayout.LayoutParams((int) (TOUCH * dp), -1, Gravity.END));
		return f;
	}

	/** A button with a drawing. A chosen tab is filled, so that the shape says it too. */
	final class Picture extends View {

		boolean tab;
		private final String icon;
		private final Paint fill = new Paint(Paint.ANTI_ALIAS_FLAG);
		private final int behind;

		Picture(String icon, String name, int behind) {
			super(Page.this.getContext());
			this.icon = icon;
			this.behind = behind;
			setContentDescription(name);
			setFocusable(true);
		}

		@Override
		protected void onDraw(Canvas c) {
			float side = tab ? 4 * dp : 0;
			boolean on = isSelected();
			int color = on ? colors.chosen(behind) : isPressed() ? colors.pressed : behind;
			fill.setColor(color);
			c.drawRoundRect(side, side, getWidth() - side, getHeight() - side, round, round, fill);
			if (colors.edge > 0 && !tab) {
				float in = (colors.edge * dp) / 2;
				fill.setStyle(Paint.Style.STROKE);
				fill.setStrokeWidth(colors.edge * dp);
				fill.setColor(colors.edge(color));
				c.drawRoundRect(in, in, getWidth() - in, getHeight() - in, round - in, round - in, fill);
				fill.setStyle(Paint.Style.FILL);
			}
			int ink = on ? colors.chosenInk(behind) : Palette.readable(colors.ink, color, Palette.TEXT);
			Icons.draw(c, icon, getWidth() / 2f, getHeight() / 2f, 24 * dp, ink, false);
		}

		@Override
		protected void drawableStateChanged() {
			super.drawableStateChanged();
			invalidate();
		}
	}

	/** A field the keys write in: it shows the text and the cursor, that a tap moves. */
	final class Field extends TextView {

		private final PageInput input;
		private final String icon;
		private String hint;
		private final Paint line = new Paint();
		private final int ink = Palette.readable(colors.ink, colors.key, Palette.TEXT);
		private boolean live;

		/** With an icon it holds one line; without any, as many as its text has. */
		Field(PageInput input, String hint, String icon) {
			super(Page.this.getContext());
			this.input = input;
			this.hint = hint;
			this.icon = icon;
			setTextSize(16);
			setBackground(colors.edged(colors.key, round, dp));
			if (icon == null) {
				setGravity(Gravity.TOP);
				setPadding(gap, gap, gap, gap);
			} else {
				setSingleLine();
				setGravity(Gravity.CENTER_VERTICAL);
				room();
			}
			line.setColor(colors.mark);
			line.setStrokeWidth(2 * dp);
			show();
		}

		/** What the field says while it is empty. */
		void hint(String hint) {
			this.hint = hint;
			show();
		}

		/** Whether the keys write here. */
		void live(boolean live) {
			this.live = live;
			if (icon != null) room();
			show();
		}

		/** The cross that closes the search takes its place only while the keys write; until then the hint has all of it. */
		private void room() {
			setEllipsize(live ? null : android.text.TextUtils.TruncateAt.END);
			setPadding((int) (40 * dp), 0, live ? (int) (TOUCH * dp) : gap, 0);
		}

		void show() {
			String typed = input.toString();
			boolean empty = typed.isEmpty();
			setText(empty ? hint : typed);
			setTextColor(empty ? Palette.readable(colors.dim, colors.key, Palette.TEXT) : ink);
			setContentDescription(empty ? hint : hint + " : " + typed);
			if (!live) return;
			post(
				new Runnable() {
					public void run() {
						bringPointIntoView(Math.min(input.cursor(), length()));
					}
				}
			);
		}

		/** The hint is read whole: in very large letters it takes those that fit in the field. */
		@Override
		protected void onMeasure(int width, int height) {
			setTextSize(16);
			int room = MeasureSpec.getSize(width) - getPaddingLeft() - getPaddingRight();
			float asked = getPaint().measureText(hint);
			if (icon != null && input.length() == 0 && room > 0 && asked > room) setTextSize(
				android.util.TypedValue.COMPLEX_UNIT_PX,
				(getTextSize() * (room - dp)) / asked
			);
			super.onMeasure(width, height);
		}

		@Override
		public boolean onTouchEvent(MotionEvent e) {
			if (live && e.getAction() == MotionEvent.ACTION_UP && input.length() > 0) input.move(
				getOffsetForPosition(e.getX(), e.getY())
			);
			return super.onTouchEvent(e);
		}

		@Override
		protected void onDraw(Canvas c) {
			super.onDraw(c);
			if (icon != null) Icons.draw(c, icon, getScrollX() + 22 * dp, getHeight() / 2f, 20 * dp, ink, false);
			Layout l = getLayout();
			if (!live || l == null) return;
			int at = input.length() == 0 ? 0 : input.cursor(),
				row = l.getLineForOffset(at);
			float x = getTotalPaddingLeft() + l.getPrimaryHorizontal(at),
				y = getTotalPaddingTop();
			c.drawLine(x, y + l.getLineTop(row), x, y + l.getLineBottom(row), line);
		}
	}

	/** What floats over the page: the dark fill of the command keys parts it from the cards it covers. */
	static GradientDrawable floating(Context c, Palette colors) {
		return colors.edged(colors.special, round(c), c.getResources().getDisplayMetrics().density);
	}

	/** Puts something in front of a part of the page, over all of it. */
	static void cover(ViewGroup body, View v) {
		body.addView(v, new FrameLayout.LayoutParams(-1, -1));
	}
}
