package keyboard;

import android.hardware.input.InputManager;
import android.os.SystemClock;
import android.view.InputDevice;
import android.view.KeyEvent;
import android.view.View;
import ergopti.taphold.TapHoldData;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import org.junit.Assert;
import org.junit.Test;
import org.robolectric.RuntimeEnvironment;
import org.robolectric.Shadows;
import org.robolectric.shadows.ShadowLooper;

/**
 * The keys of a physical keyboard as fingers strike them: each goes down and up with the time, the place and the
 * modifiers Android gives, and the application says what it received.
 */
public class KeysTest extends Bench {

	private static final int SHORT = 80,
		LONG = 700,
		BETWEEN = 30;

	/** What the application received, by Android or from the keyboard, one word for each event: « +ctrl_left », « -c ». */
	private final List<String> got = new ArrayList<>();
	/** The modifiers under the fingers, as Android counts them, and the lock it keeps itself. */
	private int state;
	private boolean caps;
	private int device;

	/** A field that also says which key events it received. */
	private class Told extends Fake {

		Told(View v) {
			super(v);
		}

		@Override
		public boolean sendKeyEvent(KeyEvent e) {
			say(e);
			return super.sendKeyEvent(e);
		}
	}

	/** The name of the constant: Android's own function answers with the number, without a phone. */
	private static String name(int code) {
		String start = "KEYCODE_";
		for (java.lang.reflect.Field f : KeyEvent.class.getFields())
			try {
				if (f.getName().startsWith(start) && f.getInt(null) == code) return f
					.getName()
					.substring(start.length())
					.toLowerCase(Locale.ROOT);
			} catch (IllegalAccessException e) {
				throw new AssertionError(e);
			}
		throw new AssertionError("key " + code);
	}

	private void say(KeyEvent e) {
		StringBuilder b = new StringBuilder(e.getAction() == KeyEvent.ACTION_DOWN ? "+" : "-");
		b.append(name(e.getKeyCode()));
		if (!KeyEvent.isModifierKey(e.getKeyCode())) {
			if (e.isCtrlPressed()) b.append("/ctrl");
			if (e.isShiftPressed()) b.append("/shift");
			if (e.isAltPressed()) b.append("/alt");
			if (e.isMetaPressed()) b.append("/meta");
		}
		got.add(b.toString());
	}

	private String received() {
		String all = String.join(" ", got);
		got.clear();
		return all;
	}

	private void open(String... settings) throws Exception {
		android.content.SharedPreferences.Editor e = Store.prefs(RuntimeEnvironment.getApplication()).edit();
		for (int i = 0; i < settings.length; i += 2) {
			if (settings[i + 1].matches("true|false")) e.putBoolean(settings[i], Boolean.parseBoolean(settings[i + 1]));
			else e.putString(settings[i], settings[i + 1]);
		}
		e.commit();
		start(1080);
		k.f = new Told(new View(k));
		k.onStartInput(k.i, false);
		k.onStartInputView(k.i, false);
		ready();
		lay();
		got.clear();
	}

	private static int scan(String name) {
		for (String s : TapHoldData.KEYS) if (s.endsWith(" " + name)) return Integer.parseInt(s.split(" ")[0]);
		throw new AssertionError("no key " + name);
	}

	private void event(int action, String name, int repeat) {
		int code = Places.sent(name),
			bits = Places.state(name);
		boolean down = action == KeyEvent.ACTION_DOWN;
		if (down) state |= bits;
		else if (bits != 0) {
			state &= ~bits;
			// The other key of the same modifier may still be down.
			for (String m : Places.modifiers()) if ((state & Places.side(m)) != 0) state |= Places.state(m);
		}
		if (name.equals("caps_lock") && down && repeat == 0) caps = !caps;
		long t = SystemClock.uptimeMillis();
		int meta = state | (caps ? KeyEvent.META_CAPS_LOCK_ON : 0);
		KeyEvent e = new KeyEvent(
			t,
			t,
			action,
			code == 0 ? KeyEvent.KEYCODE_COMMA : code,
			repeat,
			meta,
			device,
			scan(name)
		);
		boolean ours = down ? k.onKeyDown(code, e) : k.onKeyUp(code, e);
		if (!ours) k.f.sendKeyEvent(e);
	}

	private static void pass(int ms) {
		ShadowLooper.idleMainLooper(ms, java.util.concurrent.TimeUnit.MILLISECONDS);
	}

	private void down(String... names) {
		for (String name : names) {
			event(KeyEvent.ACTION_DOWN, name, 0);
			pass(BETWEEN);
		}
	}

	private void up(String... names) {
		for (String name : names) {
			event(KeyEvent.ACTION_UP, name, 0);
			pass(BETWEEN);
		}
	}

