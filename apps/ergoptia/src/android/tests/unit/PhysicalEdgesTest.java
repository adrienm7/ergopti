package keyboard;

import static org.junit.Assert.*;

import android.content.SharedPreferences;
import android.view.KeyEvent;
import android.view.inputmethod.InputConnection;
import ergopti.taphold.TapHoldData;
import java.util.*;
import java.util.concurrent.TimeUnit;
import org.junit.*;
import org.robolectric.annotation.Config;
import org.robolectric.shadows.ShadowLooper;
import org.robolectric.util.ReflectionHelpers;
import org.robolectric.util.ReflectionHelpers.ClassParameter;

/** A physical keyboard whose modifiers Android changed, whose field left, or whose roles wait for each other. */
@Config(sdk = 34, qualifiers = "w390dp-h860dp-notnight-480dpi")
public class PhysicalEdgesTest extends Bench {

	private static final int CTRL = KeyEvent.META_CTRL_ON | KeyEvent.META_CTRL_LEFT_ON;
	private final List<String> heard = new ArrayList<>();
	private Physical p;

	private void open() throws Exception {
		start(1080);
		k.f = new Fake(v) {
			@Override
			public boolean sendKeyEvent(KeyEvent e) {
				heard.add((e.getAction() == KeyEvent.ACTION_DOWN ? "+" : "-") + e.getKeyCode());
				return super.sendKeyEvent(e);
			}

			@Override
			public boolean performContextMenuAction(int id) {
				heard.add("menu");
				return true;
			}
		};
		ready();
		p = (Physical) f(k, "physical");
	}

	private void roles(String... pairs) {
		SharedPreferences.Editor e = Store.prefs(k).edit().putBoolean(Roles.ON, true);
		for (String key : Roles.KEYS)
			e.putString(Roles.tapKey(key), Roles.ITSELF).putString(Roles.holdKey(key), Roles.ITSELF);
		for (int i = 0; i < pairs.length; i += 2) e.putString(pairs[i], pairs[i + 1]);
		e.commit();
		ShadowLooper.idleMainLooper();
	}

	private boolean strike(boolean pressed, String name, int code, int state) {
		long now = android.os.SystemClock.uptimeMillis();
		int scan = 0;
		for (String s : TapHoldData.KEYS) if (s.endsWith(" " + name)) scan = Integer.parseInt(s.split(" ")[0]);
		KeyEvent e = new KeyEvent(now, now, pressed ? 0 : 1, code, 0, state, 1, scan);
		return pressed ? k.onKeyDown(code, e) : k.onKeyUp(code, e);
	}

	private void emit(int key) {
		ReflectionHelpers.callInstanceMethod(
			p,
			"emit",
			ClassParameter.from(int.class, 0),
			ClassParameter.from(int.class, key),
			ClassParameter.from(int.class, 0),
			ClassParameter.from(int.class, 0),
			ClassParameter.from(int.class, 0)
		);
	}

	private void act(String action) {
		ReflectionHelpers.callInstanceMethod(p, "act", ClassParameter.from(String.class, action));
	}

	private void layer(String name, boolean again) {
		ReflectionHelpers.callInstanceMethod(
			p,
			"layer",
			ClassParameter.from(String.class, name),
			ClassParameter.from(boolean.class, again)
		);
	}

	/** Once the field has left nothing is sent; nor ever a key without a code. */
	@Test
	public void theFieldLeft() throws Exception {
		open();
		InputConnection was = k.f;
		emit(KeyEvent.KEYCODE_TAB);
		act(Roles.PLAIN);
		assertEquals("[+" + KeyEvent.KEYCODE_TAB + ", menu]", heard.toString());
		emit(0);
		k.f = null;
		emit(KeyEvent.KEYCODE_TAB);
		act(Roles.PLAIN);
		k.f = (Fake) was;
		assertEquals("[+" + KeyEvent.KEYCODE_TAB + ", menu]", heard.toString());
	}

	/** Held, a key of the layer that moves goes on; one that does a thing once does not. */
	@Test
	public void aKeyOfTheLayerHeld() throws Exception {
		open();
		HeldLayer all = new HeldLayer(Navigation.advised(k));
		int once = 0,
			goes = 0;
		for (String key : Navigation.keys(all)) {
			HeldLayer.Deed what = all.of(key, false);
			if (!what.isSent()) continue;
			heard.clear();
			layer(Navigation.name(key), false);
			assertFalse(key, heard.isEmpty());
			heard.clear();
			layer(Navigation.name(key), true);
			assertEquals(key, what.repeats, !heard.isEmpty());
			if (what.repeats) goes++;
			else once++;
		}
		assertTrue(once + " " + goes, once > 0 && goes > 0);
		// A key the layer leaves free.
		heard.clear();
		layer("none_of_them", false);
		assertTrue("" + heard, heard.isEmpty());
	}

	/** The engine is made again for a setting of the keys, or when all of them changed; not for another setting. */
	@Test
	public void aSettingChanged() throws Exception {
		open();
		p.changed("bar");
		assertNull(ReflectionHelpers.getField(p, "engine"));
		for (String key : new String[] { "bar", Roles.ON, null }) {
			strike(true, "KeyJ", KeyEvent.KEYCODE_J, 0);
			strike(false, "KeyJ", KeyEvent.KEYCODE_J, 0);
			assertNotNull(ReflectionHelpers.getField(p, "engine"));
			p.changed(key);
			assertEquals("" + key, "bar".equals(key), ReflectionHelpers.getField(p, "engine") != null);
		}
	}

