package keyboard;

import android.content.Context;
import android.content.SharedPreferences;
import android.media.AudioAttributes;
import android.media.AudioManager;
import android.os.Build;
import android.os.VibrationEffect;
import android.os.Vibrator;
import android.view.HapticFeedbackConstants;
import android.view.View;

/**
 * What the hand and the ear get for a key: the vibration of Android, or one of the user's own strength and length, and
 * a sound. Space, Backspace, Enter and a long press can each be told without looking.
 */
final class Feel {

	/** What happened under the finger; each one stretches and strengthens the user's own vibration by its factors. */
	enum Touch {
		LETTER(1, 1, HapticFeedbackConstants.KEYBOARD_TAP, AudioManager.FX_KEYPRESS_STANDARD),
		SPACE(1.5f, .8f, HapticFeedbackConstants.VIRTUAL_KEY, AudioManager.FX_KEYPRESS_SPACEBAR),
		BACK(.6f, .8f, HapticFeedbackConstants.CLOCK_TICK, AudioManager.FX_KEYPRESS_DELETE),
		ENTER(1.8f, 1.2f, HapticFeedbackConstants.CONTEXT_CLICK, AudioManager.FX_KEYPRESS_RETURN),
		HOLD(2, 1.4f, HapticFeedbackConstants.LONG_PRESS, 0),
		/** A key where an index finger rests: longer than any other, to be told without looking. */
		BUMP(3, 1.4f, HapticFeedbackConstants.LONG_PRESS, AudioManager.FX_KEYPRESS_STANDARD),
		/** One word more or less while a finger slides. */
		STEP(.5f, .7f, HapticFeedbackConstants.CLOCK_TICK, 0);

		final float longer, stronger;
		/** What Android has for it: a vibration, and a sound or 0. */
		final int haptic, effect;

		Touch(float longer, float stronger, int haptic, int effect) {
			this.longer = longer;
			this.stronger = stronger;
			this.haptic = haptic;
			this.effect = effect;
		}

		/** What a key is for the hand. */
		static Touch of(int kind) {
			switch (kind) {
				case Board.SPACE:
					return SPACE;
				case Board.BACK:
				case Board.WORD:
				case Board.DELETE:
				case Board.DELETE_WORD:
					return BACK;
				case Board.ENTER:
					return ENTER;
				default:
					return LETTER;
			}
		}
	}

	static final String VIBRATE = "vibrate",
		KIND = "vibrateKind",
		FORCE = "vibrateForce",
		LENGTH = "vibrateLength",
		APART = "vibrateApart",
		SOUND = "sound",
		SET = "soundSet",
		VOLUME = "soundVolume";
	/** The vibration of Android rather than one set here; the sounds of Android rather than ours. */
	static final String ANDROID = "android";
	private static final int STRONGEST = 255;
	private static final float PERCENT = 100;

	private final View view;
	private final SharedPreferences prefs;
	private Vibrator motor;

	Feel(View view) {
		this.view = view;
		prefs = Store.prefs(view.getContext());
	}

	/** Whether this setting changes what is felt or heard. */
	static boolean concerns(String key) {
		return key != null && (key.startsWith(VIBRATE) || key.startsWith(SOUND));
	}

	/** Has the sounds ready before the first key; nothing when they are off or those of Android. */
	void ready() {
		Sounds.of(view.getContext()).use(set());
	}

	private String set() {
		return prefs.getBoolean(SOUND, Shared.Defaults.SOUND) ? prefs.getString(SET, Shared.Defaults.SOUND_SET) : ANDROID;
	}

	void at(Touch t) {
		if (prefs.getBoolean(SOUND, Shared.Defaults.SOUND)) sound(t, false);
		if (prefs.getBoolean(VIBRATE, Shared.Defaults.VIBRATE)) vibrate(t);
	}

	/** The same from the settings, where a set just chosen is heard as soon as it is made. */
	void tried(Touch t) {
		ready();
		if (prefs.getBoolean(SOUND, Shared.Defaults.SOUND)) sound(t, true);
		if (prefs.getBoolean(VIBRATE, Shared.Defaults.VIBRATE)) vibrate(t);
	}

	private void sound(Touch t, boolean waits) {
		if (t.effect == 0) return;
		float volume = prefs.getInt(VOLUME, Shared.Defaults.SOUND_VOLUME) / PERCENT;
		String set = set();
		if (set.equals(ANDROID)) ((AudioManager) view.getContext().getSystemService(Context.AUDIO_SERVICE)).playSoundEffect(
			t.effect,
			volume
		);
		else Sounds.of(view.getContext()).play(set, t, volume, waits);
	}

	private void vibrate(Touch t) {
		Touch felt =
			prefs.getBoolean(APART, Shared.Defaults.VIBRATE_APART) || t == Touch.HOLD || t == Touch.STEP || t == Touch.BUMP
				? t
				: Touch.LETTER;
		if (prefs.getString(KIND, Shared.Defaults.VIBRATE_KIND).equals(ANDROID)) {
			view.performHapticFeedback(felt.haptic, HapticFeedbackConstants.FLAG_IGNORE_VIEW_SETTING);
			return;
		}
		if (motor == null) motor = motor(view.getContext());
		if (!motor.hasVibrator()) return;
		int[] w = wave(
			felt,
			prefs.getInt(FORCE, Shared.Defaults.VIBRATE_FORCE),
			prefs.getInt(LENGTH, Shared.Defaults.VIBRATE_LENGTH),
			motor.hasAmplitudeControl()
		);
		// As a touch, so that Android's own switch for these vibrations still turns them off.
		motor.vibrate(
			VibrationEffect.createOneShot(w[0], w[1]),
			new AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ASSISTANCE_SONIFICATION).build()
		);
	}

	/**
	 * The user's own vibration: how long in milliseconds, and how strong. A motor that only knows on and off is stronger by
	 * turning longer.
	 */
	static int[] wave(Touch t, int force, int length, boolean graded) {
		float strong = Math.min(1, (force / PERCENT) * t.stronger),
			ms = length * t.longer;
		return graded
			? new int[] { Math.max(1, Math.round(ms)), Math.max(1, Math.round(strong * STRONGEST)) }
			: new int[] { Math.max(1, Math.round(ms * (.5f + strong))), VibrationEffect.DEFAULT_AMPLITUDE };
	}

	/** Whether this device can vibrate at all. */
	static boolean vibrates(Context c) {
		return motor(c).hasVibrator();
	}

	private static Vibrator motor(Context c) {
		return Build.VERSION.SDK_INT >= 31
			? ((android.os.VibratorManager) c.getSystemService(Context.VIBRATOR_MANAGER_SERVICE)).getDefaultVibrator()
			: (Vibrator) c.getSystemService(Context.VIBRATOR_SERVICE);
	}
}
