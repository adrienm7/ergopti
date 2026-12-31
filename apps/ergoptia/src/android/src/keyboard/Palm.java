package keyboard;

import android.content.SharedPreferences;
import android.util.DisplayMetrics;
import android.view.MotionEvent;

/**
 * Tells a palm, or the side of the hand that holds the phone, from a finger. Only what no finger does counts: a key that
 * is not written harms more than one written in excess. A screen that gives no size of the touches refuses nothing.
 */
final class Palm {

	static final String ON = "palm";
	/** The longest side of a touch that no finger has, even flat; and of one that wraps the edge of the screen, in mm. */
	private static final float LONGEST = 26,
		GRIP = 15;
	/** How close to the edge the hand that holds the phone touches, in mm, and how many times longer than wide. */
	private static final float EDGE = 2.5f,
		THIN = 2;
	private static final float INCH = 25.4f;
	/** Android itself took this finger back (MotionEvent.FLAG_CANCELED, named since its version 13). */
	private static final int TAKEN_BACK = 0x20;

	private Palm() {}

	static boolean refuses(SharedPreferences p, MotionEvent e, int i, float width, DisplayMetrics m) {
		return (
			palm(e.getTouchMajor(i), e.getTouchMinor(i), e.getX(i), width, INCH / m.xdpi) &&
			p.getBoolean(ON, Shared.Defaults.PALM)
		);
	}

	/** Whether this is no finger; every length in pixels, and how many mm one makes. */
	static boolean palm(float major, float minor, float x, float width, float mm) {
		if (major * mm >= LONGEST) return true;
		boolean edge = Math.min(x, width - x) * mm < EDGE;
		return edge && major * mm >= GRIP && major >= THIN * minor;
	}

	/** Whether the finger that lifts was found to be a palm by Android. */
	static boolean takenBack(MotionEvent e) {
		return (e.getFlags() & TAKEN_BACK) != 0;
	}
}
