package keyboard;

import android.content.Context;
import android.content.SharedPreferences;
import android.media.AudioAttributes;
import android.media.AudioManager;
import android.os.Build;
import android.os.SystemClock;
import android.os.VibrationEffect;
import android.os.Vibrator;
import android.provider.Settings;
import android.view.HapticFeedbackConstants;
import android.view.View;
import java.util.Map;
import java.util.Set;
import java.util.TreeSet;

/**
 * What the hand and the ear get for each event of the shared data (Shared.Happens): the vibration of Android, one of the
 * user's own strength and length, or a rhythm; and a sound. Of several events at one moment, the first of the list alone.
 */
final class Feel {

	static final String VIBRATE = "vibrate",
		KIND = "vibrateKind",
		FORCE = "vibrateForce",
		LENGTH = "vibrateLength",
		APART = "vibrateApart",
		FELT = "vibrate_events",
		FOLLOWS = "vibrate_follow",
		PATTERNS = "vibration_patterns",
		SOUND = "sound",
		SET = "soundSet",
		VOLUME = "soundVolume",
		PITCH = "sound_pitch",
		VARIATION = "sound_variation",
		HEARD = "sound_events",
		HEARD_FOLLOWS = "sound_follow",
		CALLS = "sound_calls";
	/** The vibration of Android rather than one set here; the sounds of Android rather than ours; one of the user's own. */
	static final String ANDROID = Shared.Feedback.SOUNDS_PHONE,
		OWN = Shared.Feedback.SOUNDS_OWN;
	/** What Android has for each kind of press of the shared data: a vibration, and a sound or 0. */
	private static final int[] HAPTICS = {
			HapticFeedbackConstants.KEYBOARD_TAP,
			HapticFeedbackConstants.VIRTUAL_KEY,
			HapticFeedbackConstants.CLOCK_TICK,
			HapticFeedbackConstants.CONTEXT_CLICK,
			HapticFeedbackConstants.LONG_PRESS,
			HapticFeedbackConstants.CLOCK_TICK,
		},
		EFFECTS = {
			AudioManager.FX_KEYPRESS_STANDARD,
			AudioManager.FX_KEYPRESS_SPACEBAR,
			AudioManager.FX_KEYPRESS_DELETE,
			AudioManager.FX_KEYPRESS_RETURN,
		};
	private static final int LETTER = 0,
		/** From this kind of press on, one is felt apart whatever the user chose: it says that something else was done. */
		APART_FROM = 4;
	private static final float PERCENT = Shared.Feedback.LIMITS_MOST_FORCE;
	/** How long the answer of Android about calls and its own touch sounds holds, in milliseconds. */
	private static final long ASKED = Shared.Feedback.DEVICES_ASKS;

	private final View view;
	private final SharedPreferences prefs;
	private Vibrator motor;
	private final Choices.Meeting hand = new Choices.Meeting(),
		ear = new Choices.Meeting();
	/** Whether the field hides what is typed: every key is then alike, and nothing else is told. */
	boolean secret;
	/** How many letters the word has, for a sound that climbs with it. */
	private int step;
	/** What was stored when these were last read, which nearly every key finds unchanged. */
	private String feltText, heardText, ownText;
	private Map<String, String> felt, heard, own;
	private long asked = -ASKED;
	private boolean mute;

	Feel(View view) {
		this.view = view;
		prefs = Store.prefs(view.getContext());
	}

	/** Whether this setting changes what is felt or heard. */
	static boolean concerns(String key) {
		return key != null && (key.startsWith(VIBRATE) || key.startsWith(SOUND) || key.equals(PATTERNS));
	}

	/** What the user chose for each event, for the hand (FELT) or for the ear (HEARD). */
	static Map<String, String> choices(SharedPreferences p, String side) {
		return Choices.read(
			side.equals(FELT)
				? p.getString(FELT, Shared.Defaults.VIBRATE_EVENTS)
				: p.getString(HEARD, Shared.Defaults.SOUND_EVENTS)
		);
	}

