package keyboard;

import android.content.Context;
import android.content.SharedPreferences;
import android.media.AudioManager;
import android.media.AudioTrack;
import android.os.VibrationAttributes;
import android.os.VibrationEffect;
import android.os.Vibrator;
import android.view.HapticFeedbackConstants;
import android.view.View;
import android.view.ViewGroup;
import android.widget.TextView;
import java.util.ArrayList;
import java.util.List;
import org.junit.Assert;
import org.junit.Before;
import org.junit.Test;
import org.robolectric.Shadows;
import org.robolectric.annotation.Config;
import org.robolectric.annotation.Implementation;
import org.robolectric.annotation.Implements;
import org.robolectric.shadow.api.Shadow;
import org.robolectric.shadows.ShadowAudioManager;
import org.robolectric.shadows.ShadowAudioTrack;
import org.robolectric.shadows.ShadowLooper;
import org.robolectric.shadows.ShadowSoundPool;
import org.robolectric.shadows.ShadowSystemClock;
import org.robolectric.shadows.ShadowVibrator;
import org.robolectric.shadows.ShadowView;

/** What the hand and the ear get for a key, and the keys to try them in the settings. */
@Config(sdk = 34, shadows = FeelTest.Skin.class)
public class FeelTest extends Bench {

	/** What the hand felt last. */
	@Implements(View.class)
	public static class Skin extends ShadowView {

		static int felt;

		@Implementation
		protected boolean performHapticFeedback(int kind, int flags) {
			felt = kind;
			return true;
		}
	}

	/** Each test has a cache of its own, and the sounds keep the first one they knew. */
	@Before
	public void deaf() throws Exception {
		java.lang.reflect.Field f = Sounds.class.getDeclaredField("only");
		f.setAccessible(true);
		f.set(null, null);
	}

	private SharedPreferences.Editor edit() {
		return Store.prefs(k).edit();
	}

	private ShadowVibrator motor() {
		return Shadows.shadowOf((Vibrator) k.getSystemService(Context.VIBRATOR_SERVICE));
	}

	private int haptic(int kind, String code) throws Exception {
		tap(kind, code);
		return Skin.felt;
	}

	/** Space, Backspace, Enter and a letter are told apart without looking; one switch makes them alike. */
	@Test
	public void eachKeyHasItsOwn() throws Exception {
		start(1080);
		Assert.assertEquals(HapticFeedbackConstants.KEYBOARD_TAP, haptic(Board.CHAR, "KeyF"));
		Assert.assertEquals(HapticFeedbackConstants.VIRTUAL_KEY, haptic(Board.SPACE, null));
		Assert.assertEquals(HapticFeedbackConstants.CLOCK_TICK, haptic(Board.BACK, null));
		Assert.assertEquals(HapticFeedbackConstants.CONTEXT_CLICK, haptic(Board.ENTER, null));
		edit().putBoolean(Feel.APART, false).commit();
		Assert.assertEquals(HapticFeedbackConstants.KEYBOARD_TAP, haptic(Board.SPACE, null));
		v.feel.at(Shared.Happens.HOLD_OPENED);
		Assert.assertEquals(HapticFeedbackConstants.LONG_PRESS, Skin.felt);
	}

	/** The strength and the length set here reach the motor, and nothing does once the vibration is off. */
	@Test
	public void ownStrength() throws Exception {
		start(1080);
		motor().setHasAmplitudeControl(true);
		edit().putString(Feel.KIND, "own").putInt(Feel.LENGTH, 20).commit();
		tap(Board.CHAR, "KeyF");
		Assert.assertEquals(20, motor().getMilliseconds());
		tap(Board.ENTER, null);
		Assert.assertEquals(36, motor().getMilliseconds());
		edit().putBoolean(Feel.VIBRATE, false).commit();
		tap(Board.CHAR, "KeyF");
		Assert.assertEquals("off", 36, motor().getMilliseconds());
		edit().putBoolean(Feel.VIBRATE, true).commit();
		motor().setHasVibrator(false);
		tap(Board.CHAR, "KeyF");
		Assert.assertEquals("no motor", 36, motor().getMilliseconds());
	}

