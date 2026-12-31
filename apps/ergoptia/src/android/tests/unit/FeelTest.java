package keyboard;

import android.content.Context;
import android.content.SharedPreferences;
import android.media.AudioManager;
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
import org.robolectric.shadows.ShadowLooper;
import org.robolectric.shadows.ShadowSoundPool;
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
		v.buzz(HapticFeedbackConstants.LONG_PRESS);
		Assert.assertEquals(HapticFeedbackConstants.LONG_PRESS, Skin.felt);
	}

	/** The keys of the index fingers, once asked, are told from their neighbors even when all the others are alike. */
	@Test
	public void theIndexFingersFindTheirKeys() throws Exception {
		start(1080);
		edit().putBoolean(KeyboardView.BUMP, true).putBoolean(Feel.APART, false).commit();
		v.rebuild();
		int f = haptic(Board.CHAR, "KeyF");
		Assert.assertNotEquals(f, haptic(Board.CHAR, "KeyG"));
		Assert.assertEquals(f, haptic(Board.CHAR, "KeyJ"));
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

	@Test
	public void waves() {
		Assert.assertArrayEquals(new int[] { 16, 102 }, Feel.wave(Feel.Touch.LETTER, 40, 16, true));
		Assert.assertArrayEquals("never beyond", new int[] { 32, 255 }, Feel.wave(Feel.Touch.HOLD, 100, 16, true));
		int[] weak = Feel.wave(Feel.Touch.LETTER, 5, 16, false),
			strong = Feel.wave(Feel.Touch.LETTER, 100, 16, false);
		Assert.assertTrue("a motor without degrees turns longer", weak[0] < strong[0]);
		Assert.assertEquals(android.os.VibrationEffect.DEFAULT_AMPLITUDE, strong[1]);
		Assert.assertTrue("never nothing", Feel.wave(Feel.Touch.STEP, 5, 1, true)[0] > 0);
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

	/** Waits for a set to be written, then says to the player that its files are read. */
	private ShadowSoundPool loaded(String set) throws Exception {
		for (Thread t : Thread.getAllStackTraces().keySet()) if (t.getName().equals("sounds")) t.join();
		java.lang.reflect.Field f = Sounds.class.getDeclaredField("pool");
		f.setAccessible(true);
		ShadowSoundPool p = Shadow.extract(f.get(Sounds.of(k)));
		for (Feel.Touch t : Feel.Touch.values()) if (t.effect != 0) p.notifyPathLoaded(path(set, t), true);
		ShadowLooper.idleMainLooper();
		return p;
	}

	private String path(String set, Feel.Touch t) {
		for (java.io.File f : k.getCacheDir().listFiles())
			if (f.getName().endsWith("-" + set + "-" + t.name() + ".wav")) return f.getPath();
		throw new AssertionError("no file for " + set + " " + t);
	}

	/** A set of ours is ready before the first key, and each key plays its own sound of it. */
	@Test
	public void ourSounds() throws Exception {
		start(1080);
		edit().putBoolean(Feel.SOUND, true).putString(Feel.SET, "wood").commit();
		v.rebuild();
		ShadowSoundPool p = loaded("wood");
		tap(Board.CHAR, "KeyF");
		Assert.assertTrue(p.wasPathPlayed(path("wood", Feel.Touch.LETTER)));
		Assert.assertFalse(p.wasPathPlayed(path("wood", Feel.Touch.ENTER)));
		tap(Board.ENTER, null);
		Assert.assertTrue(p.wasPathPlayed(path("wood", Feel.Touch.ENTER)));
		// Another set takes its place.
		edit().putString(Feel.SET, "drop").commit();
		v.rebuild();
		Assert.assertNotSame(p, loaded("drop"));
		edit().putBoolean(Feel.SOUND, false).commit();
		v.rebuild();
		java.lang.reflect.Field f = Sounds.class.getDeclaredField("pool");
		f.setAccessible(true);
		Assert.assertNull("off, nothing is kept", f.get(Sounds.of(k)));
	}

	/** Every sound is short, never clips, starts and ends on silence, and its file says what it holds. */
	@Test
	public void sounds() {
		for (String id : Shared.Choices.SOUND_SET_ID)
			Assert.assertTrue(id, id.equals(Feel.ANDROID) || Sounds.sets().contains(id));
		Assert.assertEquals(Shared.Choices.SOUND_SET_ID.length - 1, Sounds.sets().size());
		for (String set : Sounds.sets())
			for (Feel.Touch t : Feel.Touch.values()) {
				float[] s = Sounds.made(set, t);
				float most = 0;
				for (float x : s) most = Math.max(most, Math.abs(x));
				Assert.assertEquals(set, .8f, most, .001f);
				Assert.assertTrue(set + " lasts " + s.length, s.length > 200 && s.length < 44100 / 5);
				Assert.assertEquals(0, s[0], 0);
				Assert.assertEquals(0, s[s.length - 1], .001f);
				byte[] w = Sounds.wav(s);
				Assert.assertEquals(44 + 2 * s.length, w.length);
				Assert.assertEquals("RIFF", new String(w, 0, 4, java.nio.charset.StandardCharsets.US_ASCII));
			}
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
		Assert.assertTrue("a finger needs its place", said(all, "Essayer : un appui long").getHeight() >= 48 * 3);
		said(all, "Essayer : Entrée").performClick();
		Assert.assertEquals(18, motor().getMilliseconds());
		edit().putInt(Feel.LENGTH, 30).commit();
		ShadowLooper.idleMainLooper();
		Assert.assertEquals("felt as soon as it is set", 30, motor().getMilliseconds());
		// A set just chosen is heard, though it is still being written.
		edit().putString(Feel.SET, "soft").commit();
		ShadowLooper.idleMainLooper();
		Assert.assertTrue(loaded("soft").wasPathPlayed(path("soft", Feel.Touch.LETTER)));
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
}