	/** Has the sounds ready before the first key; nothing when they are off or those of Android. */
	void ready() {
		read();
		Set<String> all = new TreeSet<String>();
		boolean on = prefs.getBoolean(SOUND, Shared.Defaults.SOUND);
		for (int i = 0; on && i < Shared.Feedback.EVENTS_ID.length; i++) {
			String voice = voice(i);
			if (!voice.equals(Choices.NONE) && !voice.equals(ANDROID)) all.add(Sounds.key(voice, role(i)));
		}
		Sounds.of(view.getContext()).use(all);
	}

	private void read() {
		String f = prefs.getString(FELT, Shared.Defaults.VIBRATE_EVENTS),
			h = prefs.getString(HEARD, Shared.Defaults.SOUND_EVENTS),
			o = prefs.getString(PATTERNS, Shared.Defaults.VIBRATION_PATTERNS);
		if (!f.equals(feltText)) felt = Choices.read((feltText = f));
		if (!h.equals(heardText)) heard = Choices.read((heardText = h));
		if (!o.equals(ownText)) own = Choices.read((ownText = o));
	}

	private final Choices.Exists rhythms = new Choices.Exists() {
			public boolean has(String id) {
				return rhythm(id) != null;
			}
		},
		voices = new Choices.Exists() {
			public boolean has(String id) {
				return Sounds.exists(view.getContext(), id);
			}
		};

	/** The user's own rhythms, as they are kept. */
	Map<String, String> own() {
		read();
		return new java.util.TreeMap<String, String>(own);
	}

	/** The rhythm of this name, or null. */
	Rhythm named(String id) {
		read();
		return rhythm(id);
	}

	/** A ready-made rhythm, or one of the user's; null for neither. */
	private Rhythm rhythm(String id) {
		Rhythm r = Rhythm.ready(id);
		return r != null || !own.containsKey(id) ? r : Rhythm.read(own.get(id));
	}

	/** The kind of press an event is, or -1 when it usually is none. */
	static int base(int event) {
		String base = Shared.Feedback.EVENTS_BASE[event];
		for (int i = 0; i < Shared.Feedback.BASES_ID.length; i++) if (Shared.Feedback.BASES_ID[i].equals(base)) return i;
		return -1;
	}

	/** The rhythm an event gives: what the keys have, the name of one, or NONE. */
	private String rhythm(int event) {
		String first = Shared.Feedback.EVENTS_FIRST[event];
		return Choices.of(felt, event, base(event) >= 0 ? Choices.MAIN : first.isEmpty() ? Choices.NONE : first, rhythms);
	}

	private static boolean sounds(int event) {
		int base = base(event);
		return base >= 0 && Shared.Feedback.BASES_HEARD[base];
	}

	private static String role(int event) {
		return Shared.Feedback.EVENTS_ROLE[event];
	}

	/** The voice an event speaks with: the one of the keys, one of its own, or NONE. */
	private String voice(int event) {
		String v = Choices.of(heard, event, sounds(event) ? Choices.MAIN : Choices.NONE, voices);
		if (!v.equals(Choices.MAIN)) return v;
		String set = prefs.getString(SET, Shared.Defaults.SOUND_SET);
		// A sound of the user's own whose file is gone leaves its place to those of the phone.
		return set.equals(ANDROID) || Sounds.exists(view.getContext(), set) ? set : ANDROID;
	}

	/** Something happened. */
	void at(int event) {
		at(event, 0);
	}

