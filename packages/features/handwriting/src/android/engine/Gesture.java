// packages/features/handwriting/src/android/engine/Gesture.java
package ergopti.handwriting;

/**
 * What a stroke orders instead of writing. Each has a shape that no letter has at that size, so that a sign is never taken
 * for an order: all but the first are read only when the stroke is alone on the area.
 */
public enum Gesture {
	NONE,
	/** A line that goes back and forth over what it strikes out. */
	ERASE,
	/** A wide arch open to the top, « ‿ »: the next word follows the last without a space. */
	JOIN,
	/** A long flat line to the right: a space. */
	SPACE,
	/** Down, then left, as the arrow of the Enter key. */
	ENTER;

	/** How many times a line that strikes out goes across, and how much of its width each time takes. */
	private static final int LEGS = Figures.GESTURE_LEGS;
	private static final double LEG = Figures.GESTURE_LEG;
	/** The least width of each, in widths of the area; and of what strikes out, in its own heights. */
	private static final double ERASED = Figures.GESTURE_ERASED,
		ARCH = Figures.GESTURE_ARCH,
		LINE = Figures.GESTURE_LINE,
		TURNED = Figures.GESTURE_TURNED,
		FLAT_ERASED = Figures.GESTURE_FLAT_ERASED;
	/** How much longer than its two ends a straight line may be, and how much a flat one may rise. */
	private static final double STRAIGHT = Figures.GESTURE_STRAIGHT,
		RISE = Figures.GESTURE_RISE;
	/** The arch: how deep it is in its widths, how uneven its ends are in its heights, and where its bottom is. */
	private static final double SHALLOW = Figures.GESTURE_SHALLOW,
		DEEP = Figures.GESTURE_DEEP,
		UNEVEN = Figures.GESTURE_UNEVEN,
		MIDDLE = Figures.GESTURE_MIDDLE,
		BACK = Figures.GESTURE_BACK;
	/** The arrow: how far each part leans, how high it is in heights of the area, and how wide in its own heights. */
	private static final double LEANS = Figures.GESTURE_LEANS,
		HIGH = Figures.GESTURE_HIGH,
		WIDE = Figures.GESTURE_WIDE;

	/**
	 * @param wide The width of the area, in the unit of the ink.
	 * @param high Its height.
	 */
	public static Gesture of(Ink.Stroke s, double wide, double high) {
		int n = s.size();
		double left = s.x(0),
			right = left,
			top = s.y(0),
			bottom = top,
			length = 0;
		int lowest = 0;
		for (int i = 1; i < n; i++) {
			left = Math.min(left, s.x(i));
			right = Math.max(right, s.x(i));
			top = Math.min(top, s.y(i));
			if (s.y(i) > bottom) {
				bottom = s.y(i);
				lowest = i;
			}
			length += Math.hypot(s.x(i) - s.x(i - 1), s.y(i) - s.y(i - 1));
		}
		double w = right - left,
			h = bottom - top;
		if (w >= ERASED * wide && w >= FLAT_ERASED * h && legs(s, LEG * w) >= LEGS) return ERASE;
		boolean on = goesOn(s, BACK * w);
		if (w >= LINE * wide && h <= RISE * w && on && length <= STRAIGHT * w) return SPACE;
		if (
			w >= ARCH * wide &&
			on &&
			h >= SHALLOW * w &&
			h <= DEEP * w &&
			Math.max(s.y(0), s.y(n - 1)) - top <= UNEVEN * h &&
			s.x(lowest) - left >= MIDDLE * w &&
			right - s.x(lowest) >= MIDDLE * w
		) return JOIN;
		return w >= TURNED * wide && w >= WIDE * h && h >= HIGH * high && turns(s) ? ENTER : NONE;
	}

	/** How many times it goes across, each at least this far. */
	private static int legs(Ink.Stroke s, double least) {
		int r = 0,
			way = 0;
		double end = s.x(0);
		for (int i = 1; i < s.size(); i++) {
			double by = s.x(i) - end;
			if (way != 0 && by * way > 0) end = s.x(i);
			else if (Math.abs(by) >= least) {
				way = by > 0 ? 1 : -1;
				end = s.x(i);
				r++;
			}
		}
		return r;
	}

	/** Whether it only goes to the right. */
	private static boolean goesOn(Ink.Stroke s, double least) {
		double far = s.x(0);
		for (int i = 1; i < s.size(); i++) {
			if (s.x(i) < far - least) return false;
			far = Math.max(far, s.x(i));
		}
		return true;
	}

	/** Whether it goes straight down, then straight to the left. */
	private static boolean turns(Ink.Stroke s) {
		int n = s.size(),
			corner = 0;
		double x = s.x(n - 1) - s.x(0),
			y = s.y(n - 1) - s.y(0),
			most = 0;
		for (int i = 1; i < n; i++) {
			double far = Math.abs(x * (s.y(i) - s.y(0)) - y * (s.x(i) - s.x(0)));
			if (far > most) {
				most = far;
				corner = i;
			}
		}
		if (corner == 0) return false;
		double down = s.y(corner) - s.y(0),
			back = s.x(corner) - s.x(n - 1);
		return (
			down > 0 &&
			back > 0 &&
			Math.abs(s.x(corner) - s.x(0)) <= LEANS * down &&
			Math.abs(s.y(n - 1) - s.y(corner)) <= LEANS * back &&
			straight(s, 0, corner) &&
			straight(s, corner, n - 1)
		);
	}

	private static boolean straight(Ink.Stroke s, int from, int to) {
		double r = 0;
		for (int i = from + 1; i <= to; i++) r += Math.hypot(s.x(i) - s.x(i - 1), s.y(i) - s.y(i - 1));
		return r <= STRAIGHT * Math.hypot(s.x(to) - s.x(from), s.y(to) - s.y(from));
	}
}
