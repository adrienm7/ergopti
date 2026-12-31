package keyboard;

import android.content.Context;
import android.content.SharedPreferences;
import android.graphics.drawable.GradientDrawable;
import android.view.Gravity;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewConfiguration;
import android.widget.LinearLayout;
import android.widget.PopupWindow;
import android.widget.TextView;

/**
 * The speed in the pill of the computers, above the keys. It is a window of the keyboard itself, so it asks for no
 * permission and goes with it. A finger drags it, and a tap changes its side, for who cannot drag.
 */
final class Bubble {

	static final String ON = "speedBubble";
	/** Where the user left it, from the left and above the keys, in dp; this screen's alone. */
	private static final String LEFT = "speedBubbleX", // local-state: a place on this screen
		ABOVE = "speedBubbleY"; // local-state: a place on this screen
	private static final int MARGIN = Shared.Tuning.LIVE_MARGIN;

	private final Context c;
	private final SharedPreferences prefs;
	private final float dp;
	private final int width, height;
	private PopupWindow window;
	private TextView number;
	private View over;

	Bubble(Context c) {
		this.c = c;
		prefs = Store.prefs(c);
		dp = c.getResources().getDisplayMetrics().density;
		width = px(Shared.Tuning.LIVE_WIDTH);
		height = px(Shared.Tuning.LIVE_HEIGHT);
	}

	/** The names of the place, for the judge of the stored values. */
	static final String[] PLACE = { LEFT, ABOVE };

	static boolean local(String key) {
		return key.equals(LEFT) || key.equals(ABOVE);
	}

	private int px(int n) {
		return Math.round(n * dp);
	}

	boolean stands() {
		return window != null;
	}

	/** Shows a number above this view, the keyboard. */
	void show(View keys, int speed) {
		if (keys.getWindowToken() == null) return;
		if (window == null) {
			over = keys;
			window = new PopupWindow(pill(), width, height, false);
			// Outside the window of the keyboard, over the application, from its top left corner.
			window.setClippingEnabled(false);
			window.setAnimationStyle(0);
			window.showAtLocation(keys, Gravity.NO_GRAVITY, x(), y());
		}
		number.setText(String.valueOf(speed));
		window.getContentView().setContentDescription(StatusSpeed.said(Shared.Texts.NOTICES_BUBBLE, speed));
	}

	void hide() {
		if (window != null) window.dismiss();
		window = null;
	}

	/** The place against the right side. */
	private int farthest() {
		return Math.max(0, over.getWidth() - width - px(MARGIN));
	}

	private int x() {
		return prefs.contains(LEFT) ? Math.min(px(prefs.getInt(LEFT, 0)), farthest()) : farthest();
	}

	private int y() {
		int[] at = new int[2];
		over.getLocationInWindow(at);
		return at[1] - height - px(prefs.getInt(ABOVE, MARGIN));
	}

	private void put(int x, int above) {
		prefs
			.edit()
			.putInt(LEFT, Math.round(Math.max(0, Math.min(x, farthest())) / dp))
			.putInt(ABOVE, Math.round(Math.max(0, above) / dp))
			.apply();
		window.update(x(), y(), -1, -1);
	}

	private View pill() {
		LinearLayout l = new Pill();
		l.setOrientation(LinearLayout.VERTICAL);
		l.setGravity(Gravity.CENTER);
		GradientDrawable ground = new GradientDrawable();
		ground.setColor(Shared.Tuning.LIVE_COLOR);
		ground.setCornerRadius(px(Shared.Tuning.LIVE_RADIUS));
		l.setBackground(ground);
		number = text(Shared.Tuning.LIVE_NUMBER);
		l.addView(number);
		TextView unit = text(Shared.Tuning.LIVE_UNIT);
		unit.setText(Shared.Texts.NOTICES_UNIT);
		l.addView(unit);
		return l;
	}

	private TextView text(int size) {
		TextView t = new TextView(c);
		t.setTextColor(Shared.Tuning.LIVE_INK);
		// Its pill has the size of the computers': the letters follow the screen, not the size of the texts.
		t.setTextSize(android.util.TypedValue.COMPLEX_UNIT_DIP, size);
		t.setIncludeFontPadding(false);
		t.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
		return t;
	}

	/** The pill: it follows a finger once it went further than a tap does. */
	private final class Pill extends LinearLayout {

		private final int slop = ViewConfiguration.get(c).getScaledTouchSlop();
		private float fromX, fromY;
		private int x, above;
		private boolean moves;

		Pill() {
			super(c);
			setClickable(true);
		}

		@Override
		public boolean performClick() {
			super.performClick();
			boolean right = x() > farthest() / 2;
			put(right ? px(MARGIN) : farthest(), px(prefs.getInt(ABOVE, MARGIN)));
			return true;
		}

		@Override
		public boolean onTouchEvent(MotionEvent e) {
			float dx = e.getRawX() - fromX,
				dy = e.getRawY() - fromY;
			switch (e.getActionMasked()) {
				case MotionEvent.ACTION_DOWN:
					fromX = e.getRawX();
					fromY = e.getRawY();
					x = x();
					above = px(prefs.getInt(ABOVE, MARGIN));
					moves = false;
					return true;
				case MotionEvent.ACTION_MOVE:
					moves |= Math.hypot(dx, dy) > slop;
					if (moves) put(x + Math.round(dx), above - Math.round(dy));
					return true;
				case MotionEvent.ACTION_UP:
					if (!moves) performClick();
					return true;
				default:
					return true;
			}
		}
	}
}