	private void tap(String... names) {
		for (String name : names) {
			event(KeyEvent.ACTION_DOWN, name, 0);
			pass(SHORT);
			up(name);
		}
	}

	private String text() {
		String all = k.f.e.toString();
		k.f.e.clear();
		got.clear();
		return all;
	}

	// ----- The layout -----

	/** Every key of every level, on layouts that fill them differently, writes what the layout says. */
	@Test
	public void everyLevelOfTheLayoutsWrites() throws Exception {
		open("caps", "false", "correct", "off", "point", "false", "learn", "false");
		for (String id : new String[] { "bepo", "ergol", "azerty", "qwerty", "neo2_new", "optimot", "dvorak_fr" }) {
			set("layout", id);
			Layout l = Store.layout(k, id);
			int written = 0;
			for (String code : l.rows.keySet()) {
				if (!Places.writes(code)) continue;
				for (int level = 0; level < 4; level++) {
					String v = l.at(code, level);
					if (v == null || Layout.isDead(v) || v.length() > 1 || v.equals(Hotstrings.MAGIC)) continue;
					// A letter before would make it an accent, a hotstring or an address.
					k.f.e.clear();
					if (level % 2 == 1) down("left_shift");
					if (level > 1) down("alt_gr");
					tap(code);
					if (level > 1) up("alt_gr");
					if (level % 2 == 1) up("left_shift");
					Assert.assertEquals(id + " " + code + " " + level, v, k.f.e.toString());
					written++;
				}
			}
			Assert.assertTrue(id + ": " + written, written > 90);
		}
	}

	@Test
	public void aDeadKeyWaitsForItsLetter() throws Exception {
		open("caps", "false", "correct", "off");
		// « ^ » then « a », on the layout of Ergopti; held down, the dead key stays one.
		down("Backslash");
		event(KeyEvent.ACTION_DOWN, "Backslash", 1);
		event(KeyEvent.ACTION_DOWN, "Backslash", 2);
		up("Backslash");
		tap("KeyA");
		Assert.assertEquals("â", text());
		tap("Backslash");
		down("left_shift");
		tap("KeyA");
		up("left_shift");
		Assert.assertEquals("Â", text());
	}

	@Test
	public void aKeyHeldDownWritesAgainAndTheStarOnlyOnce() throws Exception {
		open("caps", "false", "correct", "off", "learn", "false");
		event(KeyEvent.ACTION_DOWN, "KeyA", 0);
		for (int i = 1; i <= 3; i++) event(KeyEvent.ACTION_DOWN, "KeyA", i);
		up("KeyA");
		Assert.assertEquals("aaaa", text());
		// ★ is on the AltGr and Shift level of this key.
		k.f.e.append("bjr");
		android.text.Selection.setSelection(k.f.e, 3);
		down("left_shift", "alt_gr");
		event(KeyEvent.ACTION_DOWN, "BracketRight", 0);
		for (int i = 1; i <= 3; i++) event(KeyEvent.ACTION_DOWN, "BracketRight", i);
		up("BracketRight", "alt_gr", "left_shift");
		Assert.assertEquals("bonjour ", text());
	}

	/** Without a key after the left Shift, what the layout has there takes the corner; Apple swaps both. */
	@Test
	public void theShapeOfTheKeyboardMovesItsCorner() throws Exception {
		open("caps", "false", "correct", "off");
		String[][] wanted = {
			{ Places.ISO, "$", "ê" },
			{ Places.ANSI, "ê", "ê" },
			{ Places.APPLE, "ê", "$" },
		};
		for (String[] w : wanted) {
			set(Keyboards.key("", Keyboards.SHAPE), w[0]);
			tap("Backquote");
			Assert.assertEquals(w[0], w[1], text());
			tap("IntlBackslash");
			Assert.assertEquals(w[0], w[2], text());
		}
		// A layout made for such a keyboard already has it there.
		set(Keyboards.key("", Keyboards.SHAPE), Places.ANSI, "layout", "ergopti_ansi");
		tap("Backquote");
		Assert.assertEquals("ê", text());
	}

	private void plug(int id, String digest, String name) {
		InputDevice d = new InputDevice.Builder()
			.setId(id)
			.setName(name)
			.setDescriptor(digest)
			.setSources(InputDevice.SOURCE_KEYBOARD)
			.build();
		Shadows.shadowOf((InputManager) k.getSystemService(android.content.Context.INPUT_SERVICE)).addInputDevice(d);
	}

