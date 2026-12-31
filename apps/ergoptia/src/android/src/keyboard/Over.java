package keyboard;

import android.content.SharedPreferences;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.Comparator;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/**
 * What stands small over a letter and a slide up writes: the digits on the first row, once their own row is given back
 * to the screen, and the common signs on the two others.
 */
final class Over {

	static final String DIGITS = "digitsOver",
		SIGNS = "signsOver";

	/** What a slide writes, in the order of the layers of a key, then what stands over it. */
	private enum Writes {
		KEY,
		SHIFT,
		ALTGR,
		SIGN,
	}

	static final int SHIFT = Writes.SHIFT.ordinal(),
		ALTGR = Writes.ALTGR.ordinal(),
		SIGN = Writes.SIGN.ordinal();

	private Over() {}

	static boolean digits(SharedPreferences p) {
		return p.getBoolean(DIGITS, Shared.Defaults.DIGITS_OVER);
	}

	/**
	 * What stands over the keys of a board, by the code of each: a row of letters takes its signs from the left, in the
	 * order it is drawn, so that « ( » and « ) » stay side by side on every layout.
	 */
	static Map<String, String> of(List<Board.Key> keys, boolean digits, boolean signs) {
		Map<String, String> over = new HashMap<String, String>();
		if (digits) fill(over, keys, Board.R1, Shared.Tuning.OVER_DIGITS);
		if (signs) fill(over, keys, Board.R2, Shared.Tuning.OVER_HOME);
		if (signs) fill(over, keys, Board.R3, Shared.Tuning.OVER_LOWER);
		return over;
	}

	private static void fill(Map<String, String> over, List<Board.Key> keys, String[] row, String[] signs) {
		// The last key of a long row goes where the user wants it, and would push the signs of the others aside.
		List<String> codes = Arrays.asList(row).subList(0, Math.min(row.length, Shared.Tuning.OVER_COLUMNS));
		List<Board.Key> drawn = new ArrayList<Board.Key>();
		for (Board.Key k : keys) if (k.kind == Board.CHAR && codes.contains(k.code)) drawn.add(k);
		Collections.sort(
			drawn,
			new Comparator<Board.Key>() {
				public int compare(Board.Key a, Board.Key b) {
					return Float.compare(a.x, b.x);
				}
			}
		);
		for (int i = 0; i < Math.min(signs.length, drawn.size()); i++) over.put(drawn.get(i).code, signs[i]);
	}

	/**
	 * Whether a finger that may draw a word goes straight up from the first row instead: nothing is above it to spell.
	 * @param x Where it went, in keys from where it fell, as `y`.
	 */
	static boolean rises(String code, float[] x, float[] y) {
		if (!Arrays.asList(Board.R1).contains(code)) return false;
		for (int i = 0; i < x.length; i++) if (
			Math.abs(x[i]) > Shared.Tuning.OVER_STRAIGHT || y[i] > Shared.Tuning.OVER_RISE
		) return false;
		return y[y.length - 1] < -Shared.Tuning.OVER_RISE;
	}

	/** The layer a slide opens, or SIGN. The capital that a sign takes the place of moves down, where AltGr has nothing. */
	static int slide(boolean up, boolean over, boolean altgr) {
		return up ? (over ? SIGN : SHIFT) : over && !altgr ? SHIFT : ALTGR;
	}
}
