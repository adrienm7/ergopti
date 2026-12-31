package keyboard;

import android.content.Context;
import android.content.SharedPreferences;
import android.media.AudioManager;
import android.os.SystemClock;
import android.view.accessibility.AccessibilityManager;

/** What stands in the place of the letters when the keyboard comes, by the choice of the user (opening.cases.json). */
final class Opens {

	/** The setting, and the panel used last. */
	static final String WITH = "openWith",
		LAST = "lastPanel";
	static final String LETTERS = "letters",
		DICTATION = "dictation",
		EMOJIS = "emojis",
		CLIPS = "clips";
	private static final String AS_LAST = "last";

	/** Why the letters come all the same. */
	static final class Moment {

		/** The application opened it; the field takes no sentence; a hardware keyboard is there; the same field, seconds after. */
		boolean untouched, other, keyboard, again;
		/** Something else holds the microphone; the keyboard may not listen. */
		boolean busy, refused;
	}

	/** When the field was touched last, whether this opening is settled, and what was left when. */
	private long touchedAt = NEVER,
		shownAt,
		leftAt = NEVER;
	private boolean settled = true;
	private String here = "",
		left = "";
	private static final long NEVER = Long.MIN_VALUE / 2;

	/** What to show for this choice. */
	static String panel(String chosen, String last, Moment m) {
		String p = chosen.equals(AS_LAST) ? last : chosen;
		if (m.untouched || m.other || m.keyboard || m.again) return LETTERS;
		return p.equals(DICTATION) && (m.busy || m.refused) ? LETTERS : p;
	}

	/** Whether a call or another application listens. */
	static boolean busy(Context c) {
		AudioManager a = (AudioManager) c.getSystemService(Context.AUDIO_SERVICE);
		return a.getMode() != AudioManager.MODE_NORMAL || !a.getActiveRecordingConfigurations().isEmpty();
	}

	/** Whether a screen reader speaks: what it says of the field must not be dictated. */
	static boolean read(Context c) {
		return ((AccessibilityManager) c.getSystemService(Context.ACCESSIBILITY_SERVICE)).isTouchExplorationEnabled();
	}

	/** The keyboard stands over this field. */
	void shown(String field) {
		if (!field.equals(here)) settled = false;
		here = field;
		if (!settled) shownAt = SystemClock.elapsedRealtime();
	}

	/** The user touched the field: Android says so a little before the keyboard comes, or a little after. */
	void touched() {
		touchedAt = SystemClock.elapsedRealtime();
	}

	/** Whether this opening is still to be settled, and a touch asked for it. */
	boolean asks() {
		return !settled && Math.abs(touchedAt - shownAt) < Shared.Tuning.OPENING_TOUCH_MS;
	}

	/** Settles this opening; whether the user only comes back to the field left just before. */
	boolean settle() {
		settled = true;
		return here.equals(left) && SystemClock.elapsedRealtime() - leftAt < Shared.Tuning.OPENING_AGAIN_MS;
	}

	/** The keyboard goes. */
	void left() {
		left = here;
		leftAt = SystemClock.elapsedRealtime();
		here = "";
	}

	static void used(SharedPreferences p, String panel) {
		p.edit().putString(LAST, panel).apply();
	}
}