	/** Two keyboards at once, each with its layout; the screen keeps its own. */
	@Test
	public void eachKeyboardKeepsItsLayout() throws Exception {
		open("caps", "false", "correct", "off");
		plug(7, "seven", "Étui");
		plug(8, "eight", "Bureau");
		set(Keyboards.key("eight", Keyboards.LAYOUT), "bepo");
		device = 7;
		tap("KeyA");
		device = 8;
		tap("KeyW");
		device = 7;
		tap("KeyW");
		Assert.assertEquals("aéy", text());
		Assert.assertEquals("[eight, seven]", Keyboards.seen(Store.prefs(k)).toString());
		Assert.assertFalse("The name of a keyboard may be that of a person", Backup.write(k).contains("Étui"));
		device = 8;
		tap("KeyW");
		Assert.assertEquals("bepo", ((Layout) g("layout")).id);
		k.raise();
		Assert.assertEquals("ergopti", ((Layout) g("layout")).id);
		// A layout that a backup took away leaves its place to the usual one.
		text();
		for (String gone : new String[] { "own-gone", "gone" }) {
			set(Keyboards.key("eight", Keyboards.LAYOUT), gone);
			tap("KeyW");
			Assert.assertEquals("y", text());
		}
	}

	// ----- What is the application's -----

	@Test
	public void aShortcutReachesTheApplicationAsItIs() throws Exception {
		open();
		down("left_ctrl");
		tap("KeyC");
		up("left_ctrl");
		Assert.assertEquals("+ctrl_left +c/ctrl -c/ctrl -ctrl_left", received());
		down("left_ctrl", "left_shift");
		tap("KeyZ");
		up("left_shift", "left_ctrl");
		Assert.assertEquals("+ctrl_left +shift_left +z/ctrl/shift -z/ctrl/shift -shift_left -ctrl_left", received());
		tap("ArrowLeft", "F5", "escape", "tab");
		Assert.assertEquals("+dpad_left -dpad_left +f5 -f5 +escape -escape +tab -tab", received());
		eq("");
		// The letter of the layout, for who wants it: « c » of Ergopti is on the key « O ».
		set(Clavier.PHYSICAL_SHORTCUTS, "layout");
		down("left_ctrl");
		tap("KeyO");
		up("left_ctrl");
		Assert.assertEquals("+ctrl_left +c/ctrl -c/ctrl -ctrl_left", received());
	}

	/** The application hears of no release without its press, nor the reverse. */
	@Test
	public void aKeyThatWroteIsNotReleasedInTheApplication() throws Exception {
		open("caps", "false");
		tap("KeyA", "space");
		Assert.assertEquals("", received());
		// Held while the user turns to another field: its release is still ours.
		event(KeyEvent.ACTION_DOWN, "KeyA", 0);
		k.onStartInput(k.i, false);
		up("KeyA");
		Assert.assertEquals("", received());
	}

	/** Enter goes to the application, after the word it ends. */
	@Test
	public void enterEndsAWordThenReachesTheApplication() throws Exception {
		open("mine", "zzq = un texte\n", "caps", "false");
		k.f.e.append("zzq");
		android.text.Selection.setSelection(k.f.e, 3);
		tap("enter");
		Assert.assertEquals("+enter -enter", received());
		eq("un texte");
	}

	/** The last word of a line is corrected as by the Enter of the screen, which writes the new line once; a message is still sent by the application. */
	@Test
	public void enterCorrectsTheLastWordOfALine() throws Exception {
		open("caps", "false");
		int line = android.text.InputType.TYPE_CLASS_TEXT;
		k.i.inputType = line | android.text.InputType.TYPE_TEXT_FLAG_MULTI_LINE;
		begin("il faut fiare");
		tap("enter");
		Assert.assertEquals("", received());
		Assert.assertEquals("il faut faire\n", k.f.e.toString());
		k.i.inputType = line;
		begin("il faut fiare");
		tap("enter");
		Assert.assertEquals("+enter -enter", received());
		Assert.assertEquals("il faut faire", k.f.e.toString());
		// The key belongs to the application, hotstring or not, when no line follows.
		k.i.inputType = line | android.text.InputType.TYPE_TEXT_FLAG_MULTI_LINE;
		k.i.imeOptions = android.view.inputmethod.EditorInfo.IME_ACTION_SEND;
		begin("il faut faire");
		tap("enter");
		Assert.assertEquals("+enter -enter", received());
		k.i.imeOptions = android.view.inputmethod.EditorInfo.IME_ACTION_NONE;
		begin("il faut fiare");
		tap("enter");
		Assert.assertEquals("", received());
		Assert.assertEquals("il faut faire\n", k.f.e.toString());
		k.i.imeOptions =
			android.view.inputmethod.EditorInfo.IME_FLAG_NO_ENTER_ACTION |
			android.view.inputmethod.EditorInfo.IME_ACTION_SEND;
		begin("il faut fiare");
		tap("enter");
		Assert.assertEquals("", received());
		Assert.assertEquals("il faut faire\n", k.f.e.toString());
	}

