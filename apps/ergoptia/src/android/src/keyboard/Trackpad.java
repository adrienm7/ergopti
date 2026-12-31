package keyboard;

/** A finger that slides moves the cursor: letter by letter along a line, faster when it hurries, then line by line. */
final class Trackpad {

	/** How far the finger slides for one letter, for the first one, and for one line, in dp. */
	private static final int LETTER_DP = Shared.Tuning.KEYBOARD_LETTER_DP,
		FIRST_DP = Shared.Tuning.KEYBOARD_FIRST_DP,
		LINE_DP = Shared.Tuning.KEYBOARD_LINE_DP;
	/** The speed under which each step is one letter, what adds one more to it, in dp by millisecond, and the most of them. */
	private static final float CALM = (float) Shared.Tuning.KEYBOARD_CALM_SPEED,
		HURRIED = (float) Shared.Tuning.KEYBOARD_HURRIED_SPEED;
	private static final int MOST_LETTERS = Shared.Tuning.KEYBOARD_MOST_LETTERS;

	private final float dp;
	/** Whether it also changes of line and follows the speed of the finger. */
	private final boolean far;
	private float x, y;
	private long since;
	/** Whether it moved the cursor: the finger is no tap any more. */
	boolean moved;
	/** What the last slide asks for, below 0 to the left or up. */
	int letters, lines;

	/** A finger landed there, in pixels. */
	Trackpad(float x, float y, long now, float dp, boolean far) {
		this.x = x;
		this.y = y;
		since = now;
		this.dp = dp;
		this.far = far;
	}

	private int along(float x) {
		float by = (x - this.x) / dp;
		return moved || Math.abs(by) > FIRST_DP ? (int) (by / LETTER_DP) : 0;
	}

	private int down(float y) {
		return far ? (int) ((y - this.y) / (LINE_DP * dp)) : 0;
	}

	/** Whether the finger went far enough to move the cursor. */
	boolean goes(float x, float y) {
		return along(x) != 0 || down(y) != 0;
	}

	/** The finger is here now. */
	void to(float x, float y, long now) {
		int by = along(x);
		lines = by == 0 ? down(y) : 0;
		moved = true;
		// What the finger drifts on one side is forgotten as soon as it goes on along the other.
		this.x = lines == 0 ? this.x + by * LETTER_DP * dp : x;
		this.y = lines == 0 ? y : this.y + lines * LINE_DP * dp;
		letters = far ? by * hurried(Math.abs(by) * LETTER_DP, now - since) : by;
		since = now;
	}

	/** How many letters one step is worth, for a finger that went so many dp in so many milliseconds. */
	static int hurried(int far, long ms) {
		if (ms <= 0) return 1;
		return Math.min(MOST_LETTERS, 1 + (int) (Math.max(0, (float) far / ms - CALM) / HURRIED));
	}
}
