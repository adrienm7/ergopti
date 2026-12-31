package keyboard;

import android.content.SharedPreferences;
import android.view.KeyEvent;
import ergopti.taphold.TapHoldData;
import java.util.*;
import org.junit.*;
import org.robolectric.annotation.Config;
import org.robolectric.shadows.*;

/**
 * A Bluetooth or USB keyboard with any second roles, struck by any hands: the application never keeps a key down once the
 * hands are off, whatever the fields and the settings that change meanwhile.
 */
@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
public class PhysicalLimitsTest extends Bench {

	private static final int HANDS = 250,
		STEPS = 40;
	/** What the application believes is held, and the keys it heard of. */
	private final Set<Integer> down = new HashSet<>();
	private final List<Integer> heard = new ArrayList<>();
	/** Those held while the field or the settings changed: let go then, what follows of them says little. */
	private final Set<Integer> moved = new HashSet<>();
	private String where = "";

	private void hear(KeyEvent e) {
		if (e.getAction() == KeyEvent.ACTION_DOWN) {
			if (e.getRepeatCount() == 0) heard.add(e.getKeyCode());
			down.add(e.getKeyCode());
		} else if (!moved.contains(e.getKeyCode())) Assert.assertTrue(
			where + ": released though it was up " + KeyEvent.keyCodeToString(e.getKeyCode()),
			down.remove(e.getKeyCode())
		);
		else down.remove(e.getKeyCode());
	}

	private void begin() throws Exception {
		start(1080);
		k.f = new Fake(v) {
			@Override
			public boolean sendKeyEvent(KeyEvent e) {
				hear(e);
				return super.sendKeyEvent(e);
			}
		};
		ready();
	}

	private static int scan(String name) {
		for (String s : TapHoldData.KEYS) if (s.endsWith(" " + name)) return Integer.parseInt(s.split(" ")[0]);
		throw new IllegalArgumentException(name);
	}

	/** A key as Android tells it, with the modifiers of the hand; what the keyboard leaves goes to the application. */
	private boolean strike(boolean pressed, int repeats, String name, Collection<String> hand) {
		int state = 0;
		for (String h : hand) state |= Places.state(h);
		return strike(pressed, repeats, name, code(name), state);
	}

	/** The event Android gives a key; for a sign, any that is its own. */
	private static int code(String name) {
		int sent = Places.sent(name);
		return sent == 0 ? 500 + scan(name) : sent;
	}

	private boolean strike(boolean pressed, int repeats, String name, int code, int state) {
		long now = android.os.SystemClock.uptimeMillis();
		KeyEvent e = new KeyEvent(now, now, pressed ? 0 : 1, code, repeats, state, 1, scan(name));
		boolean ours = pressed ? k.onKeyDown(code, e) : k.onKeyUp(code, e);
		if (!ours) hear(e);
		return ours;
	}

	private static String one(Random r, String... all) {
		return all[r.nextInt(all.length)];
	}

	private void settings(Random r) {
		SharedPreferences.Editor e = Store.prefs(k).edit();
		for (String key : Store.prefs(k).getAll().keySet()) if (Roles.isKey(key) || key.startsWith("nav")) e.remove(key);
		e.putBoolean(Roles.ON, r.nextInt(5) > 0);
		// The layer sends keys that may be under the fingers too, which an application cannot tell apart: it has its own test.
		String[] holds = Arrays.stream(Roles.HOLDS)
			.filter(h -> !h.equals(Roles.NAV))
			.toArray(String[]::new);
		for (int i = 0; i < 5; i++) {
			String id = i == 0 ? "left_alt" : one(r, Roles.KEYS);
			e.putString(
				Roles.tapKey(id),
				one(r, "itself", "none", "one_shot_shift", "enter", "tab", "backspace", "caps_lock", "copy")
			);
			e.putString(Roles.holdKey(id), one(r, holds));
		}
		e.putBoolean(HomeKeys.ON, r.nextInt(3) == 0);
		e.putBoolean(HomeKeys.ONCE, r.nextInt(4) == 0);
		e.putString(Clavier.PHYSICAL_SHORTCUTS, r.nextBoolean() ? "layout" : "place");
		e.commit();
		ShadowLooper.idleMainLooper();
	}

	@Test
	public void theApplicationKeepsNoKey() throws Exception {
		begin();
		String[] letters = {
			"KeyA",
			"KeyS",
			"KeyF",
			"KeyJ",
			"KeyK",
			"Digit2",
			"Comma",
			"space",
			"Insert",
			"F5",
			"NumpadEnter",
		};
		for (int seed = 0; seed < HANDS; seed++) {
			Random r = new Random(seed);
			settings(r);
			List<String> hand = new ArrayList<>();
			StringBuilder said = new StringBuilder("hands " + seed);
			for (int i = 0; i < STEPS; i++) {
				ShadowSystemClock.advanceBy(java.time.Duration.ofMillis(r.nextInt(r.nextInt(4) == 0 ? 400 : 60)));
				if (r.nextInt(3) > 0) ShadowLooper.idleMainLooper();
				String key = r.nextBoolean() ? one(r, letters) : one(r, Roles.KEYS);
				boolean held = hand.contains(key),
					again = held && r.nextInt(4) == 0;
				where = said
					.append(" ")
					.append(!held ? "+" : again ? "=" : "-")
					.append(key)
					.toString();
				if (!held) hand.add(key);
				if (held && !again) hand.remove(key);
				strike(!held || again, again ? 1 : 0, key, hand);
				if (r.nextInt(30) == 0) {
					said.append(" field");
					for (String h : hand) moved.add(code(h));
					k.onStartInput(k.i, true);
				}
				if (r.nextInt(60) == 0) {
					said.append(" settings");
					for (String h : hand) moved.add(code(h));
					settings(r);
				}
			}
			while (!hand.isEmpty()) {
				String key = hand.remove(0);
				where = said.append(" -").append(key).toString();
				strike(false, 0, key, hand);
			}
			ShadowLooper.idleMainLooper(30, java.util.concurrent.TimeUnit.SECONDS);
			down.removeAll(moved);
			Assert.assertEquals(where, Collections.emptySet(), down);
			down.clear();
			k.f.e.clear();
			moved.clear();
		}
	}