	/** Where no text is written, a terminal, a game or no field at all, every key goes to the application, up and down. */
	@Test
	public void theKeysStayWhereNoTextIsWritten() throws Exception {
		open("caps", "false");
		k.i.inputType = android.text.InputType.TYPE_NULL;
		begin("");
		tap("KeyA");
		Assert.assertEquals("+a -a", received());
		eq("");
		k.i.inputType = android.text.InputType.TYPE_CLASS_TEXT;
		begin("");
		tap("KeyA");
		eq("a");
		// The volume is Android's, and a key without a place is no key of a keyboard.
		for (int code : new int[] { KeyEvent.KEYCODE_VOLUME_UP, KeyEvent.KEYCODE_A }) {
			KeyEvent e = new KeyEvent(0, 0, KeyEvent.ACTION_DOWN, code, 0, 0, device, 0);
			Assert.assertFalse(name(code), k.onKeyDown(code, e));
		}
		k.f = null;
		KeyEvent e = new KeyEvent(0, 0, KeyEvent.ACTION_DOWN, KeyEvent.KEYCODE_A, 0, 0, device, scan("KeyA"));
		Assert.assertFalse(k.onKeyDown(KeyEvent.KEYCODE_A, e));
		Assert.assertFalse(k.onKeyUp(KeyEvent.KEYCODE_A, KeyEvent.changeAction(e, KeyEvent.ACTION_UP)));
	}

	/** Another field of this kind, which holds a text already. */
	private void begin(String text) {
		k.f.e.clear();
		k.onStartInput(k.i, false);
		k.onStartInputView(k.i, false);
		k.f.e.append(text);
		android.text.Selection.setSelection(k.f.e, text.length());
		got.clear();
	}

	/** In a search of the keyboard, the keys stay there: neither Backspace nor Enter reaches the application behind. */
	@Test
	public void theSearchOfAPageKeepsItsKeys() throws Exception {
		open("caps", "false", "correct", "off");
		Emojis page = picker();
		PageInput s = new PageInput(page, () -> {});
		k.typing(s);
		tap("KeyA", "KeyS", "backspace");
		Assert.assertEquals("a", s.toString());
		tap("enter");
		Assert.assertEquals("", received());
		eq("");
	}

	@Test
	public void aSentenceMayBeginWithACapital() throws Exception {
		open("caps", "true", "correct", "off");
		tap("KeyA");
		Assert.assertEquals("a", text());
		set("layout", "ergopti");
		Store.prefs(k).edit().putBoolean(Clavier.PHYSICAL_CAPS, true).commit();
		k.onStartInputView(k.i, false);
		tap("KeyA", "KeyA");
		Assert.assertEquals("Aa", text());
	}

	// ----- Two roles -----

	private void roles(String... settings) throws Exception {
		String[] all = new String[settings.length + 6];
		System.arraycopy(new String[] { Roles.ON, "true", "caps", "false", "correct", "off" }, 0, all, 0, 6);
		System.arraycopy(settings, 0, all, 6, settings.length);
		open(all);
	}

	/** Caps Lock as the computers advise it: Enter when tapped, Ctrl when held; the capitals it locks for Android are not ours. */
	@Test
	public void capsLockIsEnterThenCtrl() throws Exception {
		roles();
		tap("caps_lock");
		Assert.assertEquals("+ctrl_left -ctrl_left +enter -enter", received());
		k.f.e.clear();
		tap("KeyA");
		Assert.assertEquals("a", text());
		down("caps_lock");
		tap("KeyC");
		up("caps_lock");
		Assert.assertEquals("+ctrl_left +c/ctrl -c/ctrl -ctrl_left", received());
		eq("");
		// Held alone for long: neither.
		down("caps_lock");
		pass(LONG);
		up("caps_lock");
		Assert.assertEquals("+ctrl_left -ctrl_left", received());
	}

	@Test
	public void aTapMayLockTheCapitals() throws Exception {
		roles(
			Roles.tapKey("caps_lock"),
			"escape",
			Roles.holdKey("caps_lock"),
			Roles.ITSELF,
			Roles.tapKey("right_shift"),
			"caps_lock"
		);
		tap("caps_lock");
		Assert.assertEquals("+escape -escape", received());
		tap("KeyA", "right_shift", "KeyA", "Backquote", "right_shift", "KeyA");
		Assert.assertEquals("aA$a", text());
	}

	@Test
	public void theOneShotShiftGivesOneCapital() throws Exception {
		roles();
		tap("right_ctrl", "KeyA", "KeyA");
		Assert.assertEquals("Aa", text());
		// As the computers: « , » becomes « ; » with its space, and a dead key keeps it for its letter.
		tap("right_ctrl", "KeyV");
		Assert.assertEquals(" ;", text());
		tap("right_ctrl", "Backslash", "KeyA");
		Assert.assertEquals("Â", text());
		// A shortcut is no letter.
		tap("right_ctrl");
		received();
		down("left_ctrl");
		tap("KeyC");
		up("left_ctrl");
		Assert.assertEquals("+ctrl_left +c/ctrl -c/ctrl -ctrl_left", received());
		// It waits two seconds.
		k.onStartInput(k.i, false);
		tap("right_ctrl");
		pass(2100);
		tap("KeyA");
		Assert.assertEquals("a", text());
	}

