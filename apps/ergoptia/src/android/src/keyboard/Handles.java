package keyboard;

import android.content.Context;
import android.graphics.RectF;
import android.text.TextUtils;
import android.view.Gravity;
import android.view.MotionEvent;
import android.view.View;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.TextView;

/**
 * The handles over the keys (Resizing): one on each side that can move, which a finger drags, and in the middle the same
 * with two buttons, for who cannot drag and for a screen reader.
 */
final class Handles extends FrameLayout {

	/** A handle as a finger finds it, then as it is drawn, in dp. */
	private static final int REACH = 48, // system-api: the least Android asks for a target
		LONG = Shared.Modes.DRAWN_HANDLE_LONG,
		THIN = Shared.Modes.DRAWN_HANDLE_THIN,
		WIDEST = Shared.Modes.DRAWN_CARD_MOST,
		GAP = Shared.Modes.DRAWN_GAP,
		ROUND = GAP;

	private final Resizing sizes;
	private final KeyboardView keys;
	private final Palette colors;
	private final float dp;
	private final int[] ids;
	private final Handle[] handles;
	private final LinearLayout middle;
	private final TextView value, warning;
	private final View less, more;
	/** The handle the two buttons move. */
	private int chosen;

	/** @param close Puts the keys back. */
	Handles(Context c, final Resizing sizes, KeyboardView keys, final Runnable close) {
		super(c);
		this.sizes = sizes;
		this.keys = keys;
		colors = keys.colors;
		dp = getResources().getDisplayMetrics().density;
		setClickable(true);
		setBackgroundColor(Palette.clear(colors.back, Shared.Modes.DRAWN_VEIL));
		ids = sizes.handles();
		chosen = ids[0];
		handles = new Handle[ids.length];
		for (int i = 0; i < ids.length; i++) addView(
			(handles[i] = new Handle(c, ids[i])),
			new LayoutParams(px(flat(ids[i]) ? LONG : REACH), px(flat(ids[i]) ? REACH : LONG))
		);
		middle = new LinearLayout(c);
		middle.setOrientation(LinearLayout.VERTICAL);
		android.graphics.drawable.GradientDrawable card = Ui.shape(colors.back, px(ROUND));
		card.setStroke(px(1), colors.contrastOnBack());
		middle.setBackground(card);
		middle.setPadding(px(1), px(1), px(1), px(1));
		LinearLayout row = new LinearLayout(c),
			ends = new LinearLayout(c);
		row.setGravity(Gravity.CENTER_VERTICAL);
		less = sign(Icons.MINUS, -1);
		more = sign(Icons.PLUS, 1);
		value = text("");
		value.setAccessibilityLiveRegion(ACCESSIBILITY_LIVE_REGION_POLITE);
		row.addView(less, new LinearLayout.LayoutParams(px(REACH), px(REACH)));
		row.addView(value, new LinearLayout.LayoutParams(0, -1, 1));
		row.addView(more, new LinearLayout.LayoutParams(px(REACH), px(REACH)));
		middle.addView(row, new LinearLayout.LayoutParams(-1, px(REACH)));
		warning = text(said(Shared.Modes.TEXTS_SMALL_KEYS, "least", "" + Shared.Tuning.KEYBOARD_KEY_LEAST));
		warning.setAccessibilityLiveRegion(ACCESSIBILITY_LIVE_REGION_POLITE);
		middle.addView(warning, new LinearLayout.LayoutParams(-1, px((REACH * 2) / 3)));
		end(
			ends,
			Shared.Modes.TEXTS_RESET,
			false,
			new Act() {
				void run() {
					sizes.reset();
					tell();
				}
			}
		);
		end(
			ends,
			Shared.Modes.TEXTS_CANCEL,
			false,
			new Act() {
				void run() {
					close.run();
				}
			}
		);
		end(
			ends,
			Shared.Modes.TEXTS_DONE,
			true,
			new Act() {
				void run() {
					sizes.done();
					close.run();
				}
			}
		);
		middle.addView(ends, new LinearLayout.LayoutParams(-1, px(REACH)));
		addView(middle, new LayoutParams(-1, -2));
		tell();
	}

	private int px(float v) {
		return Math.round(v * dp);
	}

	private static String said(String text, String what, String by) {
		return text.replace("{" + what + "}", by);
	}

	private TextView text(String s) {
		TextView t = new TextView(getContext());
		t.setText(s);
		t.setGravity(Gravity.CENTER);
		t.setTextColor(colors.contrastOnBack());
		t.setMaxLines(2);
		t.setEllipsize(TextUtils.TruncateAt.END);
		t.setPadding(px(GAP / 2), 0, px(GAP / 2), 0);
		// The keyboard may be low and narrow, and the letters of the phone large.
		t.setAutoSizeTextTypeUniformWithConfiguration(10, 16, 1, android.util.TypedValue.COMPLEX_UNIT_SP);
		return t;
	}

