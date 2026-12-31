package keyboard;

import android.view.KeyEvent;
import android.widget.ListAdapter;
import java.util.*;
import org.junit.*;
import org.robolectric.annotation.*;

/** Ctrl or Alt with a key of a physical keyboard, and two modifiers together, run an action of the keyboard. */
@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
public class ShortcutsTest extends Options {

	private static final int CTRL = KeyEvent.META_CTRL_ON | KeyEvent.META_CTRL_LEFT_ON,
		SHIFT = KeyEvent.META_SHIFT_ON | KeyEvent.META_SHIFT_LEFT_ON,
		ALTGR = KeyEvent.META_ALT_ON | KeyEvent.META_ALT_RIGHT_ON,
		D = 32,
		LEFT_CTRL = 29,
		LEFT_SHIFT = 42,
		CAPS = 58;
	private long now = 1000;

	private void with(String... settings) {
		open(1170);
		p.edit().putBoolean("caps", false).putBoolean("words_fr", false).putBoolean("words_en", false).commit();
		set(settings);
	}

	/** A key falls, repeats or leaves; whether the application never hears of it. */
	private boolean key(int action, int code, int scan, int meta, int repeat) {
		now += 20;
		KeyEvent e = new KeyEvent(now, now, action, code, repeat, meta, 1, scan);
		boolean taken = action == KeyEvent.ACTION_DOWN ? k.onKeyDown(code, e) : k.onKeyUp(code, e);
		lay();
		return taken;
	}

	private boolean down(int code, int scan, int meta) {
		return key(KeyEvent.ACTION_DOWN, code, scan, meta, 0);
	}

	private boolean up(int code, int scan, int meta) {
		return key(KeyEvent.ACTION_UP, code, scan, meta, 0);
	}

	@Test
	public void ctrlWithAKey() {
		with(Shortcuts.setting("ctrl", "KeyD"), "text=oui");
		down(KeyEvent.KEYCODE_CTRL_LEFT, LEFT_CTRL, CTRL);
		Assert.assertTrue(down(KeyEvent.KEYCODE_D, D, CTRL));
		eq("oui");
		// Held down, it does it once; and its release is not the application's either.
		Assert.assertTrue(key(KeyEvent.ACTION_DOWN, KeyEvent.KEYCODE_D, D, CTRL, 1));
		Assert.assertTrue(up(KeyEvent.KEYCODE_D, D, CTRL));
		eq("oui");
		// Another key, or another modifier, stays the application's.
		Assert.assertFalse(down(KeyEvent.KEYCODE_F, D + 1, CTRL));
		up(KeyEvent.KEYCODE_F, D + 1, CTRL);
		down(KeyEvent.KEYCODE_SHIFT_LEFT, LEFT_SHIFT, CTRL | SHIFT);
		Assert.assertFalse(down(KeyEvent.KEYCODE_D, D, CTRL | SHIFT));
		up(KeyEvent.KEYCODE_D, D, CTRL | SHIFT);
		eq("oui");
		p.edit().putBoolean(Shortcuts.ON, false).commit();
		up(KeyEvent.KEYCODE_SHIFT_LEFT, LEFT_SHIFT, CTRL);
		Assert.assertFalse(down(KeyEvent.KEYCODE_D, D, CTRL));
		eq("oui");
	}

	/** Held, an arrow goes on; AltGr writes its own signs, whatever Ctrl does with the same key. */
	@Test
	public void repeatsAndAltGr() {
		with(Shortcuts.setting("ctrl", "KeyD"), "left", Shortcuts.setting("ctrl+alt", "KeyD"), "text=non");
		k.f.e.append("abc");
		android.text.Selection.setSelection(k.f.e, 3);
		down(KeyEvent.KEYCODE_D, D, CTRL);
		key(KeyEvent.ACTION_DOWN, KeyEvent.KEYCODE_D, D, CTRL, 1);
		Assert.assertEquals(1, android.text.Selection.getSelectionEnd(k.f.e));
		up(KeyEvent.KEYCODE_D, D, CTRL);
		down(KeyEvent.KEYCODE_D, D, CTRL | ALTGR);
		Assert.assertFalse(k.f.e.toString().contains("non"));
	}

	@Test
	public void twoModifiersTogether() {
		with(Shortcuts.setting("ctrl+shift", ""), "text=deux ");
		for (int turn = 0; turn < 2; turn++) {
			// Whichever falls first.
			boolean ctrl = turn == 0;
			int one = ctrl ? KeyEvent.KEYCODE_CTRL_LEFT : KeyEvent.KEYCODE_SHIFT_LEFT,
				other = ctrl ? KeyEvent.KEYCODE_SHIFT_LEFT : KeyEvent.KEYCODE_CTRL_LEFT,
				first = ctrl ? LEFT_CTRL : LEFT_SHIFT,
				second = ctrl ? LEFT_SHIFT : LEFT_CTRL;
			down(one, first, ctrl ? CTRL : SHIFT);
			down(other, second, CTRL | SHIFT);
			up(one, first, ctrl ? SHIFT : CTRL);
			up(other, second, 0);
		}
		eq("deux deux ");
	}

