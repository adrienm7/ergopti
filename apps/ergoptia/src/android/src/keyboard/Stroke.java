package keyboard;

/**
 * What one finger did on a big key: a touch, a slide to one of eight sides, a slide out and back, or a circle. It keeps a
 * few sums and no trace, so that a finger that moves costs no memory.
 */
final class Stroke {

	static final int TAP = 0,
		SLIDE = 1,
		RETURN = 2,
		CIRCLE = 3;
	/** The sides, clockwise from the top. */
	static final int SIDES = Shared.Tuning.STROKE_SIDES;
	private static final double SIDE = (2 * Math.PI) / SIDES;
	/** A finger back within this share of its farthest point has returned. */
	private static final float BACK = .45f;
	/** Three quarters of a turn are a circle: a slide out and back turns by a half. */
	private static final double ROUND = 1.5 * Math.PI;
	/** A bend sharper than this is where the finger comes back, not a part of a circle. */
	private static final double SHARP = .6 * Math.PI;
	/** The part of a slide that must be gone before its direction is read again, as a share of it. */
	private static final float STEP = .3f;

	private final float fromX, fromY, least;
	private float x, y, farX, farY, far, stepX, stepY;
	private double way, turned;
	private boolean moving;

	/** @param least How far a slide goes at least, in pixels. */
	Stroke(float x, float y, float least) {
		this.x = fromX = stepX = x;
		this.y = fromY = stepY = y;
		this.least = least;
	}

	void to(float x, float y) {
		this.x = x;
		this.y = y;
		float d = (float) Math.hypot(x - fromX, y - fromY);
		if (d > far) {
			far = d;
			farX = x - fromX;
			farY = y - fromY;
		}
		if (Math.hypot(x - stepX, y - stepY) < STEP * least) return;
		double now = Math.atan2(y - stepY, x - stepX);
		if (moving) {
			double bend = Math.IEEEremainder(now - way, 2 * Math.PI);
			if (Math.abs(bend) < SHARP) turned += bend;
		}
		way = now;
		moving = true;
		stepX = x;
		stepY = y;
	}

	/** Whether the finger went too far for a touch: it no longer waits for a long press. */
	boolean left() {
		return far >= least;
	}

	int kind() {
		if (!left()) return TAP;
		if (Math.abs(turned) >= ROUND) return CIRCLE;
		return Math.hypot(x - fromX, y - fromY) < BACK * far ? RETURN : SLIDE;
	}

	/** Where it goes, in turns of an eighth from the top; not whole, so that a side without a letter gives way to the next. */
	double side() {
		boolean back = kind() == RETURN;
		double angle = Math.atan2(back ? farX : x - fromX, -(back ? farY : y - fromY)) / SIDE;
		return angle < 0 ? angle + SIDES : angle;
	}
}
