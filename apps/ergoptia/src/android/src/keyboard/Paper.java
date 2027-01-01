package keyboard;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.RectF;
import android.graphics.drawable.Drawable;
import android.view.MotionEvent;
import android.view.View;
import ergopti.handwriting.Gesture;
import ergopti.handwriting.Ink;
import java.util.ArrayList;
import java.util.List;

/**
 * Where a pen or a finger writes. The ink follows the pen without waiting for the next frame of the screen, and stays
 * until the pause that ends a word. A palm writes nothing, and once a pen wrote, no finger does.
 */
final class Paper extends View {

	interface Host {
		/** The pen touches: what was about to be read goes on. */
		void begins();
		/** The pen left. */
		void ends();
		/** A stroke alone on the paper that orders something. */
		void asks(Gesture g);
	}

	/** Points nearer than this to the one before tell nothing, and how wide the ink is, in dp. */
	private static final float NEAR = Shared.Tuning.HANDWRITING_NEAR,
		WIDE = Shared.Tuning.HANDWRITING_WIDE;
	/** Where the line to write on is, from the top. */
	private static final float LINE = Shared.Tuning.HANDWRITING_LINE;
	private static final float HINT_SP = Shared.Tuning.HANDWRITING_HINT;

	/** A stroke, and its line on the screen. */
	private static final class Drawn {

		final Ink.Stroke stroke;
		final Path line = new Path();
		private float x, y;

		Drawn(boolean pen, float x, float y) {
			stroke = new Ink.Stroke(pen);
			stroke.add(x, y);
			line.moveTo(x, y);
			// A dot is a line too short to be drawn without its round ends.
			line.lineTo(x + 1, y);
			this.x = x;
			this.y = y;
		}

		void to(float x, float y, float near) {
			if (Math.hypot(x - this.x, y - this.y) < near) return;
			stroke.add(x, y);
			line.lineTo(x, y);
			this.x = x;
			this.y = y;
		}

		RectF box() {
			RectF r = new RectF();
			line.computeBounds(r, true);
			return r;
		}
	}

	private final Host host;
	private final float dp;
	private final Paint ink = new Paint(Paint.ANTI_ALIAS_FLAG),
		rule = new Paint(),
		hint = new Paint(Paint.ANTI_ALIAS_FLAG);
	private final String shown;
	private final List<Drawn> all = new ArrayList<Drawn>();
	private Drawn now;
	private int finger = -1;
	private boolean penned;

	/** @param shown What the empty paper says. */
	Paper(Context c, Palette colors, Drawable ground, String shown, Host host) {
		super(c);
		this.host = host;
		this.shown = shown;
		dp = getResources().getDisplayMetrics().density;
		setBackground(ground);
		ink.setStyle(Paint.Style.STROKE);
		ink.setStrokeCap(Paint.Cap.ROUND);
		ink.setStrokeJoin(Paint.Join.ROUND);
		ink.setStrokeWidth(WIDE * dp);
		ink.setColor(Palette.readable(colors.ink, colors.key, Palette.TEXT));
		rule.setColor(Palette.readable(colors.dim, colors.key, Palette.SIGN));
		rule.setStrokeWidth(dp);
		hint.setColor(Palette.readable(colors.dim, colors.key, Palette.TEXT));
		hint.setTextSize(HINT_SP * getResources().getDisplayMetrics().scaledDensity);
		hint.setTextAlign(Paint.Align.CENTER);
		setContentDescription(shown);
	}

	boolean wet() {
		return !all.isEmpty();
	}

	/** Gives what is written, and leaves the paper white. */
	Ink take() {
		Ink r = new Ink();
		for (Drawn d : all) r.add(d.stroke);
		dry();
		return r;
	}

	void dry() {
		all.clear();
		now = null;
		finger = -1;
		invalidate();
	}