	/** Ctrl goes up before its letter: the application hears the end of the key it saw, and the repeats write. */
	@Test
	public void aShortcutLetGoInTheWrongOrder() throws Exception {
		begin();
		Store.prefs(k).edit().putString(Clavier.PHYSICAL_SHORTCUTS, "layout").commit();
		List<String> hand = new ArrayList<>(Collections.singletonList("left_ctrl"));
		for (boolean again : new boolean[] { false, true }) {
			k.f.e.clear();
			strike(true, 0, "left_ctrl", hand);
			strike(true, 0, "KeyF", hand);
			Assert.assertEquals("Ctrl and its letter", 2, down.size());
			strike(false, 0, "left_ctrl", Collections.<String>emptyList());
			if (again) strike(true, 1, "KeyF", Collections.<String>emptyList());
			strike(false, 0, "KeyF", Collections.<String>emptyList());
			Assert.assertEquals(Collections.emptySet(), down);
			Assert.assertEquals(again ? 1 : 0, k.f.e.length());
		}
	}

	private void role(String id, String tap, String hold) {
		Store.prefs(k)
			.edit()
			.putBoolean(Roles.ON, true)
			.putString(Roles.tapKey(id), tap)
			.putString(Roles.holdKey(id), hold)
			.commit();
		ShadowLooper.idleMainLooper();
	}

	private void wait(int ms) {
		ShadowLooper.idleMainLooper(ms, java.util.concurrent.TimeUnit.MILLISECONDS);
	}

	/** On the layer, a key may run an action of the keyboard; held, only those that can run again do. */
	@Test
	public void anActionOnTheLayer() throws Exception {
		begin();
		role("left_alt", "none", Roles.NAV);
		String layout = k.layout().id;
		Navigation.change(k, layout, "KeyG", Navigation.what("copy"));
		Navigation.change(k, layout, "KeyF", Navigation.what("back"));
		Navigation.change(k, layout, "KeyE", Navigation.what(Gestes.NONE));
		Navigation.change(k, layout, "KeyD", Navigation.what(Navigation.LETTER));
		List<Integer> menus = new ArrayList<>();
		k.f = new Fake(v) {
			@Override
			public boolean performContextMenuAction(int id) {
				menus.add(id);
				return true;
			}
		};
		k.f.e.append("abcdef");
		android.text.Selection.setSelection(k.f.e, 6);
		List<String> hand = new ArrayList<>(Collections.singletonList("left_alt"));
		strike(true, 0, "left_alt", hand);
		wait(300);
		for (String key : new String[] { "KeyG", "KeyF", "KeyE", "KeyD" }) {
			strike(true, 0, key, hand);
			strike(true, 1, key, hand);
			strike(false, 0, key, hand);
		}
		strike(false, 0, "left_alt", Collections.<String>emptyList());
		String s = k.f.e.toString();
		Assert.assertTrue("two letters erased, then its own one written: " + s, s.startsWith("abcd") && s.length() > 4);
	}

	/** A tap that pastes plain text says so to the field; without a field, nothing. */
	@Test
	public void aTapThatPastes() throws Exception {
		begin();
		List<Integer> menus = new ArrayList<>();
		k.f = new Fake(v) {
			@Override
			public boolean performContextMenuAction(int id) {
				menus.add(id);
				return true;
			}
		};
		role("caps_lock", Roles.PLAIN, Roles.ITSELF);
		strike(true, 0, "caps_lock", Collections.<String>emptyList());
		wait(70);
		strike(false, 0, "caps_lock", Collections.<String>emptyList());
		Assert.assertEquals(Collections.singletonList(android.R.id.pasteAsPlainText), menus);
	}

	/** A key released before anything was struck, or that has no place on a keyboard, is not ours. */
	@Test
	public void aKeyThatIsNotOurs() throws Exception {
		begin();
		KeyEvent up = new KeyEvent(0, 0, 1, KeyEvent.KEYCODE_A, 0, 0, 1, scan("KeyA"));
		Assert.assertFalse(k.onKeyUp(KeyEvent.KEYCODE_A, up));
		Assert.assertFalse(k.onKeyUp(KeyEvent.KEYCODE_A, new KeyEvent(0, 0, 1, KeyEvent.KEYCODE_A, 0, 0, 1, 250)));
	}

	/** A modifier the user moved to another key in the settings of Android is that key's, not a second one. */
	@Test
	public void aModifierMovedInAndroid() throws Exception {
		begin();
		role("caps_lock", "escape", "shift");
		// Android gives the key of the capitals as the left Ctrl, with its state.
		strike(true, 0, "caps_lock", KeyEvent.KEYCODE_CTRL_LEFT, Places.state("left_ctrl"));
		wait(300);
		int before = k.f.e.length();
		strike(true, 0, "KeyA", KeyEvent.KEYCODE_A, Places.state("left_ctrl"));
		strike(false, 0, "KeyA", KeyEvent.KEYCODE_A, Places.state("left_ctrl"));
		strike(false, 0, "caps_lock", KeyEvent.KEYCODE_CTRL_LEFT, 0);
		Assert.assertEquals("a capital, no shortcut", before + 1, k.f.e.length());
		Assert.assertTrue(Character.isUpperCase(k.f.e.charAt(before)));
	}
}