	/** An end of the work: written on what stands out when it is the usual one. */
	private void end(LinearLayout to, String name, boolean strong, Act act) {
		TextView t = text(name);
		int fill = strong ? colors.contrastOnBack() : colors.back,
			ink = strong ? colors.onInk : colors.contrastOnBack();
		t.setTextColor(ink);
		t.setMaxLines(1);
		t.setContentDescription(name);
		t.setBackground(pressed(ink, Ui.shape(fill, px(ROUND))));
		Ui.tap(t, act);
		to.addView(t, new LinearLayout.LayoutParams(0, -1, 1));
	}

	private static android.graphics.drawable.Drawable pressed(int ink, android.graphics.drawable.Drawable under) {
		return new android.graphics.drawable.RippleDrawable(
			android.content.res.ColorStateList.valueOf(Palette.clear(ink, 60)),
			under,
			null
		);
	}

	private View sign(String icon, final int way) {
		FrameLayout b = new FrameLayout(getContext());
		b.addView(
			new Ui.Picture(getContext(), icon, colors.contrastOnBack(), px(24)),
			new LayoutParams(-2, -2, Gravity.CENTER)
		);
		b.setBackground(pressed(colors.contrastOnBack(), Ui.shape(colors.back, px(ROUND))));
		Ui.tap(
			b,
			new Act() {
				void run() {
					sizes.step(chosen, way);
					tell();
				}
			}
		);
		return b;
	}

	private static boolean flat(int handle) {
		return handle == Sizing.TOP || handle == Sizing.BOTTOM;
	}

	/** What a finger drags; a press alone gives it to the two buttons. */
	private final class Handle extends FrameLayout {

		private final int id;
		private float at;

		Handle(Context c, final int id) {
			super(c);
			this.id = id;
			addView(new View(c), new LayoutParams(px(flat(id) ? LONG : THIN), px(flat(id) ? THIN : LONG), Gravity.CENTER));
			Ui.tap(
				this,
				new Act() {
					void run() {
						chosen = id;
						tell();
					}
				}
			);
		}

		@Override
		public boolean performClick() {
			return super.performClick();
		}

		@Override
		public boolean onTouchEvent(MotionEvent e) {
			float now = flat(id) ? e.getRawY() : e.getRawX();
			if (e.getActionMasked() == MotionEvent.ACTION_DOWN) {
				at = now;
				sizes.hold();
				performClick();
			} else if (e.getActionMasked() == MotionEvent.ACTION_MOVE) {
				// The handle on the right goes away from the middle as its place grows; the others as it falls.
				sizes.drag(id, (id == Sizing.RIGHT ? now - at : at - now) / dp);
				tell();
			}
			return true;
		}
	}

	/** Says what the chosen handle sizes, and shows where all of them are now. */
	private void tell() {
		for (int i = 0; i < ids.length; i++) {
			boolean on = ids[i] == chosen;
			String name = Shared.Modes.HANDLES_NAME[ids[i]];
			View bar = handles[i].getChildAt(0);
			android.graphics.drawable.GradientDrawable d = Ui.shape(
				on ? colors.contrastOnBack() : colors.back,
				px(THIN / 2f)
			);
			d.setStroke(px(2), colors.contrastOnBack());
			bar.setBackground(d);
			handles[i].setSelected(on);
			handles[i].setContentDescription(name + ", " + sizes.value(ids[i]));
		}
		String name = Shared.Modes.HANDLES_NAME[chosen];
		value.setText(name + " : " + sizes.value(chosen));
		less.setContentDescription(said(Shared.Modes.TEXTS_LESS, "name", name));
		more.setContentDescription(said(Shared.Modes.TEXTS_MORE, "name", name));
		requestLayout();
	}

	@Override
	protected void onMeasure(int w, int h) {
		// The keys were measured first: they tell whether they got too small.
		int shown = keys.small() ? VISIBLE : GONE;
		if (warning.getVisibility() != shown) warning.setVisibility(shown);
		LayoutParams p = (LayoutParams) middle.getLayoutParams();
		p.width = Math.min(px(WIDEST), Math.round(keys.area().width()) - 2 * px(REACH));
		super.onMeasure(w, h);
	}

	@Override
	protected void onLayout(boolean changed, int l, int t, int r, int b) {
		RectF k = keys.area();
		for (int i = 0; i < ids.length; i++) at(
			handles[i],
			ids[i] == Sizing.LEFT ? k.left : ids[i] == Sizing.RIGHT ? k.right : k.centerX(),
			ids[i] == Sizing.TOP ? k.top : ids[i] == Sizing.BOTTOM ? k.bottom : k.centerY()
		);
		at(middle, k.centerX(), k.centerY());
	}

	/** Puts a view around a point, whole on the keyboard. */
	private void at(View v, float x, float y) {
		int w = v.getMeasuredWidth(),
			h = v.getMeasuredHeight(),
			left = Math.max(0, Math.min(getWidth() - w, Math.round(x - w / 2f))),
			top = Math.max(0, Math.min(getHeight() - h, Math.round(y - h / 2f)));
		v.layout(left, top, left + w, top + h);
	}
}