	/** Space holding Shift: typed fast over a letter it is a space, and held it gives capitals. */
	@Test
	public void spaceMayHoldShift() throws Exception {
		roles(Roles.holdKey("space"), "shift");
		tap("KeyA");
		down("space", "KeyA");
		up("space", "KeyA");
		Assert.assertEquals("a a", text());
		down("space", "KeyA");
		up("KeyA", "space");
		Assert.assertEquals("A", text());
		// Time alone decides, without another key.
		event(KeyEvent.ACTION_DOWN, "space", 0);
		pass(TapHoldData.ACTIVATION_MS);
		Assert.assertEquals("", received());
		pass(5);
		Assert.assertEquals("+shift_left", received());
		up("space");
		Assert.assertEquals("-shift_left", received());
	}

	@Test
	public void theLayerMovesAndSelects() throws Exception {
		roles();
		k.f.e.append("un deux");
		android.text.Selection.setSelection(k.f.e, 7);
		down("left_alt");
		tap("KeyK");
		Assert.assertEquals("+dpad_left -dpad_left", received());
		tap("KeyI", "KeyW", "KeyV", "alt_gr");
		Assert.assertEquals(
			"+dpad_left/shift -dpad_left/shift +move_home/ctrl -move_home/ctrl +move_end -move_end +enter -enter +escape -escape",
			received()
		);
		// Three words at once, then one again; what moves a window does nothing, and writes nothing.
		tap("Digit3", "KeyJ", "KeyJ", "KeyN");
		String word = "+dpad_left/ctrl -dpad_left/ctrl";
		Assert.assertEquals(String.join(" ", word, word, word, word), received());
		// Held down, an arrow goes on.
		event(KeyEvent.ACTION_DOWN, "KeyL", 0);
		event(KeyEvent.ACTION_DOWN, "KeyL", 1);
		up("KeyL", "left_alt");
		Assert.assertEquals("+dpad_right -dpad_right +dpad_right -dpad_right", received());
		eq("un deux");
		tap("left_alt");
		Assert.assertEquals("+del -del", received());
	}

	@Test
	public void aTapMayDoWhatTheKeyboardDoes() throws Exception {
		roles(Roles.tapKey("right_shift"), "lastlayout");
		Store.prefs(k).edit().putString("last", "ergopti,qwerty").commit();
		tap("right_shift");
		Assert.assertEquals("qwerty", Store.prefs(k).getString("layout", ""));
		tap("KeyQ");
		Assert.assertEquals("q", text());
	}

	/** CapsWord holds for these keys: only the end of the word stops it, no shortcut nor other role of a key. */
	@Test
	public void capsWordHoldsUntilTheEndOfTheWord() throws Exception {
		roles(
			Roles.tapKey("caps_lock"),
			"escape",
			Roles.holdKey("caps_lock"),
			"left_ctrl",
			Roles.tapKey("right_shift"),
			"capsword"
		);
		tap("right_shift", "KeyA");
		down("caps_lock");
		tap("KeyC");
		up("caps_lock");
		Assert.assertTrue(received(), v.capsWord);
		tap("KeyA");
		got.clear();
		tap("caps_lock");
		Assert.assertEquals("+ctrl_left -ctrl_left +escape -escape", received());
		tap("KeyA", "space", "KeyA");
		Assert.assertEquals("AAA a", text());
		Assert.assertFalse(v.capsWord);
	}

	/** A modifier let go where the keyboard could not hear of it is not held for ever; one that Android alone tells counts. */
	@Test
	public void aLostReleaseIsFound() throws Exception {
		roles();
		down("left_ctrl");
		received();
		state = 0;
		tap("KeyA");
		Assert.assertEquals("a", k.f.e.toString());
		k.f.e.clear();
		got.clear();
		// The sticky keys of Android: a state, and no key.
		state = Places.state("left_ctrl");
		tap("KeyC");
		Assert.assertEquals("+c/ctrl -c/ctrl", received());
		state = Places.state("left_shift");
		tap("KeyA");
		Assert.assertEquals("A", text());
	}