	/** What the keyboard did by itself is felt from the first day, discreetly; what the hand does by itself is not. */
	@Test
	public void feltFromTheFirstDay() throws Exception {
		start(1080);
		motor().setHasAmplitudeControl(false);
		v.feel.at(Shared.Happens.CORRECTION_MADE);
		Assert.assertArrayEquals(Rhythm.ready("two_ticks").plain(Shared.Defaults.VIBRATE_FORCE), motor().getPattern());
		later();
		v.feel.at(Shared.Happens.IMPOSSIBLE);
		long[] refused = Rhythm.ready("two_short").plain(Shared.Defaults.VIBRATE_FORCE);
		Assert.assertArrayEquals(refused, motor().getPattern());
		later();
		v.feel.at(Shared.Happens.CURSOR_MOVED);
		Assert.assertArrayEquals(refused, motor().getPattern());
	}

	/** The sounds of Android, kept to be told; it has none to hear in a test. */
	@Implements(AudioManager.class)
	public static class Ears extends ShadowAudioManager {

		static final List<String> HEARD = new ArrayList<>();

		@Implementation
		protected void playSoundEffect(int effect, float volume) {
			HEARD.add(effect + " " + volume);
		}
	}

	/** The sounds of the phone, each for its key, as loud as asked. */
	@Test
	@Config(shadows = { FeelTest.Ears.class, FeelTest.Skin.class })
	public void soundsOfThePhone() throws Exception {
		start(1080);
		Ears.HEARD.clear();
		tap(Board.SPACE, null);
		Assert.assertEquals("silent by default", "[]", Ears.HEARD.toString());
		edit().putBoolean(Feel.SOUND, true).putInt(Feel.VOLUME, 70).commit();
		tap(Board.SPACE, null);
		tap(Board.BACK, null);
		tap(Board.ENTER, null);
		Assert.assertEquals(
			"[" +
				AudioManager.FX_KEYPRESS_SPACEBAR +
				" 0.7, " +
				AudioManager.FX_KEYPRESS_DELETE +
				" 0.7, " +
				AudioManager.FX_KEYPRESS_RETURN +
				" 0.7]",
			Ears.HEARD.toString()
		);
	}

	/** Waits for the sounds to be written, then says to the player that its files are read. */
	private ShadowSoundPool loaded() throws Exception {
		for (Thread t : Thread.getAllStackTraces().keySet()) if (t.getName().equals("sounds")) t.join();
		ShadowSoundPool p = Shadow.extract(pool());
		for (java.io.File f : k.getCacheDir().listFiles())
			if (f.getName().endsWith(".wav")) p.notifyPathLoaded(f.getPath(), true);
		ShadowLooper.idleMainLooper();
		return p;
	}

	private Object pool() throws Exception {
		java.lang.reflect.Field f = Sounds.class.getDeclaredField("pool");
		f.setAccessible(true);
		return f.get(Sounds.of(k));
	}

	/** Whether any take of this sound was played. */
	private boolean heard(ShadowSoundPool p, String voice, String role) {
		boolean some = false;
		for (java.io.File f : k.getCacheDir().listFiles())
			if (f.getName().contains("-" + voice + "-" + role + "-")) {
				some = true;
				if (p.wasPathPlayed(f.getPath())) return true;
			}
		Assert.assertTrue("no file for " + voice + " " + role, some);
		return false;
	}

