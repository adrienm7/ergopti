package keyboard;

import android.app.AlertDialog;
import android.view.KeyEvent;
import android.view.View;
import android.widget.ListView;
import java.util.ArrayList;
import java.util.List;
import org.junit.Assert;
import org.junit.Test;
import org.robolectric.shadows.ShadowAlertDialog;
import org.robolectric.shadows.ShadowToast;

/** The shortcuts struck several times or in a row, under the fingers: what the application receives, and what runs. */
public class StrikesTest extends Fingers {

	private static final String SAID = "text=";

	/** @param strikes A trigger, then the text it writes, and so on. */
	private void strikes(String... strikes) throws Exception {
		String[] all = new String[strikes.length + 8];
		String[] calm = { "caps", "false", "correct", "off", "learn", "false", "layout", "azerty" };
		System.arraycopy(calm, 0, all, 0, 8);
		for (int i = 0; i < strikes.length; i += 2) {
			all[8 + i] = Strikes.KEY + strikes[i];
			all[9 + i] = SAID + strikes[i + 1];
		}
		open(all);
	}

	private void chord(String modifier, String key) {
		down(modifier);
		tap(key);
		up(modifier);
	}

	@Test
	public void theSecondPressRunsAndTheFirstIsTheApplications() throws Exception {
		strikes("double-primary_c", "copied");
		down("left_ctrl");
		tap("KeyC");
		Assert.assertEquals("+ctrl_left +c/ctrl -c/ctrl", received());
		tap("KeyC");
		Assert.assertEquals("", received());
		up("left_ctrl");
		Assert.assertEquals("-ctrl_left", received());
		Assert.assertEquals("copied", text());
		// Too slow, or with another key between them, they are two copies.
		down("left_ctrl");
		tap("KeyC");
		pass(Shared.Defaults.SEQUENCES_TAP);
		tap("KeyC", "KeyV", "KeyC");
		up("left_ctrl");
		Assert.assertEquals("", text());
	}

	@Test
	public void aModifierStruckAloneCounts() throws Exception {
		strikes("double-shift", "two", "tap3-shift", "three");
		tap("left_shift", "left_shift", "left_shift");
		Assert.assertEquals("three", text());
		// Twice, once it is sure that no third one comes.
		tap("left_shift", "right_shift");
		Assert.assertEquals("", k.f.e.toString());
		pass(Shared.Defaults.SEQUENCES_TAP);
		Assert.assertEquals("two", text());
		// The capital of a letter is no tap.
		down("left_shift");
		tap("KeyC");
		up("left_shift");
		tap("left_shift");
		pass(Shared.Defaults.SEQUENCES_TAP);
		Assert.assertEquals("C", text());
	}

	@Test
	public void keysInARowRunAndNothingOfThemIsWritten() throws Exception {
		strikes("seq-primary_k-s", "saved", "seq-primary_k-primary_c", "closed");
		chord("left_ctrl", "KeyK");
		tap("KeyS");
		Assert.assertEquals("saved", text());
		chord("left_ctrl", "KeyK");
		chord("left_ctrl", "KeyC");
		Assert.assertEquals("closed", text());
		// Escape ends the wait and is nobody's; without a wait it is the application's.
		chord("left_ctrl", "KeyK");
		got.clear();
		tap("escape");
		Assert.assertEquals("", received());
		tap("escape");
		Assert.assertEquals("+escape -escape", received());
		// A key that goes on with nothing is written, and the next one too.
		chord("left_ctrl", "KeyK");
		tap("KeyE", "KeyS");
		Assert.assertEquals("es", text());
		// So is one that comes too late.
		chord("left_ctrl", "KeyK");
		pass(Shared.Defaults.SEQUENCES_NEXT);
		tap("KeyS");
		Assert.assertEquals("s", text());
	}

