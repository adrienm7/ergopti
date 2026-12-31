package keyboard;

import android.app.AlertDialog;
import android.content.DialogInterface;
import android.os.SystemClock;
import android.view.KeyEvent;
import android.view.View;
import android.view.ViewGroup;
import android.widget.EditText;
import android.widget.ListView;
import ergopti.taphold.TapHoldData;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import org.junit.Assert;
import org.robolectric.RuntimeEnvironment;
import org.robolectric.shadows.ShadowAlertDialog;
import org.robolectric.shadows.ShadowLooper;

/**
 * The keys of a physical keyboard as fingers strike them: each goes down and up with the time, the place and the
 * modifiers Android gives, and the application says what it received.
 */
public abstract class Fingers extends Bench {

	static final int SHORT = 80,
		LONG = 700,
		BETWEEN = 30;

	/** What the application received, by Android or from the keyboard, one word for each event: « +ctrl_left », « -c ». */
	final List<String> got = new ArrayList<>();
	/** The modifiers under the fingers, as Android counts them, and the lock it keeps itself. */
	int state;
	boolean caps;
	int device;

	/** A field that also says which key events it received. */
	class Told extends Fake {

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
	static String name(int code) {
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

	void say(KeyEvent e) {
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

	String received() {
		String all = String.join(" ", got);
		got.clear();
		return all;
	}

	void open(String... settings) throws Exception {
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

	static int scan(String name) {
		for (String s : TapHoldData.KEYS) if (s.endsWith(" " + name)) return Integer.parseInt(s.split(" ")[0]);
		throw new AssertionError("no key " + name);
	}

	void event(int action, String name, int repeat) {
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

	static void pass(int ms) {
		ShadowLooper.idleMainLooper(ms, java.util.concurrent.TimeUnit.MILLISECONDS);
	}

	void down(String... names) {
		for (String name : names) {
			event(KeyEvent.ACTION_DOWN, name, 0);
			pass(BETWEEN);
		}
	}

	void up(String... names) {
		for (String name : names) {
			event(KeyEvent.ACTION_UP, name, 0);
			pass(BETWEEN);
		}
	}

	void tap(String... names) {
		for (String name : names) {
			event(KeyEvent.ACTION_DOWN, name, 0);
			pass(SHORT);
			up(name);
		}
	}

	String text() {
		String all = k.f.e.toString();
		k.f.e.clear();
		got.clear();
		return all;
	}

	/** Chooses a line of the window in sight. */
	void choose(String line) {
		AlertDialog d = ShadowAlertDialog.getLatestAlertDialog();
		Assert.assertTrue(line, d.isShowing());
		ListView l = d.getListView();
		List<String> all = new ArrayList<>();
		for (int i = 0; i < l.getAdapter().getCount(); i++) {
			all.add(l.getAdapter().getItem(i).toString());
			if (!line.equals(l.getAdapter().getItem(i))) continue;
			l.performItemClick(l.getAdapter().getView(i, null, l), i, i);
			settle();
			return;
		}
		Assert.fail("no line " + line + " in " + all);
	}

	private static EditText field(View v) {
		if (v instanceof EditText) return (EditText) v;
		if (v instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) v).getChildCount(); i++) {
			EditText t = field(((ViewGroup) v).getChildAt(i));
			if (t != null) return t;
		}
		return null;
	}

	/** Writes in the window in sight, then keeps it; null leaves what it says. */
	void answer(String text) {
		AlertDialog d = ShadowAlertDialog.getLatestAlertDialog();
		if (text != null) field(d.getWindow().getDecorView()).setText(text);
		d.getButton(DialogInterface.BUTTON_POSITIVE).performClick();
		settle();
	}

	/** Touches the line that says this. */
	void row(View all, String text) {
		View line = says(all, text);
		while (!line.isClickable()) line = (View) line.getParent();
		line.performClick();
		settle();
	}
}