	/** A voice of ours is ready before the first key, and each key plays its own sound of it. */
	@Test
	public void ourSounds() throws Exception {
		start(1080);
		edit().putBoolean(Feel.SOUND, true).putString(Feel.SET, "wood").commit();
		v.rebuild();
		ShadowSoundPool p = loaded();
		tap(Board.CHAR, "KeyF");
		Assert.assertTrue(heard(p, "wood", "letter"));
		Assert.assertFalse(heard(p, "wood", "enter"));
		tap(Board.ENTER, null);
		Assert.assertTrue(heard(p, "wood", "enter"));
		// Another voice takes its place, in the cache too.
		edit().putString(Feel.SET, "drop").commit();
		v.rebuild();
		Assert.assertNotSame(p, loaded());
		for (String f : k.getCacheDir().list()) Assert.assertFalse(f, f.contains("-wood-"));
		edit().putBoolean(Feel.SOUND, false).commit();
		v.rebuild();
		Assert.assertNull("off, nothing is kept", pool());
	}

	private int lasts() {
		return (int) motor().getMilliseconds();
	}

	/** An event has its own vibration and its own sound, though the keys have none. */
	@Test
	public void eventsHaveTheirOwn() throws Exception {
		start(1080);
		motor().setHasAmplitudeControl(true);
		edit()
			.putBoolean(Feel.SOUND, true)
			.putString(Feel.SET, "wood")
			.putString(Feel.FELT, "{\"group_keys\":\"none\",\"group_words\":\"long\",\"word_drawn\":\"own_1\"}")
			.putString(Feel.PATTERNS, "{\"own_1\":\"33,0,50|Le mien\"}")
			.putString(Feel.HEARD, "{\"correction_made\":\"bell\"}")
			.commit();
		v.rebuild();
		ShadowSoundPool p = loaded();
		Skin.felt = -1;
		tap(Board.CHAR, "KeyF");
		Assert.assertEquals("the keys are silent for the hand", -1, Skin.felt);
		later();
		v.feel.at(Shared.Happens.CORRECTION_MADE);
		Assert.assertTrue(heard(p, "bell", "letter"));
		Assert.assertEquals(140, last(motor()));
		later();
		v.feel.at(Shared.Happens.WORD_DRAWN);
		Assert.assertEquals("one of the user's", 33, last(motor()));
	}

	/** The length of the first stroke of the last rhythm. */
	private static long last(ShadowVibrator m) {
		return m.getPattern() == null ? m.getMilliseconds() : m.getPattern()[0];
	}

	/** Events that come together are one: the first of the shared list. */
	private void later() {
		ShadowSystemClock.advanceBy(java.time.Duration.ofMillis(Shared.Feedback.MEETS_WINDOW));
	}

	/** Where a password is typed, every key is the same to the hand and to the ear, and nothing else is told. */
	@Test
	public void nothingTellsAPassword() throws Exception {
		start(1080);
		edit().putBoolean(Feel.SOUND, true).putString(Feel.SET, "marimba").commit();
		v.rebuild();
		ShadowSoundPool p = loaded();
		v.feel.secret = true;
		Assert.assertEquals(HapticFeedbackConstants.KEYBOARD_TAP, haptic(Board.SPACE, null));
		Assert.assertEquals(HapticFeedbackConstants.KEYBOARD_TAP, haptic(Board.ENTER, null));
		tap(Board.CHAR, "KeyP");
		tap(Board.CHAR, "KeyA");
		Assert.assertFalse(heard(p, "marimba", "enter"));
		Assert.assertFalse(heard(p, "marimba", "space"));
		int notes = 0;
		for (java.io.File f : k.getCacheDir().listFiles())
			if (f.getName().contains("-marimba-letter-") && p.wasPathPlayed(f.getPath())) notes++;
		Assert.assertEquals("one note, whatever the key", 1, notes);
		later();
		Skin.felt = -1;
		v.feel.at(Shared.Happens.GESTURE_DONE);
		Assert.assertEquals(-1, Skin.felt);
	}