	/** Caps Lock that the user already made a Ctrl in Android: here it has its own two roles, not both. */
	@Test
	public void aKeyChangedInAndroidHasOnlyItsRolesHere() throws Exception {
		roles(Roles.holdKey("caps_lock"), "shift");
		int ctrl = KeyEvent.KEYCODE_CTRL_LEFT;
		k.onKeyDown(ctrl, new KeyEvent(0, 0, 0, ctrl, 0, Places.state("left_ctrl"), 0, scan("caps_lock")));
		pass(BETWEEN);
		state = Places.state("left_ctrl");
		tap("KeyA");
		Assert.assertEquals("A", text());
	}

	/** The key of the letter for a shortcut, where the layout has one: « é » has none, and stays the key of its place. */
	@Test
	public void aLetterWithoutAKeyKeepsItsPlaceInAShortcut() throws Exception {
		open(Clavier.PHYSICAL_SHORTCUTS, "layout");
		down("right_ctrl");
		tap("KeyZ", "Backslash", "ArrowLeft");
		up("right_ctrl");
		Assert.assertEquals(
			"+ctrl_right +z/ctrl -z/ctrl +comma/ctrl -comma/ctrl +dpad_left/ctrl -dpad_left/ctrl -ctrl_right",
			received()
		);
	}

	/** Either Ctrl chooses a suggestion, once however long the digit is held. */
	@Test
	public void theRightCtrlChoosesToo() throws Exception {
		open(Clavier.PHYSICAL_PICK, "ctrl", "caps", "false");
		tap("KeyN", "KeyE");
		shot(fr, "keys_bar");
		String first = v.tips.get(0).label;
		down("right_ctrl");
		event(KeyEvent.ACTION_DOWN, "Digit1", 0);
		shot(fr, "keys_bar");
		event(KeyEvent.ACTION_DOWN, "Digit1", 1);
		up("Digit1", "right_ctrl");
		eq(first + " ");
	}

	/** Leaving a field lets go of what a key held there. */
	@Test
	public void anotherFieldStartsWithNothingHeld() throws Exception {
		roles();
		down("caps_lock");
		Assert.assertEquals("+ctrl_left", received());
		k.onStartInput(k.i, false);
		Assert.assertEquals("-ctrl_left", received());
		tap("KeyA");
		Assert.assertEquals("a", text());
		up("caps_lock");
		Assert.assertEquals("", k.f.e.toString());
	}

	/** Turned off, or changed, at once. */
	@Test
	public void theRolesFollowTheSettings() throws Exception {
		roles();
		tap("caps_lock");
		down("caps_lock");
		Assert.assertEquals("+ctrl_left -ctrl_left +enter -enter +ctrl_left", received());
		// Changed while a key holds Ctrl: it is let go, and that key says no more.
		Store.prefs(k).edit().putBoolean(Roles.ON, false).commit();
		Assert.assertEquals("-ctrl_left", received());
		up("caps_lock");
		received();
		k.f.e.clear();
		caps = false;
		tap("caps_lock");
		Assert.assertEquals("+caps_lock -caps_lock", received());
		tap("KeyA");
		Assert.assertEquals("A", text());
	}

	/** What a page offers can be kept, once what it needs is given; and is refused without it. */
	private static void keeps(String setting, String action) {
		if (Needs.asks(action)) {
			Assert.assertFalse(action, Known.takes(setting, action));
			action = Needs.of(action, action.equals(Needs.WRAP) ? "(" : "ergopti.fr");
		}
		Assert.assertTrue(action, Known.takes(setting, action));
	}

	@Test
	public void whatIsOfferedCanBeKept() {
		Assert.assertEquals(Roles.KEYS.length, Roles.KEY_NAMES.length);
		Assert.assertEquals(Roles.TAPS.length, Roles.TAP_NAMES.length);
		Assert.assertEquals(Roles.HOLDS.length, Roles.HOLD_NAMES.length);
		for (String id : Roles.KEYS) {
			for (String tap : Roles.TAPS) keeps(Roles.tapKey(id), tap);
			for (String hold : Roles.HOLDS) Assert.assertTrue(hold, Known.takes(Roles.holdKey(id), hold));
			Assert.assertTrue(id, Known.takes(Roles.tapKey(id), Roles.advised(id, false)));
			Assert.assertTrue(id, Known.takes(Roles.holdKey(id), Roles.advised(id, true)));
		}
		Assert.assertFalse(Known.takes(Roles.tapKey("space"), "alt_tab_monitor"));
		// The advice of the computers, where a phone can follow it.
		Assert.assertEquals("copy", Roles.advised("left_shift", false));
		Assert.assertEquals(Roles.ITSELF, Roles.advised("tab", false));
		Assert.assertEquals(Roles.NAV, Roles.advised("left_alt", true));
	}

	// ----- Several taps, the home row, the layer of the user -----

	/** The clipboard actions the field was asked for. */
	private final List<Integer> asked = new ArrayList<>();

	private void asks() {
		k.f = new Told(new View(k)) {
			@Override
			public boolean performContextMenuAction(int id) {
				asked.add(id);
				return true;
			}
		};
	}

