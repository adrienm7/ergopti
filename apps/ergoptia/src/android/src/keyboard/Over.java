package keyboard;

import android.content.SharedPreferences;
import java.util.Arrays;

/**
 * What stands small over a letter and a slide up writes: the digits on the first row, once their own row is given back
 * to the screen, and the common signs on the two others.
 */
final class Over {

	static final String DIGITS = "digitsOver",
		SIGNS = "signsOver";
	/** What a slide writes, after the layers of the key: 1 for Shift and 2 for AltGr. */
	static final int SHIFT = 1,
		ALTGR = 2,
		SIGN = 3;

	private Over() {}

	static boolean digits(SharedPreferences p) {
		return p.getBoolean(DIGITS, Shared.Defaults.DIGITS_OVER);
	}

	/** What stands over the key at this place, or null. */
	static String of(String code, boolean digits, boolean signs) {
		int at = Arrays.asList(Shared.Tuning.OVER_DIGIT_KEYS).indexOf(code);
		if (at >= 0) return digits ? Shared.Tuning.OVER_DIGITS[at] : null;
		at = signs ? Arrays.asList(Shared.Tuning.OVER_SIGN_KEYS).indexOf(code) : -1;
		return at < 0 ? null : Shared.Tuning.OVER_SIGNS[at];
	}

	/**
	 * Whether a finger that may draw a word goes straight up from the first row instead: nothing is above it to spell.
	 * @param x Where it went, in keys from where it fell, as `y`.
	 */
	static boolean rises(String code, float[] x, float[] y) {
		if (!Arrays.asList(Shared.Tuning.OVER_DIGIT_KEYS).contains(code)) return false;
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