	/** The pitch of a key moves a little from one stroke to the next, but a note stays in tune with the others. */
	@Test
	public void aNoteStaysInTune() throws Exception {
		start(1080);
		for (String voice : new String[] { "marimba", "wood" }) {
			edit().putBoolean(Feel.SOUND, true).putString(Feel.SET, voice).putInt("sound_variation", 20).commit();
			v.rebuild();
			ShadowSoundPool p = loaded();
			for (int i = 0; i < 4; i++) tap(Board.CHAR, "KeyP");
			java.util.Set<Float> rates = new java.util.HashSet<Float>();
			for (java.io.File f : k.getCacheDir().listFiles())
				for (ShadowSoundPool.Playback one : p.getPathPlaybacks(f.getPath())) rates.add(one.rate);
			Assert.assertEquals(voice + rates, voice.equals("wood"), rates.size() > 1);
		}
	}

	/** During a call the keys are silent, unless the user wants them; and they follow the phone when asked. */
	@Test
	@Config(shadows = { FeelTest.Ears.class, FeelTest.Skin.class })
	public void callsAndThePhone() throws Exception {
		start(1080);
		edit().putBoolean(Feel.SOUND, true).commit();
		AudioManager m = (AudioManager) k.getSystemService(Context.AUDIO_SERVICE);
		m.setMode(AudioManager.MODE_IN_CALL);
		Ears.HEARD.clear();
		tap(Board.SPACE, null);
		Assert.assertEquals("[]", Ears.HEARD.toString());
		edit().putBoolean(Feel.CALLS, false).commit();
		asksAgain();
		tap(Board.SPACE, null);
		Assert.assertEquals(1, Ears.HEARD.size());
		android.provider.Settings.System.putInt(
			k.getContentResolver(),
			android.provider.Settings.System.SOUND_EFFECTS_ENABLED,
			0
		);
		edit().putBoolean(Feel.HEARD_FOLLOWS, true).commit();
		asksAgain();
		tap(Board.SPACE, null);
		Assert.assertEquals(1, Ears.HEARD.size());
	}

	/** A call of an application counts as one, and a sound that is gone leaves its place to those of the phone. */
	@Test
	@Config(shadows = { FeelTest.Ears.class, FeelTest.Skin.class })
	public void callsOfAnApplication() throws Exception {
		start(1080);
		edit().putBoolean(Feel.SOUND, true).putString(Feel.SET, "gone").commit();
		Ears.HEARD.clear();
		tap(Board.SPACE, null);
		Assert.assertEquals(1, Ears.HEARD.size());
		((AudioManager) k.getSystemService(Context.AUDIO_SERVICE)).setMode(AudioManager.MODE_IN_COMMUNICATION);
		asksAgain();
		tap(Board.SPACE, null);
		Assert.assertEquals(1, Ears.HEARD.size());
	}

	/** A motor with ready effects gives them, sharper than any length; one that only turns or not still gives the rhythm. */
	@Test
	public void eachMotorDoesItsBest() throws Exception {
		start(1080);
		edit()
			.putString(Feel.FELT, "{\"all\":\"click\",\"space\":\"tick\",\"enter\":\"thud\"}")
			.putInt(Feel.FORCE, 50)
			.commit();
		tap(Board.CHAR, "KeyF");
		Assert.assertEquals("on and off alone", 0, motor().getPattern()[0]);
		motor().setSupportedPrimitives(
			java.util.Arrays.asList(
				VibrationEffect.Composition.PRIMITIVE_CLICK,
				VibrationEffect.Composition.PRIMITIVE_TICK,
				VibrationEffect.Composition.PRIMITIVE_THUD
			)
		);
		tap(Board.CHAR, "KeyF");
		Assert.assertEquals("[" + effect(VibrationEffect.Composition.PRIMITIVE_CLICK, .5f) + "]", sharp());
		tap(Board.SPACE, null);
		Assert.assertEquals("[" + effect(VibrationEffect.Composition.PRIMITIVE_TICK, .3f) + "]", sharp());
		Assert.assertEquals(VibrationAttributes.USAGE_TOUCH, usage());
		edit().putBoolean(Feel.FOLLOWS, false).commit();
		tap(Board.ENTER, null);
		Assert.assertTrue(sharp(), sharp().contains(String.valueOf(VibrationEffect.Composition.PRIMITIVE_THUD)));
		Assert.assertEquals(
			"felt though Android has its own touches off",
			VibrationAttributes.USAGE_ACCESSIBILITY,
			usage()
		);
	}