	/** A key struck between them, or a long hold, is no pair. */
	@Test
	public void notTogether() {
		with(Shortcuts.setting("ctrl+shift", ""), "text=deux ");
		down(KeyEvent.KEYCODE_CTRL_LEFT, LEFT_CTRL, CTRL);
		down(KeyEvent.KEYCODE_SHIFT_LEFT, LEFT_SHIFT, CTRL | SHIFT);
		down(KeyEvent.KEYCODE_D, D, CTRL | SHIFT);
		up(KeyEvent.KEYCODE_D, D, CTRL | SHIFT);
		up(KeyEvent.KEYCODE_SHIFT_LEFT, LEFT_SHIFT, CTRL);
		up(KeyEvent.KEYCODE_CTRL_LEFT, LEFT_CTRL, 0);
		down(KeyEvent.KEYCODE_CTRL_LEFT, LEFT_CTRL, CTRL);
		down(KeyEvent.KEYCODE_SHIFT_LEFT, LEFT_SHIFT, CTRL | SHIFT);
		now += 2000;
		up(KeyEvent.KEYCODE_SHIFT_LEFT, LEFT_SHIFT, CTRL);
		up(KeyEvent.KEYCODE_CTRL_LEFT, LEFT_CTRL, 0);
		eq("");
	}

	/** Tapped alone, each of the two keys does something else here: together, they only do the action of the pair. */
	@Test
	public void theirOwnTapsStayQuiet() {
		with(
			Shortcuts.setting("ctrl+shift", ""),
			"text=deux",
			Roles.tapKey("left_ctrl"),
			"text=ctrl",
			Roles.tapKey("left_shift"),
			"text=maj"
		);
		p.edit().putBoolean(Roles.ON, true).commit();
		lay();
		down(KeyEvent.KEYCODE_CTRL_LEFT, LEFT_CTRL, CTRL);
		now += 40;
		down(KeyEvent.KEYCODE_SHIFT_LEFT, LEFT_SHIFT, CTRL | SHIFT);
		now += 40;
		up(KeyEvent.KEYCODE_SHIFT_LEFT, LEFT_SHIFT, CTRL);
		up(KeyEvent.KEYCODE_CTRL_LEFT, LEFT_CTRL, 0);
		eq("deux");
		// The next tap is a tap again.
		down(KeyEvent.KEYCODE_CTRL_LEFT, LEFT_CTRL, CTRL);
		now += 60;
		up(KeyEvent.KEYCODE_CTRL_LEFT, LEFT_CTRL, 0);
		org.robolectric.shadows.ShadowLooper.idleMainLooper(1, java.util.concurrent.TimeUnit.SECONDS);
		eq("deuxctrl");
	}

	private void choose(String line) {
		ListAdapter l = dialog().getListView().getAdapter();
		for (int i = 0; i < l.getCount(); i++) if (String.valueOf(l.getItem(i)).equals(line)) {
			dialog().getListView().performItemClick(null, i, i);
			settle(a);
			return;
		}
		Assert.fail("no line " + line);
	}

	/** A shortcut is made from the page, says itself there, changes and goes. */
	@Test
	public void madeInThePage() throws Exception {
		with();
		press(Reglages.PHYSICAL, "Ajouter un raccourci");
		choose("Ctrl + Maj + une touche");
		choose("Page suiv.");
		choose("Mot suivant");
		String setting = Shortcuts.setting("ctrl+shift", "PageDown");
		Assert.assertEquals("wordright", p.getString(setting, ""));
		press(Reglages.PHYSICAL, "Ajouter un raccourci");
		choose("Les deux Majuscules ensemble");
		choose("Bloquer les majuscules");
		Assert.assertEquals("lock", p.getString(Shortcuts.setting("shift+shift", ""), ""));
		press(Reglages.PHYSICAL, "Ctrl + Maj + Page suiv.");
		choose("Changer l’action");
		choose("Mot précédent");
		Assert.assertEquals("wordleft", p.getString(setting, ""));
		press(Reglages.PHYSICAL, "Ctrl + Maj + Page suiv.");
		choose("Retirer ce raccourci");
		Assert.assertFalse(p.contains(setting));
		Assert.assertFalse(Known.takes(setting, "nothing"));
		Assert.assertFalse(Known.takes(Shortcuts.KEY + "ctrl:Nowhere", "copy"));
	}

	/** The settings of a shortcut the page can show, and no others: a file brought from elsewhere may hold anything. */
	@Test
	public void whichSettingsAreShortcuts() {
		for (String s : new String[] {
			Shortcuts.setting("ctrl", "KeyD"),
			Shortcuts.setting("alt", "enter"),
			Shortcuts.setting("ctrl+shift", ""),
		})
			Assert.assertTrue(s, Shortcuts.isKey(s));
		for (String s : new String[] {
			"ctrl:KeyD",
			Shortcuts.KEY + "ctrl",
			Shortcuts.setting("ctrl", ""),
			Shortcuts.setting("shift", "KeyD"),
			Shortcuts.setting("ctrl", "Nowhere"),
		})
			Assert.assertFalse(s, Shortcuts.isKey(s));
	}

	/** Escape, two modifiers and a shortcut that does nothing begin none of those struck in a row. */
	@Test
	public void whatBeginsNoOther() {
		with(
			Shortcuts.setting("ctrl", "KeyD"),
			"copy",
			Shortcuts.setting("ctrl", "KeyF"),
			Gestes.NONE,
			Shortcuts.setting("alt", "escape"),
			"copy",
			Shortcuts.setting("ctrl+shift", ""),
			"copy"
		);
		Assert.assertEquals("[primary_d]", Shortcuts.steps(k).toString());
	}
}