	/** Shift tapped copies, tapped twice cuts, and is Shift as ever; Ctrl pastes, then pastes plain text. */
	@Test
	public void twoTapsDoSomethingElse() throws Exception {
		roles();
		asks();
		tap("left_shift");
		Assert.assertEquals("[" + android.R.id.copy + "]", asked.toString());
		tap("left_shift");
		Assert.assertEquals("[" + android.R.id.copy + ", " + android.R.id.cut + "]", asked.toString());
		asked.clear();
		pass(LONG);
		tap("left_ctrl");
		Assert.assertEquals("a second tap may follow", "[]", asked.toString());
		pass(TapHoldData.ACTIVATION_MS + 5);
		Assert.assertEquals("[" + android.R.id.paste + "]", asked.toString());
		tap("left_ctrl", "left_ctrl");
		Assert.assertEquals("[" + android.R.id.paste + ", " + android.R.id.pasteAsPlainText + "]", asked.toString());
		asked.clear();
		pass(LONG);
		down("left_shift");
		tap("KeyA");
		up("left_shift");
		Assert.assertEquals("A", text());
		Assert.assertEquals("[]", asked.toString());
		// The Shift changed by the user keeps nothing of what came with the advised one.
		set(Roles.tapKey("left_shift"), "escape");
		text();
		tap("left_shift", "left_shift");
		Assert.assertEquals("+shift_left -shift_left +escape -escape +shift_left -shift_left +escape -escape", received());
	}

	/** A key that only has a third tap still writes its first two, and a hold after a tap is its own. */
	@Test
	public void theTapsBeforeAreNotLost() throws Exception {
		roles(Roles.againKey("space", 3, false), "undo", Roles.againKey("right_shift", 2, true), "ctrl");
		tap("space", "space", "KeyA");
		Assert.assertEquals("  a", k.f.e.toString().replace(". ", "  "));
		text();
		tap("right_shift");
		down("right_shift");
		tap("KeyC");
		up("right_shift");
		Assert.assertTrue(received().contains("+c/ctrl -c/ctrl"));
	}

	@Test
	public void theHomeRowHoldsForTheOtherHand() throws Exception {
		open(HomeKeys.ON, "true", "caps", "false", "correct", "off");
		// Typed fast, letters stay letters, in their order.
		down("KeyD");
		down("KeyL");
		up("KeyD", "KeyL");
		tap("KeyF", "KeyJ");
		Assert.assertEquals("etus", text());
		pass(LONG);
		// The left index held is Shift for the right hand.
		down("KeyF");
		tap("KeyL");
		up("KeyF");
		Assert.assertEquals("T", text());
		pass(LONG);
		// The middle finger is Ctrl: the shortcut goes to the application.
		down("KeyD");
		pass(300);
		tap("KeyJ");
		up("KeyD");
		Assert.assertEquals("+ctrl_left +j/ctrl -j/ctrl -ctrl_left", received());
		eq("");
		pass(LONG);
		// A letter that waits does not follow the user to another field.
		event(KeyEvent.ACTION_DOWN, "KeyF", 0);
		k.onStartInput(k.i, false);
		up("KeyF");
		pass(LONG);
		eq("");
		Assert.assertEquals("", received());
	}

	/** On the layer, a letter of the left hand is a modifier for the next key. */
	@Test
	public void aLetterIsAOneShotModifierOnTheLayer() throws Exception {
		roles(HomeKeys.ONCE, "true");
		down("left_alt");
		tap("KeyF");
		received();
		tap("KeyK");
		up("left_alt");
		String said = received();
		Assert.assertTrue(said, said.contains("+dpad_left/shift -dpad_left/shift"));
		tap("KeyF");
		Assert.assertEquals("off the layer it is a letter", "u", text());
	}

	@Test
	public void theUserChangesTheLayer() throws Exception {
		roles(
			Navigation.KEY + "KeyQ",
			"redo",
			Navigation.KEY + "KeyK",
			Navigation.LETTER,
			Navigation.KEY + "KeyL",
			Navigation.NONE
		);
		Assert.assertEquals("!redo", Navigation.on(Store.prefs(k), "KeyQ"));
		down("left_alt");
		tap("KeyK", "KeyL");
		up("left_alt");
		Assert.assertEquals("n", text());
		Assert.assertEquals("Ctrl + Maj + →", Navigation.said("KeyP"));
		for (String key : Navigation.keys()) {
			Assert.assertFalse(key, Navigation.said(key).isEmpty());
			for (String v : Navigation.VALUES) keeps(Navigation.KEY + key, v);
		}
		Assert.assertFalse(Known.takes(Navigation.KEY + "KeyK", "fly"));
	}

	// ----- The settings -----