	/** What Android takes the last vibration for. */
	private int usage() {
		return ((VibrationAttributes) motor().getVibrationAttributesFromLastVibration()).getUsage();
	}

	private String sharp() {
		return String.valueOf(motor().getPrimitiveSegmentsInPrimitiveEffects());
	}

	private static String effect(int id, float scale) {
		return String.valueOf(new ShadowVibrator.PrimitiveEffect(id, scale, 0));
	}

	/** A player of Android that takes what it is given, and says at the end that it is over. */
	@Implements(AudioTrack.class)
	public static class Tape extends ShadowAudioTrack {

		static int written;

		@Implementation
		protected int native_write_short(short[] data, int from, int count, int format, boolean waits) {
			written = count;
			return count;
		}
	}

	/** A sound heard once is given whole to a player of its own. */
	@Test
	@Config(shadows = { FeelTest.Tape.class, FeelTest.Skin.class })
	public void oneSoundAlone() throws Exception {
		start(1080);
		Tape.written = 0;
		Sounds.once(k, "bell", "letter", .5f);
		Assert.assertEquals(Sounds.voice(k, "bell").made("letter", 0).length, Tape.written);
	}

	/** The same key twice is never the same sound twice: no two strokes of a real one are. */
	@Test
	public void noTwoStrokesAlike() throws Exception {
		start(1080);
		edit().putBoolean(Feel.SOUND, true).putString(Feel.SET, "wood").commit();
		v.rebuild();
		ShadowSoundPool p = loaded();
		String before = "";
		for (int i = 0; i < 12; i++) {
			p.clearPlayed();
			tap(Board.CHAR, "KeyF");
			String now = "";
			for (java.io.File f : k.getCacheDir().listFiles()) if (p.wasPathPlayed(f.getPath())) now += f.getName();
			Assert.assertFalse(now.isEmpty());
			Assert.assertNotEquals(before, now);
			before = now;
		}
	}

	private static void asksAgain() {
		ShadowSystemClock.advanceBy(java.time.Duration.ofSeconds(2));
	}

