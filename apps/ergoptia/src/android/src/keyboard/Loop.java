package keyboard;

/**
 * Follows a finger around the circle where it rests. A loop leaves by one side, turns and comes back: its side and its
 * turn name what it writes. The finger may stay down, so one line holds many of them.
 */
final class Loop {

	/** The radius of the circle, in percent of half the area. */
	static final String REST = "loopRest";
	static final int REST_USUAL = Shared.Tuning.LOOPS_REST_USUAL;
	/** No loop: the finger rests, or turned farther than any letter. */
	static final int NONE = -1;
	static final int SIDES = Shared.Loops.SIDES,
		MOST = Shared.Loops.MOST,
		TURNS = 2 * MOST + 1;
	private static final double SIDE = (2 * Math.PI) / SIDES;
	/** A finger is back a little inside the circle, or trembling on its line would write. */
	private static final float BACK = .85f;
	/** A fast finger is followed in steps of this many radii. */
	private static final float STEP = .125f;

	private final float centerX, centerY, rest;
	private float x, y;
	private boolean out, wrote;
	/** Where it left and where it is, in radians from the top, clockwise; whole turns are counted. */
	private double from, angle;

	Loop(float centerX, float centerY, float rest, float x, float y) {
		this.centerX = centerX;
		this.centerY = centerY;
		this.rest = rest;
		this.x = x;
		this.y = y;
		follow();
	}

	/** The loops ended on the way to a point, each its place among the letters or NONE; empty for most points. */
	int[] to(float toX, float toY) {
		int[] ended = {};
		float fromX = x,
			fromY = y;
		int steps = Math.max(1, (int) Math.ceil(Math.hypot(toX - x, toY - y) / (STEP * rest)));
		for (int i = 1; i <= steps; i++) {
			x = fromX + ((toX - fromX) * i) / steps;
			y = fromY + ((toY - fromY) * i) / steps;
			int before = now();
			if (!follow()) continue;
			wrote = true;
			ended = java.util.Arrays.copyOf(ended, ended.length + 1);
			ended[ended.length - 1] = before;
		}
		return ended;
	}

	/** Whether this point ends a loop. */
	private boolean follow() {
		float dx = x - centerX,
			dy = y - centerY;
		double far = Math.hypot(dx, dy);
		if (out && far < BACK * rest) {
			out = false;
			return true;
		}
		if (!out && far <= rest) return false;
		double here = Math.atan2(dx, -dy);
		if (!out) from = angle = here;
		else angle += Math.IEEEremainder(here - angle, 2 * Math.PI);
		out = true;
		return false;
	}

	private static int side(double angle) {
		return (int) Math.floor(angle / SIDE + .5);
	}

	/** What the finger would write if it came back now. */
	int now() {
		if (!out) return NONE;
		int start = side(from),
			turn = side(angle) - start;
		return Math.abs(turn) > MOST ? NONE : Math.floorMod(start, SIDES) * TURNS + turn + MOST;
	}

	/** Whether it is out of the circle. */
	boolean isOut() {
		return out;
	}

	/** Whether it wrote and is back: lifting it then ends a word. */
	boolean ends() {
		return wrote && !out;
	}
}
