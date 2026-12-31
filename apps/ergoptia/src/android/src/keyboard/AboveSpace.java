package keyboard;

import android.graphics.RectF;
import java.util.ArrayList;
import java.util.List;

/**
 * The keyboards shown above a space bar held still: the finger slides up to one, and lifts there. Each row stands where
 * the finger has to be for it, so that nothing has to be learned.
 */
final class AboveSpace {

	/** The row of the finger, or -1 while it is on the space bar. */
	int at = -1;
	/** Whether it went up once: back on the space bar, it then changes its mind and writes nothing. */
	boolean left;
	final List<RectF> rows = new ArrayList<RectF>();
	final List<String> names;
	private final OwnKeyboards.Above above;
	private final float from, key;

	/** How many rows fit over a space bar whose middle is at `from`, with keys this high. */
	static int room(float from, float key) {
		return (int) ((from / key - Shared.Keyboards.RISE) / Shared.Keyboards.ROW);
	}

	/**
	 * @param names What each row says, that of the whole list last.
	 * @param space The space bar.
	 * @param key How high a key is.
	 * @param left The left of the rows, and `right` theirs.
	 */
	AboveSpace(OwnKeyboards.Above above, List<String> names, RectF space, float key, float left, float right) {
		this.above = above;
		this.names = names;
		this.key = key;
		from = space.centerY();
		for (int i = 0; i < names.size(); i++) {
			float bottom = from - (float) (Shared.Keyboards.RISE + Shared.Keyboards.ROW * i) * key;
			rows.add(new RectF(left, bottom - (float) Shared.Keyboards.ROW * key, right, bottom));
		}
	}

	/** Follows the finger; whether it is on another row. */
	boolean to(float y) {
		int now = OwnKeyboards.row((from - y) / key, rows.size());
		if (now == at) return false;
		at = now;
		left |= now >= 0;
		return true;
	}

	/** The keyboard of the row, or null for the whole list. */
	OwnKeyboards.One chosen() {
		return at < above.shown.size() ? above.shown.get(at) : null;
	}
}