	static View said(View v, String name) {
		if (name.contentEquals(v.getContentDescription() == null ? "" : v.getContentDescription())) return v;
		if (v instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) v).getChildCount(); i++) {
			View r = said(((ViewGroup) v).getChildAt(i), name);
			if (r != null) return r;
		}
		return null;
	}

	/** The settings let it be felt: at each change, and by a key for each kind of press. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-port-480dpi")
	public void triedInTheSettings() throws Exception {
		start(1170);
		motor().setHasAmplitudeControl(true);
		edit().putString(Feel.KIND, "own").putInt(Feel.LENGTH, 10).putBoolean(Feel.SOUND, true).commit();
		Reglages r = page();
		r.show(Reglages.TYPING);
		View all = r.getWindow().getDecorView();
		ShadowLooper.idleMainLooper();
		Assert.assertTrue(
			"a finger needs its place",
			said(all, "Essayer : " + Shared.Feedback.EVENTS_NAME[Shared.Happens.HOLD_OPENED]).getHeight() >= 48 * 3
		);
		said(all, "Essayer : Entrée").performClick();
		Assert.assertEquals(18, motor().getMilliseconds());
		edit().putInt(Feel.LENGTH, 30).commit();
		ShadowLooper.idleMainLooper();
		Assert.assertEquals("felt as soon as it is set", 30, motor().getMilliseconds());
		// A set just chosen is heard, though it is still being written.
		edit().putString(Feel.SET, "soft").commit();
		ShadowLooper.idleMainLooper();
		Assert.assertTrue(heard(loaded(), "soft", "letter"));
		// What is off shows nothing to set, even set before.
		edit().putBoolean(Feel.VIBRATE, false).putBoolean(Feel.SOUND, false).commit();
		r.show(Reglages.TYPING);
		Assert.assertNull(said(all, "Essayer : Entrée"));
		Assert.assertNull(said(all, "Durée"));
		edit().putBoolean(Feel.VIBRATE, true).putBoolean(Feel.SOUND, true).commit();
		r.show(Reglages.TYPING);
		Assert.assertNotNull(said(all, "Durée"));
		ShadowLooper.idleMainLooper();
		shots(r);
	}

	/** Pictures of the page, to look at. */
	private void shots(Reglages r) throws Exception {
		View s = said(r.getWindow().getDecorView(), "Essayer : Entrée");
		while (!(s instanceof android.widget.ScrollView)) s = (View) s.getParent();
		View page = ((ViewGroup) s).getChildAt(0);
		shot(page, "feel-settings");
	}

	/** What the hand or the ear has nothing for is silent when tried too, and a motor that is not there is left alone. */
	@Test
	@Config(shadows = { FeelTest.Ears.class, FeelTest.Skin.class })
	public void nothingToTry() throws Exception {
		start(1080);
		edit()
			.putBoolean(Feel.SOUND, true)
			.putString(Feel.FELT, "{\"enter\":\"none\",\"space\":\"long\",\"back\":\"gone\"}")
			.putString(Feel.HEARD, "{\"enter\":\"none\",\"correction_made\":\"main\"}")
			.commit();
		Ears.HEARD.clear();
		Skin.felt = -1;
		v.feel.tried(Shared.Happens.ENTER);
		v.feel.at(Shared.Happens.ENTER);
		Assert.assertEquals("[]", Ears.HEARD.toString());
		Assert.assertEquals(-1, Skin.felt);
		v.feel.tried(Shared.Happens.BACK);
		Assert.assertEquals("a name that is gone leaves the usual one", HapticFeedbackConstants.CLOCK_TICK, Skin.felt);
		Assert.assertEquals(1, Ears.HEARD.size());
		motor().setHasVibrator(false);
		v.feel.tried(Shared.Happens.SPACE);
		Assert.assertNull(motor().getPattern());
		// A sound less important, at the same instant as another one, is left out.
		later();
		Ears.HEARD.clear();
		v.feel.at(Shared.Happens.CORRECTION_MADE);
		v.feel.at(Shared.Happens.LETTER);
		Assert.assertEquals(1, Ears.HEARD.size());
	}

	/** A phone that makes the sounds of its touches lets those of the keyboard be heard too. */
	@Test
	@Config(shadows = { FeelTest.Ears.class, FeelTest.Skin.class })
	public void thePhoneIsHeard() throws Exception {
		start(1080);
		edit().putBoolean(Feel.SOUND, true).putBoolean(Feel.HEARD_FOLLOWS, true).commit();
		Ears.HEARD.clear();
		tap(Board.SPACE, null);
		Assert.assertEquals(1, Ears.HEARD.size());
	}

	/** One voice climbs with the word; it is listened to although the keys have none, and other files stay in the cache. */
	@Test
	public void aVoiceThatClimbs() throws Exception {
		start(1080);
		java.io.File other = new java.io.File(k.getCacheDir(), "other.txt");
		Assert.assertTrue(other.createNewFile());
		v.feel.listen("word_scale", Shared.Happens.LETTER);
		Assert.assertTrue(heard(loaded(), "word_scale", "letter"));
		v.feel.listen("word_scale", Shared.Happens.LETTER);
		v.feel.listen("piano", Shared.Happens.LETTER);
		loaded();
		edit().putBoolean(Feel.SOUND, true).putString(Feel.SET, "word_scale").commit();
		v.rebuild();
		ShadowSoundPool p = loaded();
		p.clearPlayed();
		for (int i = 0; i < 3; i++) tap(Board.CHAR, "KeyF");
		int notes = 0;
		for (java.io.File f : k.getCacheDir().listFiles()) if (p.wasPathPlayed(f.getPath())) notes++;
		Assert.assertEquals("a note for each letter of the word", 3, notes);
		Assert.assertTrue(other.exists());
	}

	/** What cannot be read is a fault of the application, and stops at once. */
	@Test
	public void whatTheApplicationNeverAsks() throws Exception {
		start(1080);
		Assert.assertThrows(IllegalArgumentException.class, () -> Choices.read("["));
		Assert.assertThrows(IllegalStateException.class, () -> Sounds.voice(k, "gone"));
		Timbre wood = Sounds.voice(k, "wood");
		Assert.assertThrows(IllegalArgumentException.class, () -> wood.made("gone", 0));
	}

	/** A physical keyboard writes before any key is on the screen: there is nothing to feel yet. */
	@Test
	public void beforeTheFirstKeys() {
		K early = org.robolectric.Robolectric.buildService(K.class).create().get();
		org.robolectric.util.ReflectionHelpers.setField(Clavier.class, early, "view", null);
		org.robolectric.util.ReflectionHelpers.callInstanceMethod(
			Clavier.class,
			early,
			"happens",
			org.robolectric.util.ReflectionHelpers.ClassParameter.from(int.class, Shared.Happens.LETTER)
		);
		Assert.assertNull(motor(early).getPattern());
	}

	private static ShadowVibrator motor(Context c) {
		return Shadows.shadowOf((Vibrator) c.getSystemService(Context.VIBRATOR_SERVICE));
	}

	/** A rhythm is cut where it asks for too much, and what follows its last stroke is no part of it. */
	@Test
	public void theEndOfARhythm() {
		int most = Rhythm.MOST_STROKES;
		long[] down = new long[most + 1],
			up = new long[most + 1];
		for (int i = 0; i <= most; i++) up[i] = (down[i] = 40L * i) + 20;
		Assert.assertEquals(most, Rhythm.tapped(down, up, 50).length);
		Assert.assertEquals(0, Rhythm.tapped(new long[0], new long[0], 50).length);
		Rhythm r = new Rhythm("", new int[][] {
			{ 20, 30, 100 },
			{ 20, 50, 100 },
		});
		Assert.assertArrayEquals(new int[] { 20, 30, 20 }, r.graded(100)[0]);
		Assert.assertEquals(4, r.plain(100).length);
	}

	/** What the phone does not let go stays in the cache, and a place that is taken keeps what it has. */
	@Test
	public void whatIsStuck() throws Exception {
		start(1080);
		java.io.File old = new java.io.File(k.getCacheDir(), "sound-old");
		VaultTest.stuck(old);
		edit().putBoolean(Feel.SOUND, true).putString(Feel.SET, "wood").commit();
		v.rebuild();
		ShadowSoundPool p = loaded();
		tap(Board.CHAR, "KeyF");
		Assert.assertTrue(heard(p, "wood", "letter"));
		Assert.assertTrue(old.exists());
		VaultTest.stuck(Sounds.own(k));
		String tried = new java.io.File(k.getCacheDir(), Sounds.own(k).getName()).getPath();
		org.robolectric.shadows.ShadowMediaMetadataRetriever.addMetadata(
			tried,
			android.media.MediaMetadataRetriever.METADATA_KEY_HAS_AUDIO,
			"yes"
		);
		org.robolectric.shadows.ShadowMediaMetadataRetriever.addMetadata(
			tried,
			android.media.MediaMetadataRetriever.METADATA_KEY_DURATION,
			"120"
		);
		Assert.assertThrows(java.io.IOException.class, () ->
			Sounds.own(k, new java.io.ByteArrayInputStream(new byte[100]))
		);
		Assert.assertTrue(Sounds.own(k).isDirectory());
	}
}