	/** The same for a key, at this place of its row, from 0 to 1: some sounds are notes. */
	void at(int event, float place) {
		if (secret) {
			if (!Shared.Feedback.EVENTS_KEY[event]) return;
			event = Shared.Happens.LETTER;
			place = 0;
		}
		read();
		long now = SystemClock.uptimeMillis();
		if (prefs.getBoolean(SOUND, Shared.Defaults.SOUND)) {
			String voice = voice(event);
			if (!voice.equals(Choices.NONE) && ear.takes(event, now) && !muted(now)) sound(
				voice,
				role(event),
				place,
				step,
				false
			);
			step = secret ? 0 : Timbre.climbed(step, event);
		}
		if (prefs.getBoolean(VIBRATE, Shared.Defaults.VIBRATE)) {
			String rhythm = rhythm(event);
			if (!rhythm.equals(Choices.NONE) && hand.takes(event, now)) vibrate(event, rhythm);
		}
	}

	/** The same from the settings, where a sound just chosen is heard as soon as it is made. */
	void tried(int event) {
		ready();
		if (prefs.getBoolean(SOUND, Shared.Defaults.SOUND)) {
			String voice = voice(event);
			if (!voice.equals(Choices.NONE)) sound(voice, role(event), 0, 0, true);
		}
		if (prefs.getBoolean(VIBRATE, Shared.Defaults.VIBRATE)) {
			String rhythm = rhythm(event);
			if (!rhythm.equals(Choices.NONE)) vibrate(event, rhythm);
		}
	}

	/** Lets one voice be heard, chosen or not. */
	void listen(String voice, int event) {
		Sounds.of(view.getContext()).also(Sounds.key(voice, role(event)));
		sound(voice, role(event), 0, 0, true);
	}

	/** Whether a call goes on, or Android itself makes no sound for a touch, for who wants the keyboard to follow. */
	private boolean muted(long now) {
		if (now - asked < ASKED) return mute;
		asked = now;
		mute = false;
		if (prefs.getBoolean(CALLS, Shared.Defaults.SOUND_CALLS)) {
			int mode = audio().getMode();
			mute = mode == AudioManager.MODE_IN_CALL || mode == AudioManager.MODE_IN_COMMUNICATION;
		}
		if (prefs.getBoolean(HEARD_FOLLOWS, Shared.Defaults.SOUND_FOLLOW)) mute |=
			Settings.System.getInt(view.getContext().getContentResolver(), Settings.System.SOUND_EFFECTS_ENABLED, 1) == 0;
		return mute;
	}

	private AudioManager audio() {
		return (AudioManager) view.getContext().getSystemService(Context.AUDIO_SERVICE);
	}

	private void sound(String voice, String role, float place, int step, boolean waits) {
		float volume = prefs.getInt(VOLUME, Shared.Defaults.SOUND_VOLUME) / PERCENT;
		if (voice.equals(ANDROID)) {
			for (int i = 0; i < EFFECTS.length; i++) if (Shared.Feedback.ROLES_ID[i].equals(role)) audio().playSoundEffect(
				EFFECTS[i],
				volume
			);
			return;
		}
		Sounds.of(view.getContext()).play(
			Sounds.key(voice, role),
			place,
			step,
			volume,
			prefs.getInt(PITCH, Shared.Defaults.SOUND_PITCH) / PERCENT,
			prefs.getInt(VARIATION, Shared.Defaults.SOUND_VARIATION) / PERCENT,
			waits
		);
	}

	private void vibrate(int event, String rhythm) {
		if (!rhythm.equals(Choices.MAIN)) {
			vibrate(rhythm(rhythm));
			return;
		}
		int kind = Math.max(LETTER, base(event));
		if (kind < APART_FROM && !prefs.getBoolean(APART, Shared.Defaults.VIBRATE_APART)) kind = LETTER;
		if (prefs.getString(KIND, Shared.Defaults.VIBRATE_KIND).equals(ANDROID)) {
			view.performHapticFeedback(HAPTICS[kind], HapticFeedbackConstants.FLAG_IGNORE_VIEW_SETTING);
			return;
		}
		if (!motor().hasVibrator()) return;
		int[] w = wave(kind, force(), prefs.getInt(LENGTH, Shared.Defaults.VIBRATE_LENGTH), motor().hasAmplitudeControl());
		turn(VibrationEffect.createOneShot(w[0], w[1]));
	}