	@Test
	@org.robolectric.annotation.Config(qualifiers = "w390dp-h3400dp-notnight-320dpi")
	public void thePageShowsEachKeyboardAndEachRole() throws Exception {
		roles();
		plug(7, "seven", "Étui à touches");
		device = 7;
		tap("KeyA");
		set(Keyboards.key("seven", Keyboards.LAYOUT), "bepo");
		Reglages a = page();
		a.show(Reglages.PHYSICAL);
		settle();
		View all = a.getWindow().getDecorView();
		shot(all, "physical_page");
		for (String said : new String[] {
			"Étui à touches",
			"bépo",
			"Entrée ; maintenue : Ctrl",
			"Copier ; maintenue : Majuscule ; deux fois : Couper",
		})
			Assert.assertNotNull(said, says(all, said));
		// A key has its six choices in a window, and its line says what was chosen there.
		row(all, "Verr. Maj");
		android.app.AlertDialog window = org.robolectric.shadows.ShadowAlertDialog.getLatestAlertDialog();
		View inside = window.getWindow().getDecorView();
		settle();
		for (String said : new String[] { "Tapée", "Maintenue après deux tapes" })
			Assert.assertNotNull(said, says(inside, said));
		Store.prefs(k).edit().putString(Roles.tapKey("caps_lock"), "escape").commit();
		window.dismiss();
		settle();
		Assert.assertNotNull(says(all, "Échap ; maintenue : Ctrl"));
		row(all, "Ses touches");
		window = org.robolectric.shadows.ShadowAlertDialog.getLatestAlertDialog();
		shot(window.getWindow().getDecorView(), "physical_layer");
		Assert.assertNotNull(Navigation.said("KeyI"), says(window.getWindow().getDecorView(), "Conseillé : Maj + ←"));
		window.dismiss();
		Store.prefs(k)
			.edit()
			.putBoolean(HomeKeys.ON, true)
			.putString(Navigation.KEY + "KeyK", "undo")
			.commit();
		a.show(Reglages.PHYSICAL);
		settle();
		shot(all, "physical_page");
		Assert.assertNotNull(says(all, "1 touche changée"));
		Assert.assertNotNull(says(all, "Système, Alt, Ctrl, Majuscule"));
		// Its layout is chosen in the list of all of them, or follows the screen again.
		row(all, "bépo");
		android.app.AlertDialog list = org.robolectric.shadows.ShadowAlertDialog.getLatestAlertDialog();
		list.getButton(android.content.DialogInterface.BUTTON_NEUTRAL).performClick();
		settle();
		Assert.assertEquals(Keyboards.SAME, Keyboards.layout(Store.prefs(k), "seven"));
		row(all, "Comme à l’écran");
		list = org.robolectric.shadows.ShadowAlertDialog.getLatestAlertDialog();
		Chooser chooser = chooser(list.getWindow().getDecorView());
		java.lang.reflect.Field host = Chooser.class.getDeclaredField("host");
		host.setAccessible(true);
		((Chooser.Host) host.get(chooser)).chosen("ergol");
		settle();
		Assert.assertEquals("ergol", Keyboards.layout(Store.prefs(k), "seven"));
		Assert.assertEquals("the layout of the screen stays", "", Store.prefs(k).getString("layout", ""));
		press(all, "Oublier ce clavier");
		Assert.assertEquals("[]", Keyboards.seen(Store.prefs(k)).toString());
		Assert.assertFalse(Store.prefs(k).contains(Keyboards.key("seven", Keyboards.LAYOUT)));
		a.show(Reglages.PHYSICAL);
		settle();
		Assert.assertNotNull(says(all, "Aucun clavier branché n’a encore écrit ici."));
	}

	/** Touches the line that says this. */
	private void row(View all, String text) {
		View line = says(all, text);
		while (!line.isClickable()) line = (View) line.getParent();
		line.performClick();
		settle();
	}

	private static Chooser chooser(View w) {
		if (w instanceof Chooser) return (Chooser) w;
		if (w instanceof android.view.ViewGroup) for (int i = 0; i < ((android.view.ViewGroup) w).getChildCount(); i++) {
			Chooser c = chooser(((android.view.ViewGroup) w).getChildAt(i));
			if (c != null) return c;
		}
		return null;
	}

	/** Android is asked for its page of physical keyboards, or for all of its keyboards where it has none. */
	@Test
	public void thePageOfAndroidOpens() throws Exception {
		open();
		Reglages a = page();
		a.show(Reglages.PHYSICAL);
		settle();
		row(a.getWindow().getDecorView(), "Clavier physique d’Android");
		Assert.assertEquals(
			android.provider.Settings.ACTION_HARD_KEYBOARD_SETTINGS,
			Shadows.shadowOf(a).getNextStartedActivity().getAction()
		);
	}
}