	/** A modifier let go where nobody heard of it is let go here; not one that Android made another key. */
	@Test
	public void aModifierLetGoElsewhere() throws Exception {
		for (boolean changed : new boolean[] { false, true }) {
			open();
			roles(Roles.holdKey("caps_lock"), "ctrl");
			strike(true, "left_ctrl", changed ? KeyEvent.KEYCODE_ESCAPE : KeyEvent.KEYCODE_CTRL_LEFT, changed ? 0 : CTRL);
			heard.clear();
			k.f.e.clear();
			strike(true, "KeyJ", KeyEvent.KEYCODE_J, 0);
			strike(false, "KeyJ", KeyEvent.KEYCODE_J, 0);
			assertEquals("a letter, not a shortcut", changed ? 0 : 1, k.f.e.length());
			strike(false, "left_ctrl", changed ? KeyEvent.KEYCODE_ESCAPE : KeyEvent.KEYCODE_CTRL_LEFT, 0);
		}
	}

	/** Caps Lock made a Ctrl in Android: it counts as one while held, and its role here comes first. */
	@Test
	public void aKeyMadeAModifierInAndroid() throws Exception {
		for (String hold : new String[] { Roles.ITSELF, "shift" }) {
			open();
			roles(Roles.holdKey("caps_lock"), hold, Roles.tapKey("caps_lock"), hold.equals("shift") ? "enter" : Roles.ITSELF);
			strike(true, "caps_lock", KeyEvent.KEYCODE_CTRL_LEFT, CTRL);
			k.f.e.clear();
			strike(true, "KeyJ", KeyEvent.KEYCODE_J, CTRL);
			strike(false, "KeyJ", KeyEvent.KEYCODE_J, CTRL);
			assertEquals(hold, hold.equals("shift"), k.f.e.length() > 0);
			strike(false, "caps_lock", KeyEvent.KEYCODE_CTRL_LEFT, 0);
			k.f.e.clear();
			// Up again, a Ctrl that Android still tells comes from elsewhere.
			strike(true, "KeyJ", KeyEvent.KEYCODE_J, CTRL);
			strike(false, "KeyJ", KeyEvent.KEYCODE_J, CTRL);
			assertEquals("", k.f.e.toString());
		}
	}

	/** A home-row key and a key with a role wait together: each is decided at its own time, whichever came first. */
	@Test
	public void twoKeysThatWait() throws Exception {
		for (String first : new String[] { "KeyF", "caps_lock", "alone" }) {
			open();
			roles(Roles.holdKey("caps_lock"), "ctrl", Roles.tapKey("caps_lock"), "one_shot_shift");
			Store.prefs(k).edit().putBoolean(HomeKeys.ON, true).commit();
			ShadowLooper.idleMainLooper();
			k.f.e.clear();
			boolean home = first.equals("KeyF");
			strike(
				true,
				home || first.equals("alone") ? "KeyF" : "caps_lock",
				home || first.equals("alone") ? KeyEvent.KEYCODE_F : KeyEvent.KEYCODE_CAPS_LOCK,
				0
			);
			if (!first.equals("alone")) {
				ShadowLooper.idleMainLooper(30, TimeUnit.MILLISECONDS);
				strike(true, home ? "caps_lock" : "KeyF", home ? KeyEvent.KEYCODE_CAPS_LOCK : KeyEvent.KEYCODE_F, 0);
			}
			ShadowLooper.idleMainLooper(3000, TimeUnit.MILLISECONDS);
			strike(false, "KeyF", KeyEvent.KEYCODE_F, 0);
			strike(false, "caps_lock", KeyEvent.KEYCODE_CAPS_LOCK, 0);
			ShadowLooper.idleMainLooper(3000, TimeUnit.MILLISECONDS);
			assertTrue("nothing stays held: " + k.f.e, k.f.e.length() <= 1);
			k.f.e.clear();
			strike(true, "KeyJ", KeyEvent.KEYCODE_J, 0);
			strike(false, "KeyJ", KeyEvent.KEYCODE_J, 0);
			ShadowLooper.idleMainLooper(3000, TimeUnit.MILLISECONDS);
			assertEquals(first, 1, k.f.e.length());
		}
	}

	/** A letter of the home row waits less than a role: it is looked at again first, whichever came first. */
	@Test
	public void theFirstOfTwoWaits() throws Exception {
		open();
		roles(Roles.againKey("space", 3, false), "undo");
		int both = 0;
		for (int hold : new int[] { 20, 900 })
			for (boolean letter : new boolean[] { false, true }) {
				Store.prefs(k)
					.edit()
					.putBoolean(HomeKeys.ON, true)
					.putInt(HomeKeys.HOLD, hold)
					.putInt(HomeKeys.IDLE, 0)
					.commit();
				ShadowLooper.idleMainLooper();
				ShadowLooper.idleMainLooper(3000, java.util.concurrent.TimeUnit.MILLISECONDS);
				strike(true, "space", KeyEvent.KEYCODE_SPACE, 0);
				strike(false, "space", KeyEvent.KEYCODE_SPACE, 0);
				if (letter) ShadowLooper.idleMainLooper(100, TimeUnit.MILLISECONDS);
				strike(true, "KeyF", KeyEvent.KEYCODE_F, 0);
				ergopti.taphold.HomeRow row = ReflectionHelpers.getField(p, "row");
				long due = ((ergopti.taphold.TapHold) ReflectionHelpers.getField(p, "engine")).due(),
					first = row.deadline();
				if (due >= 0 && first >= 0) both += first < due ? 1 : 10;
				ShadowLooper.idleMainLooper(3000, java.util.concurrent.TimeUnit.MILLISECONDS);
				assertEquals("nothing waits any more", -1, row.deadline());
				strike(false, "KeyF", KeyEvent.KEYCODE_F, 0);
			}
		assertTrue("each came first once: " + both, both % 10 > 0 && both >= 10);
	}
}
