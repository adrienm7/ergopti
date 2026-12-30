package keyboard;

import android.animation.ValueAnimator;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.Picture;
import android.graphics.RectF;

/**
 * The short movement of a key that was just struck. It replays the drawing the key already has, so it makes no object and
 * measures no text; it is off until the user asks for one, in power saving, and when Android removes the animations.
 */
final class Motion {

	/** The setting, and its choices, the first one until the user chooses. */
	static final String MOTION = "keyMotion";
	static final String[] MOTIONS = Shared.Choices.KEY_MOTION_ID;
	private static final String FADE = "fade",
		POP = "pop",
		WAVE = "wave";
	/** How long a key moves once its finger has left. */
	static final int LASTS_MS = Shared.Tuning.MOTION_LASTS_MS;
	/** Keys that may move at once: more fingers than that lift within the time of one. */
	private static final int MOST = Shared.Tuning.MOTION_MOST;
	/** How much smaller a key becomes, how strong its color stays, and how far its wave goes, in dp. */
	private static final float SMALLER = .12f,
		STRONG = 150,
		FAR = 9;

	private final Board.Key[] keys = new Board.Key[MOST];
	private final long[] since = new long[MOST];
	private int next;
	private String how = MOTIONS[0];

	/** Follows the setting. */
	void follow(String how) {
		this.how = how;
		stop();
	}

	/** This key was struck and its finger left at this time; `calm` where nothing may move for pleasure alone. */
	void left(Board.Key k, long now, boolean calm) {
		if (how.equals(MOTIONS[0]) || calm || !ValueAnimator.areAnimatorsEnabled()) return;
		keys[next] = k;
		since[next] = now;
		next = (next + 1) % MOST;
	}

	void stop() {
		java.util.Arrays.fill(keys, null);
	}

	/** Whether a key still moves: the view then draws the next frame too. */
	boolean moves(long now) {
		for (int i = 0; i < MOST; i++) {
			if (keys[i] != null && now - since[i] >= LASTS_MS) keys[i] = null;
			if (keys[i] != null) return true;
		}
		return false;
	}

	/** How far the movement of this key is, from 1 when its finger leaves to 0 at rest, slower at its end; 0 for the others. */
	float of(Board.Key k, long now) {
		float most = 0;
		for (int i = 0; i < MOST; i++) if (keys[i] == k) {
			float left = 1 - (now - since[i]) / (float) LASTS_MS;
			most = Math.max(most, left * left);
		}
		return Math.min(1, most);
	}

	/**
	 * The key as it moves, over its own drawing; `r` is where it stands. A key that is no rectangle gives its outline, and
	 * then moves about the middle of that: the one of a slice is at the center of its wheel.
	 */
	void draw(Canvas c, Picture key, RectF r, Path outline, float force, int color, float corner, float dp, Paint p) {
		if (outline != null) outline.computeBounds(r, true);
		if (how.equals(POP)) {
			float size = 1 - SMALLER * force;
			c.save();
			c.scale(size, size, r.centerX(), r.centerY());
			key.draw(c);
			c.restore();
			return;
		}
		key.draw(c);
		if (how.equals(FADE)) {
			p.setColor(Palette.clear(color, Math.round(STRONG * force)));
			if (outline == null) c.drawRoundRect(r, corner, corner, p);
			else c.drawPath(outline, p);
		} else if (how.equals(WAVE)) {
			float by = FAR * dp * (1 - force);
			p.setStyle(Paint.Style.STROKE);
			p.setStrokeWidth(2 * dp * force);
			p.setColor(Palette.clear(color, Math.round(255 * force)));
			if (outline == null) c.drawRoundRect(
				r.left - by,
				r.top - by,
				r.right + by,
				r.bottom + by,
				corner + by,
				corner + by,
				p
			);
			else {
				c.save();
				c.scale(1 + (2 * by) / r.width(), 1 + (2 * by) / r.height(), r.centerX(), r.centerY());
				c.drawPath(outline, p);
				c.restore();
			}
			p.setStyle(Paint.Style.FILL);
		}
	}
}