	@Test
	public void whatMayFollowIsSaidOnceTheNextKeyIsLate() throws Exception {
		strikes("seq-primary_k-s", "saved", "seq-primary_k-t-s", "sent");
		chord("left_ctrl", "KeyK");
		Assert.assertEquals("[]", offered().toString());
		pass(Shared.Sequences.HINT_MS);
		Assert.assertEquals("[S : « saved », T : autres touches…]", offered().toString());
		shot(fr, "strikes_wait");
		tap("KeyT");
		Assert.assertEquals("[]", offered().toString());
		pass(Shared.Sequences.HINT_MS);
		Assert.assertEquals("[S : « sent »]", offered().toString());
		// A finger strikes it there too.
		v.tips.get(0).run();
		Assert.assertEquals("[]", offered().toString());
		Assert.assertEquals("sent", text());
	}

	private List<String> offered() {
		List<String> all = new ArrayList<>();
		for (Tip t : v.tips) if (t.change) all.add(t.label);
		return all;
	}

	/** Those of one side win over those of either, and none counts while a shortcut waits for its next key. */
	@Test
	public void twoModifiersLetGoTogetherRun() throws Exception {
		strikes("seq-primary_k-s", "saved");
		Store.prefs(k)
			.edit()
			.putString(Shortcuts.setting("left_ctrl+left_shift", ""), SAID + "left")
			.putString(Shortcuts.setting("ctrl+shift", ""), SAID + "any")
			.commit();
		String[][] pairs = {
			{ "left_ctrl", "left_shift", "left" },
			{ "left_shift", "left_ctrl", "left" },
			{ "left_ctrl", "right_shift", "any" },
			{ "right_ctrl", "left_shift", "any" },
			{ "left_ctrl", "left_alt", "" },
		};
		for (String[] pair : pairs) {
			down(pair[0], pair[1]);
			up(pair[0], pair[1]);
			Assert.assertEquals(pair[0] + pair[1], pair[2], text());
		}
		down("left_ctrl", "left_shift");
		tap("KeyC");
		up("left_ctrl", "left_shift");
		Assert.assertEquals("", text());
		chord("left_ctrl", "KeyK");
		down("left_ctrl", "left_shift");
		up("left_ctrl", "left_shift");
		Assert.assertEquals("", text());
		tap("KeyS");
		Assert.assertEquals("saved", text());
	}

	/** A key with two roles keeps its own taps, and another field forgets what was struck in the last one. */
	@Test
	public void aKeyWithItsOwnTapsDoesNotCount() throws Exception {
		strikes("double-shift", "two");
		Store.prefs(k)
			.edit()
			.putBoolean(Roles.ON, true)
			.putString(Roles.tapKey("left_shift"), "none")
			.putString(Roles.tapKey("right_shift"), Roles.ITSELF)
			.commit();
		tap("left_shift", "left_shift");
		Assert.assertEquals("", text());
		tap("right_shift", "right_shift");
		Assert.assertEquals("two", text());
		tap("right_shift");
		k.onStartInput(k.i, false);
		tap("right_shift");
		Assert.assertEquals("", text());
	}

	@Test
	public void aKeyUnderAModifierRunsAnAction() throws Exception {
		strikes("seq-primary_k-primary_j", "closed");
		Store.prefs(k)
			.edit()
			.putString(Shortcuts.setting("ctrl", "KeyJ"), SAID + "joined")
			.commit();
		down("left_ctrl");
		event(KeyEvent.ACTION_DOWN, "KeyJ", 0);
		// Held down, it runs once.
		event(KeyEvent.ACTION_DOWN, "KeyJ", 1);
		up("KeyJ", "left_ctrl");
		Assert.assertEquals("+ctrl_left -ctrl_left", received());
		Assert.assertEquals("joined", text());
		tap("KeyJ");
		Assert.assertEquals("j", text());
		// While a shortcut waits for its next key, that key is its own.
		chord("left_ctrl", "KeyK");
		chord("left_ctrl", "KeyJ");
		Assert.assertEquals("closed", text());
	}

	// ----- The settings -----

