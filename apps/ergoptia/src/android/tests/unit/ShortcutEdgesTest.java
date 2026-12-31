package keyboard;

import static org.junit.Assert.*;

import android.view.KeyEvent;
import org.junit.*;
import org.robolectric.annotation.Config;

/** The shortcuts of a physical keyboard at their limits: turned off, for no modifier, of a key nobody has. */
@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
public class ShortcutEdgesTest extends Options {

	private static final int CTRL = KeyEvent.META_CTRL_ON | KeyEvent.META_CTRL_LEFT_ON,
		SHIFT = KeyEvent.META_SHIFT_ON | KeyEvent.META_SHIFT_LEFT_ON,
		ALT = KeyEvent.META_ALT_ON | KeyEvent.META_ALT_LEFT_ON;

	@Before
	public void open() {
		open(1170);
		p.edit().putBoolean("caps", false).commit();
	}

	/** Two modifiers run the same action whichever falls first, on either side, and none once the shortcuts are off. */
	@Test
	public void togetherBothWays() {
		p.edit()
			.putString(Shortcuts.setting("ctrl+shift", ""), "copy")
			.putString(Shortcuts.setting("alt+shift", ""), Gestes.NONE)
			.commit();
		assertEquals("copy", Shortcuts.together(p, "left_ctrl", "right_shift"));
		assertEquals("copy", Shortcuts.together(p, "right_shift", "left_ctrl"));
		assertNull(Shortcuts.together(p, "left_alt", "left_shift"));
		assertNull(Shortcuts.together(p, "left_ctrl", "left_alt"));
		p.edit().putBoolean(Shortcuts.ON, false).commit();
		assertNull(Shortcuts.together(p, "left_ctrl", "right_shift"));
	}

	/** Only Ctrl and Alt make a shortcut: Shift alone writes a capital, and AltGr a sign. */
	@Test
	public void theModifiersOfAShortcut() {
		for (String held : Shortcuts.HELD)
			p.edit()
				.putString(Shortcuts.setting(held, "KeyD"), "text=" + held)
				.commit();
		Object[][] all = {
			{ 0, null },
			{ SHIFT, null },
			{ CTRL, "ctrl" },
			{ ALT, "alt" },
			{ CTRL | SHIFT, "ctrl+shift" },
			{ ALT | SHIFT, "alt+shift" },
			{ CTRL | ALT, "ctrl+alt" },
			{ CTRL | ALT | SHIFT, "ctrl+alt+shift" },
			{ KeyEvent.META_ALT_ON | KeyEvent.META_ALT_RIGHT_ON, null },
			{ CTRL | KeyEvent.META_META_ON, null },
		};
		for (Object[] one : all)
			assertEquals(
				"" + one[1],
				one[1] == null ? null : "text=" + one[1],
				Shortcuts.struck(p, "KeyD", (Integer) one[0])
			);
		assertNull(Shortcuts.struck(p, "KeyE", CTRL));
	}

	@Test
	public void theNamesOfTheSettings() {
		for (String good : new String[] {
			Shortcuts.setting("ctrl", "KeyD"),
			Shortcuts.setting("shift+shift", ""),
			Shortcuts.setting("ctrl+alt+shift", "F5"),
		})
			assertTrue(good, Shortcuts.isKey(good));
		for (String bad : new String[] {
			"text:KeyD",
			Shortcuts.KEY + "ctrl",
			Shortcuts.setting("ctrl", ""),
			Shortcuts.setting("shift", "KeyD"),
			Shortcuts.setting("ctrl", "Nowhere"),
		})
			assertFalse(bad, Shortcuts.isKey(bad));
	}

	private void key(int action, int code, int scan, int meta, long at) {
		KeyEvent e = new KeyEvent(at, at, action, code, 0, meta, 1, scan);
		if (action == KeyEvent.ACTION_DOWN) k.onKeyDown(code, e);
		else k.onKeyUp(code, e);
		lay();
	}

	/** Three modifiers at once are no pair, nor is one alone. */
	@Test
	public void neitherOneNorThree() {
		for (String pair : Shortcuts.PAIRS)
			p.edit()
				.putString(Shortcuts.setting(pair, ""), "text=" + pair)
				.commit();
		int down = KeyEvent.ACTION_DOWN,
			up = KeyEvent.ACTION_UP;
		key(down, KeyEvent.KEYCODE_CTRL_LEFT, 29, CTRL, 100);
		key(up, KeyEvent.KEYCODE_CTRL_LEFT, 29, 0, 120);
		eq("");
		key(down, KeyEvent.KEYCODE_CTRL_LEFT, 29, CTRL, 200);
		key(down, KeyEvent.KEYCODE_SHIFT_LEFT, 42, CTRL | SHIFT, 210);
		key(down, KeyEvent.KEYCODE_ALT_LEFT, 56, CTRL | SHIFT | ALT, 220);
		key(up, KeyEvent.KEYCODE_ALT_LEFT, 56, CTRL | SHIFT, 230);
		key(up, KeyEvent.KEYCODE_SHIFT_LEFT, 42, CTRL, 240);
		key(up, KeyEvent.KEYCODE_CTRL_LEFT, 29, 0, 250);
		eq("");
		// One that fell before the keyboard came is released: nobody saw it fall, and the two stay a pair.
		key(down, KeyEvent.KEYCODE_CTRL_LEFT, 29, CTRL, 300);
		key(down, KeyEvent.KEYCODE_SHIFT_LEFT, 42, CTRL | SHIFT, 310);
		key(up, KeyEvent.KEYCODE_ALT_LEFT, 56, CTRL | SHIFT, 320);
		key(up, KeyEvent.KEYCODE_SHIFT_LEFT, 42, CTRL, 330);
		key(up, KeyEvent.KEYCODE_CTRL_LEFT, 29, 0, 340);
		eq("left_ctrl+left_shift");
		key(down, KeyEvent.KEYCODE_CTRL_LEFT, 29, CTRL, 400);
		key(down, KeyEvent.KEYCODE_SHIFT_LEFT, 42, CTRL | SHIFT, 410);
		key(up, KeyEvent.KEYCODE_SHIFT_LEFT, 42, CTRL, 420);
		key(up, KeyEvent.KEYCODE_CTRL_LEFT, 29, 0, 430);
		eq("left_ctrl+left_shiftleft_ctrl+left_shift");
	}

	/** What a key of a physical keyboard does is said in one line, the application or the text it was given included. */
	@Test
	public void aKeySaysWhatItDoes() {
		p.edit().putString(Roles.tapKey("caps_lock"), "text=oui").putBoolean(Roles.ON, true).commit();
		assertTrue(Roles.said(k, "caps_lock"), Roles.said(k, "caps_lock").contains("oui"));
	}
}