	/** A tap is a dot of the ink, never a press. */
	@android.annotation.SuppressLint("ClickableViewAccessibility")
	@Override
	public boolean onTouchEvent(MotionEvent e) {
		int i = e.getActionIndex();
		switch (e.getActionMasked()) {
			case MotionEvent.ACTION_DOWN:
			case MotionEvent.ACTION_POINTER_DOWN:
				begins(e, i);
				break;
			case MotionEvent.ACTION_MOVE:
				goes(e);
				break;
			case MotionEvent.ACTION_UP:
			case MotionEvent.ACTION_POINTER_UP:
				if (e.getPointerId(i) != finger) break;
				if (Palm.takenBack(e)) lost();
				else {
					now.to(e.getX(i), e.getY(i), NEAR * dp);
					ends();
				}
				break;
			case MotionEvent.ACTION_CANCEL:
				if (now != null) lost();
				break;
			default:
				break;
		}
		return true;
	}

	private static boolean pen(MotionEvent e, int i) {
		int tool = e.getToolType(i);
		return tool == MotionEvent.TOOL_TYPE_STYLUS || tool == MotionEvent.TOOL_TYPE_ERASER;
	}

	private void begins(MotionEvent e, int i) {
		boolean pen = pen(e, i);
		// The hand rests on the paper before the pen, which then takes its place.
		if (pen && now != null && !now.stroke.pen) lost();
		if (now != null || (penned && !pen) || refused(e, i)) return;
		penned |= pen;
		// Every move at once, not one group at each frame.
		requestUnbufferedDispatch(e);
		getParent().requestDisallowInterceptTouchEvent(true);
		finger = e.getPointerId(i);
		now = new Drawn(pen, e.getX(i), e.getY(i));
		all.add(now);
		host.begins();
		invalidate();
	}

	private boolean refused(MotionEvent e, int i) {
		return !pen(e, i) && Palm.refuses(Store.prefs(getContext()), e, i, getWidth(), getResources().getDisplayMetrics());
	}

	private void goes(MotionEvent e) {
		int i = finger < 0 ? -1 : e.findPointerIndex(finger);
		if (i < 0) return;
		if (refused(e, i)) {
			lost();
			return;
		}
		for (int h = 0; h < e.getHistorySize(); h++) now.to(e.getHistoricalX(i, h), e.getHistoricalY(i, h), NEAR * dp);
		now.to(e.getX(i), e.getY(i), NEAR * dp);
		invalidate();
	}

	/** It was a palm. */
	private void lost() {
		all.remove(now);
		now = null;
		finger = -1;
		host.ends();
		invalidate();
	}

	private void ends() {
		Drawn d = now;
		now = null;
		finger = -1;
		Gesture g = Gesture.of(d.stroke, getWidth(), getHeight());
		boolean alone = all.size() == 1;
		if (g == Gesture.ERASE && !alone && struck(d)) g = Gesture.NONE;
		else if (g != Gesture.NONE && alone) {
			dry();
			host.asks(g);
		}
		host.ends();
		invalidate();
	}

	/**
	 * Takes away what a stroke covers, with the accents and the dots over it, and the stroke; false when it crosses
	 * nothing, and is writing.
	 */
	private boolean struck(Drawn by) {
		List<Drawn> under = new ArrayList<Drawn>();
		RectF over = by.box();
		boolean crosses = false;
		for (Drawn d : all) {
			RectF box = d.box();
			if (d == by || box.centerX() < over.left || box.centerX() > over.right) continue;
			under.add(d);
			crosses |= box.bottom >= over.top && box.top <= over.bottom;
		}
		if (!crosses) return false;
		all.removeAll(under);
		all.remove(by);
		return true;
	}

	@Override
	protected void onDraw(Canvas c) {
		float side = LINE * getHeight(),
			in = 2 * WIDE * dp;
		c.drawLine(in, side, getWidth() - in, side, rule);
		if (all.isEmpty()) c.drawText(shown, getWidth() / 2f, side - in, hint);
		for (Drawn d : all) c.drawPath(d.line, ink);
	}
}