	private void choose(String line) {
		AlertDialog d = ShadowAlertDialog.getLatestAlertDialog();
		Assert.assertTrue(line, d.isShowing());
		ListView l = d.getListView();
		for (int i = 0; i < l.getAdapter().getCount(); i++) if (line.equals(l.getAdapter().getItem(i))) {
			l.performItemClick(l.getAdapter().getView(i, null, l), i, i);
			settle();
			return;
		}
		Assert.fail("no line " + line);
	}

	@Test
	public void aShortcutIsMadeFromShortLists() throws Exception {
		strikes();
		Reglages a = page();
		a.show(Reglages.PHYSICAL);
		settle();
		View all = a.getWindow().getDecorView();
		press(all, Shared.Strikes.ADD);
		choose("Des touches l’une après l’autre");
		choose("Ctrl + …");
		choose("K");
		choose("S");
		choose(Shared.Strikes.FINISHED);
		choose("Tout sélectionner");
		Assert.assertEquals("all", Store.prefs(k).getString("sequence_seq-primary_k-s", ""));
		Assert.assertNotNull(says(all, "Ctrl + K, S"));
		press(all, Shared.Strikes.ADD);
		choose("2 appuis rapides");
		choose("Maj");
		choose("Copier");
		Assert.assertNotNull(says(all, "Maj, 2 appuis"));
		press(all, Shared.Texts.SHORTCUTS_ADD);
		choose("Ctrl gauche et Majuscule gauche ensemble");
		choose("Coller");
		Assert.assertNotNull(says(all, "Ctrl gauche et Majuscule gauche ensemble"));
		press(all, Shared.Texts.SHORTCUTS_ADD);
		choose("Alt + une touche");
		choose("Entrée");
		choose("Annuler");
		Assert.assertEquals("undo", Store.prefs(k).getString(Shortcuts.setting("alt", "enter"), ""));
		Assert.assertNotNull(says(all, "Alt + Entrée"));
		// A key that runs at once starts nothing longer, and the other way round.
		press(all, Shared.Strikes.ADD);
		choose("3 appuis rapides");
		choose("Alt + …");
		choose("Entrée");
		Assert.assertEquals("Alt + Entrée a déjà son propre raccourci clavier.", ShadowToast.getTextOfLatestToast());
		press(all, Shared.Texts.SHORTCUTS_ADD);
		choose("Ctrl + une touche");
		choose("K");
		Assert.assertEquals(
			"Il entre en conflit avec Ctrl + K, S : les deux commencent pareil.",
			ShadowToast.getTextOfLatestToast()
		);
		Assert.assertFalse(Store.prefs(k).contains(Shortcuts.setting("ctrl", "KeyK")));
		// What starts as another one does is refused, and says which.
		press(all, Shared.Strikes.ADD);
		choose("2 appuis rapides");
		choose("Ctrl + …");
		choose("K");
		Assert.assertEquals(
			"Il entre en conflit avec Ctrl + K, S : les deux commencent pareil.",
			ShadowToast.getTextOfLatestToast()
		);
		press(all, Shared.Strikes.ADD);
		choose("2 appuis rapides");
		choose("Maj");
		Assert.assertEquals("Maj, 2 appuis a déjà une action.", ShadowToast.getTextOfLatestToast());
		// It is taken away where its action is chosen.
		List<String> before = Strikes.triggers(Store.prefs(k));
		says(all, "Maj, 2 appuis");
		row(all, "Maj, 2 appuis");
		choose(Shared.Texts.SHORTCUTS_REMOVE);
		Assert.assertNull(says(all, "Maj, 2 appuis"));
		Assert.assertEquals(before.size() - 1, Strikes.triggers(Store.prefs(k)).size());
	}

	/** A key no shortcut can name is written as ever: an accent, a dead key, a sign under AltGr, a space. */
	@Test
	public void theKeysThatNameNothingAreWritten() throws Exception {
		strikes("double-shift", "two", "seq-primary_k-space", "spaced");
		tap("Digit2", "space");
		Assert.assertEquals("é ", text());
		tap("BracketLeft", "KeyE");
		Assert.assertEquals("ê", text());
		down("alt_gr");
		tap("KeyE");
		up("alt_gr");
		Assert.assertEquals("€", text());
		// Shift held down repeats: that is no second press.
		event(KeyEvent.ACTION_DOWN, "left_shift", 0);
		event(KeyEvent.ACTION_DOWN, "left_shift", 1);
		up("left_shift");
		pass(Shared.Defaults.SEQUENCES_TAP);
		Assert.assertEquals("", text());
		chord("left_ctrl", "KeyK");
		tap("space");
		Assert.assertEquals("spaced", text());
	}