	private int force() {
		return prefs.getInt(FORCE, Shared.Defaults.VIBRATE_FORCE);
	}

	/** Lets a rhythm be felt now, as strong as the user wants them all. */
	void vibrate(Rhythm r) {
		if (!motor().hasVibrator()) return;
		VibrationEffect ready = crisp(r);
		if (ready != null) turn(ready);
		else if (motor().hasAmplitudeControl()) {
			int[][] w = r.graded(force());
			long[] times = new long[w[0].length];
			for (int i = 0; i < times.length; i++) times[i] = w[0][i];
			turn(VibrationEffect.createWaveform(times, w[1], -1));
		} else turn(VibrationEffect.createWaveform(r.plain(force()), -1));
	}

	/** The rhythm in the ready effects of the motor, sharper than any length; null where one of them is missing. */
	private VibrationEffect crisp(Rhythm r) {
		if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R || r.crisp.length == 0) return null;
		int[] all = new int[r.crisp.length];
		for (int i = 0; i < all.length; i++) all[i] = r.crisp[i].equals("tick") // system-api: the names of the shared data
			? VibrationEffect.Composition.PRIMITIVE_TICK
			: r.crisp[i].equals("click")
				? VibrationEffect.Composition.PRIMITIVE_CLICK
				: VibrationEffect.Composition.PRIMITIVE_THUD;
		if (!motor().areAllPrimitivesSupported(all)) return null;
		VibrationEffect.Composition c = VibrationEffect.startComposition();
		for (int i = 0; i < all.length; i++) c.addPrimitive(
			all[i],
			(r.moments[i][0] * force()) / (PERCENT * PERCENT),
			r.moments[i][1]
		);
		return c.compose();
	}

	/** As a touch, so that Android's own switch for these vibrations still turns them off, unless the user wants them anyway. */
	private void turn(VibrationEffect e) {
		motor().vibrate(
			e,
			new AudioAttributes.Builder()
				.setUsage(
					prefs.getBoolean(FOLLOWS, Shared.Defaults.VIBRATE_FOLLOW)
						? AudioAttributes.USAGE_ASSISTANCE_SONIFICATION
						: AudioAttributes.USAGE_ASSISTANCE_ACCESSIBILITY
				)
				.build()
		);
	}

	/**
	 * The user's own vibration: how long in milliseconds, and how strong. A motor that only knows on and off is stronger by
	 * turning longer.
	 */
	static int[] wave(int kind, int force, int length, boolean graded) {
		float strong = Math.min(1, (force / PERCENT) * Shared.Feedback.BASES_STRONGER[kind]),
			ms = length * Shared.Feedback.BASES_LONGER[kind];
		return graded
			? new int[] { Math.max(1, Math.round(ms)), Math.max(1, Math.round(strong * Rhythm.STRONGEST)) }
			: new int[] {
					Math.max(1, Math.round(ms * (Shared.Feedback.DEVICES_LEAST + strong))),
					VibrationEffect.DEFAULT_AMPLITUDE,
				};
	}

	/** Whether this device can vibrate at all, and whether it knows more than on and off. */
	static boolean vibrates(Context c) {
		return motor(c).hasVibrator();
	}

	static boolean grades(Context c) {
		return motor(c).hasAmplitudeControl();
	}

	private Vibrator motor() {
		if (motor == null) motor = motor(view.getContext());
		return motor;
	}

	private static Vibrator motor(Context c) {
		return Build.VERSION.SDK_INT >= 31
			? ((android.os.VibratorManager) c.getSystemService(Context.VIBRATOR_MANAGER_SERVICE)).getDefaultVibrator()
			: (Vibrator) c.getSystemService(Context.VIBRATOR_SERVICE);
	}
}