	/** One switch for all of them: off, every key is the application's again. */
	@Test
	public void theSwitchStopsThemAll() throws Exception {
		strikes("double-primary_c", "copied");
		Store.prefs(k).edit().putBoolean(Shortcuts.ON, false).commit();
		down("left_ctrl");
		tap("KeyC", "KeyC");
		up("left_ctrl");
		Assert.assertEquals("", text());
	}

	@Test
	public void aModifierWhoseTapsAreTakenIsTold() throws Exception {
		strikes();
		Store.prefs(k).edit().putBoolean(Roles.ON, true).putString(Roles.tapKey("left_alt"), "escape").commit();
		Reglages a = page();
		a.show(Reglages.PHYSICAL);
		settle();
		press(a.getWindow().getDecorView(), Shared.Strikes.ADD);
		choose("2 appuis rapides");
		choose("Alt");
		Assert.assertEquals(Shared.Sequences.CLAIMED, ShadowToast.getTextOfLatestToast());
	}

	/** A shortcut of the application is struck with the letter of the layout when the user wants so, and so is a step. */
	@Test
	public void theStepIsTheLetterTheApplicationGets() throws Exception {
		strikes("double-primary_a", "all");
		int q = KeyEvent.KEYCODE_Q;
		Assert.assertEquals(q, Places.sent("KeyQ"));
		down("left_ctrl");
		tap("KeyQ", "KeyQ");
		Assert.assertEquals("", text());
		Store.prefs(k).edit().putString(Clavier.PHYSICAL_SHORTCUTS, "layout").commit();
		tap("KeyQ", "KeyQ");
		up("left_ctrl");
		Assert.assertEquals("all", text());
	}

	/** What each key is in a shortcut; one that no step names is none, whatever is held. */
	@Test
	public void whatAKeyIsInAStep() {
		Object[][] all = {
			{ KeyEvent.KEYCODE_A, "a" },
			{ KeyEvent.KEYCODE_Z, "z" },
			{ KeyEvent.KEYCODE_0, "0" },
			{ KeyEvent.KEYCODE_9, "9" },
			{ KeyEvent.KEYCODE_SPACE, "space" },
			{ KeyEvent.KEYCODE_ENTER, "enter" },
			{ KeyEvent.KEYCODE_PERIOD, "period" },
			{ KeyEvent.KEYCODE_COMMA, "comma" },
		};
		for (Object[] a : all) {
			Assert.assertEquals(a[1], Strikes.step((Integer) a[0], 0));
			Assert.assertEquals("primary_" + a[1], Strikes.step((Integer) a[0], KeyEvent.META_CTRL_ON));
		}
		for (int none : new int[] { KeyEvent.KEYCODE_F1, KeyEvent.KEYCODE_TAB, KeyEvent.KEYCODE_STAR })
			Assert.assertNull(Strikes.step(none, KeyEvent.META_CTRL_ON));
	}

	/** The last key a shortcut may have ends it: nothing is asked but its action. */
	@Test
	public void theLongestShortcutEndsByItself() throws Exception {
		strikes();
		Reglages a = page();
		a.show(Reglages.PHYSICAL);
		settle();
		press(a.getWindow().getDecorView(), Shared.Strikes.ADD);
		choose("Des touches l’une après l’autre");
		choose("Ctrl + …");
		choose("K");
		choose("S");
		choose("Ctrl + …");
		choose("C");
		choose("E");
		choose("Tout sélectionner");
		Assert.assertEquals("[seq-primary_k-s-primary_c-e]", Strikes.triggers(Store.prefs(k)).toString());
	}
}
