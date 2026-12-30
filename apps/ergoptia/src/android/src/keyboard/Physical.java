package keyboard;

import android.content.SharedPreferences;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.view.KeyCharacterMap;
import android.view.KeyEvent;
import android.view.inputmethod.InputConnection;
import ergopti.shortcuts.ReleaseChord;
import ergopti.shortcuts.Sequences;
import ergopti.shortcuts.Session;
import ergopti.taphold.Binding;
import ergopti.taphold.Event;
import ergopti.taphold.HomeRow;
import ergopti.taphold.Host;
import ergopti.taphold.TapHold;
import ergopti.taphold.TapHoldData;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;

/**
 * The keys of a Bluetooth or USB keyboard. Each goes through the engine of the keys with two roles, then writes with the
 * layout, or reaches the application: untouched when nothing changed it, so that its shortcuts stay its own; made anew
 * when a hold gives it a modifier the finger is not on.
 */
final class Physical implements Host, HomeRow.Host, Session.Host {

	private final Clavier k;
	private final Handler hand = new Handler(Looper.getMainLooper());
	private TapHold engine;
	/** The letters that hold a modifier, in front of the engine; null while they are letters. */
	private HomeRow row;
	/** The shortcuts struck several times or in a row, or null without any. */
	private Session strikes;
	/** What the keys with two roles do. */
	private Map<String, Binding> roles;
	/** The keyboard that gave the last key: its own layout, or nothing, and its shape. */
	private String own = Keyboards.SAME,
		shape = Places.ISO;
	private int from = Integer.MIN_VALUE;
	/** The last event of each key: what the application would have received. */
	private final Map<String, KeyEvent> seen = new HashMap<String, KeyEvent>();

	/** Who got each key that went down: its release goes to the same. */
	private enum To {
		/** The application, by Android itself. */
		ANDROID,
		/** The application, by an event of ours. */
		SENT,
		/** Nobody: it wrote or did something here. */
		HERE,
	}

	private final Map<String, To> given = new HashMap<String, To>();
	/** The letter each key was sent as for a shortcut that follows the layout, null for its own event. */
	private final Map<String, int[]> sent = new HashMap<String, int[]>();
	/** The modifiers the application believes down. */
	private final Set<String> down = new HashSet<String>();
	/** The modifiers Android tells of and no key gave: those of its sticky keys, or held since before the field. */
	private int strays;
	/** The modifiers down for Android, on the last key. */
	private int system;
	/** The lock of capitals of Android, and ours when a tap is that key. */
	private boolean caps, lock;
	/** Two modifiers pressed and released with nothing between them, which may have an action of their own. */
	private ReleaseChord pair;
	/** How many times the next key of the layer acts. */
	private int times = 1;
	private long last;
	private final Runnable due = new Runnable() {
		public void run() {
			pass(now(SystemClock.uptimeMillis()));
			wake();
		}
	};

	/** What may follow is shown once the next key is late. */
	private final Runnable hint = new Runnable() {
		public void run() {
			hinted = true;
			k.follows(Strikes.hint(k, strikes.engine()));
		}
	};
	private boolean hinted;

	Physical(Clavier k) {
		this.k = k;
	}

	// ----- The keyboard in use -----

	/** The layout of the keyboard in use, or the usual one. */
	String layout(String usual) {
		return own.isEmpty() ? usual : own;
	}

	/** The keys of the screen are back, with the layout of the screen. */
	void leave() {
		own = Keyboards.SAME;
		from = Integer.MIN_VALUE;
	}

	/** Another field: what is held there is let go, what the fingers still hold is told by Android. */
	void field() {
		if (engine == null) return;
		play(engine.releaseAll());
		pair = Shortcuts.pairs(Store.prefs(k));
		down.clear();
		hand.removeCallbacks(due);
		if (strikes != null) strikes.stop();
		if (row == null) return;
		// A letter that waited belongs to the field it was struck in: it is not written in the next one.
		for (String key : row.down()) if (!given.containsKey(key)) given.put(key, To.HERE);
		row = HomeKeys.machine(Store.prefs(k), this);
	}

	/** A setting changed: the next key makes the engine again. */
	void changed(String key) {
		if (key == null || key.startsWith(Keyboards.KEY)) leave();
		if (engine == null || (key != null && !Roles.isKey(key) && !Strikes.isKey(key))) return;
		field();
		engine = null;
		row = null;
		strikes = null;
		lock = false;
	}

	private void use(KeyEvent e) {
		if (engine == null) {
			SharedPreferences p = Store.prefs(k);
			roles = Roles.bindings(p);
			engine = new TapHold(this, roles, TapHoldData.LONE_TAP_MAX_MS, Roles.once(p));
			row = HomeKeys.machine(p, this);
			strikes = Strikes.session(k, this);
			pair = Shortcuts.pairs(p);
		}
		if (e.getDeviceId() == from) return;
		SharedPreferences p = Store.prefs(k);
		from = e.getDeviceId();
		String id = Keyboards.id(from);
		Keyboards.see(p, id, from);
		own = Keyboards.layout(p, id);
		if (!own.equals(Keyboards.SAME) && !Store.has(k, own)) own = Keyboards.SAME;
		shape = Keyboards.shape(p, id);
	}

	// ----- What Android gives -----

	/** The clock of the engine never goes back, although a key may be older than the last wait. */
	private long now(long at) {
		last = Math.max(last, at);
		return last;
	}

	/** Comes back when time alone decides something. */
	private void wake() {
		long at = engine.due(),
			first = row == null ? -1 : row.deadline(),
			struck = strikes == null ? -1 : strikes.due();
		if (at < 0 || (first >= 0 && first < at)) at = first;
		if (at < 0 || (struck >= 0 && struck < at)) at = struck;
		hand.removeCallbacks(due);
		if (at >= 0) hand.postAtTime(due, at);
	}

	/** The time that passes, before each key and when it was waited for. */
	private void pass(long at) {
		if (row != null) row.tick(at);
		play(engine.tick(at));
		if (strikes != null) strikes.tick(at);
	}

	/** One event; whether it is ours, or the application's as it stands. */
	boolean key(Event.Type edge, KeyEvent e) {
		String name = Places.name(e.getScanCode());
		if (name == null) return false;
		if (edge == Event.Type.UP && engine == null) return released(name);
		if (edge == Event.Type.DOWN && e.getKeyCode() == KeyEvent.KEYCODE_ESCAPE && k.stopped()) {
			given.put(name, To.HERE);
			return true;
		}
		use(e);
		k.lay();
		told(name, e);
		seen.put(name, e);
		long at = now(e.getEventTime());
		pass(at);
		// Neither of two modifiers together was tapped alone: what the engine kept for that is let go.
		if (edge == Event.Type.UP && pair.waits(at)) play(engine.releaseAll());
		boolean ours = decided(edge, name, e, at);
		if (Strikes.role(name) != null && edge != Event.Type.REPEAT) modifier(edge == Event.Type.DOWN, name, at);
		wake();
		return ours;
	}

	private boolean decided(Event.Type edge, String name, KeyEvent e, long at) {
		if (edge == Event.Type.DOWN && Strikes.role(name) == null) {
			pair.spoil();
			if (strikes != null) strikes.used();
		}
		if (row != null && row.event(edge, name, at)) return true;
		List<Event> out = engine.process(edge, name, at);
		boolean same = out.size() == 1 && out.get(0).type == edge && name.equals(out.get(0).what),
			ours = !same || own(name, edge, e.getRepeatCount());
		if (!same) play(out);
		return ours;
	}

	/** A modifier alone, or two together, once what each does by itself is done. */
	private void modifier(boolean falls, String name, long at) {
		boolean waits = strikes != null && strikes.engine().waits();
		if (strikes != null) strikes.modifier(name, Strikes.role(name), falls, at, null, Strikes.claims(roles, name));
		if (falls) {
			pair.down(name, at);
			return;
		}
		List<String> both = pair.up(name, at);
		if (both != null && !waits) act(Shortcuts.together(Store.prefs(k), both.get(0), both.get(1)));
	}

	/**
	 * Holds what the engine knows to what Android tells: a modifier released where the keyboard could not hear of it is let
	 * go, and one no key gave still counts.
	 */
	private void told(String name, KeyEvent e) {
		int state = e.getMetaState();
		caps = e.isCapsLockOn();
		strays = system = 0;
		for (String m : Places.modifiers()) {
			boolean on = (state & Places.side(m)) != 0 || bare(state, m);
			if (on) system |= Places.state(m);
			if (m.equals(name)) continue;
			if (on && !engine.pressed(m) && !remade(m)) strays |= Places.state(m);
			KeyEvent before = seen.get(m);
			boolean itself = before != null && before.getKeyCode() == Places.sent(m);
			if (!on && itself && engine.pressed(m)) play(engine.process(Event.Type.UP, m, now(e.getEventTime())));
		}
	}

	/** A state that names no side is that of the left key. */
	private static boolean bare(int state, String m) {
		if (!m.startsWith("left_") && !m.equals("win")) return false;
		String right = m.equals("left_alt") ? "alt_gr" : m.equals("win") ? "MetaRight" : m.replace("left_", "right_");
		int sides = Places.side(m) | Places.side(right);
		return (state & Places.state(m) & ~sides) != 0 && (state & sides) == 0;
	}

	/** Whether this modifier comes from a key the user already changed in Android, and that has a second role here. */
	private boolean remade(String m) {
		for (Map.Entry<String, KeyEvent> s : seen.entrySet())
			if (
				s.getValue().getKeyCode() == Places.sent(m) && engine.pressed(s.getKey()) && engine.handles(s.getKey())
			) return true;
		return false;
	}

	/** The state of the modifiers an application must see on a key. */
	private int state() {
		int state = strays;
		for (String m : down) state |= Places.state(m);
		return state;
	}

	/** A key goes up as it went down; false when the application heard of it from Android. */
	private boolean released(String name) {
		To to = given.remove(name);
		if (to == To.SENT) send(KeyEvent.ACTION_UP, name, 0);
		return to == To.SENT || to == To.HERE;
	}

	/** The engine changed nothing: the key writes, or is left to the application. */
	private boolean own(String name, Event.Type edge, int repeats) {
		if (edge == Event.Type.UP) {
			down.remove(name);
			return released(name);
		}
		if (struck(name, edge)) return true;
		boolean whole = state() == system && letter(name) == null;
		given.put(name, whole ? To.ANDROID : To.SENT);
		// Else it stands under a modifier that only a hold gives, or follows the layout.
		if (!whole) send(KeyEvent.ACTION_DOWN, name, repeats);
		return !whole;
	}

	// ----- What the engine answers -----

	private void play(List<Event> events) {
		for (Event e : events)
			switch (e.type) {
				case DOWN:
				case REPEAT:
					if (struck(e.what, e.type)) break;
					given.put(e.what, To.SENT);
					send(KeyEvent.ACTION_DOWN, e.what, 0);
					break;
				case UP:
					down.remove(e.what);
					if (given.remove(e.what) != To.HERE) send(KeyEvent.ACTION_UP, e.what, 0);
					break;
				case ACTION:
					act(e.what);
					break;
				case TEXT:
					k.struck(e.what);
					break;
				case LAYER:
					times = 1;
					break;
				case LAYER_KEY:
					if (e.edge != Event.Type.UP) layer(e.what, e.edge == Event.Type.REPEAT);
					break;
				default:
					// A lone Alt opens nothing on a phone, and nothing shows the one-shot Shift.
					break;
			}
	}

	/** What a key does here, or false when it is the application's. */
	private boolean struck(String name, Event.Type edge) {
		if (Places.state(name) != 0) {
			down.add(name);
			return false;
		}
		if (!here(name, edge == Event.Type.REPEAT)) return false;
		To before = given.put(name, To.HERE);
		// Held since a shortcut whose modifier is up, it writes from now on: for the application its key goes up.
		if (before == To.SENT || before == To.ANDROID) send(KeyEvent.ACTION_UP, name, 0);
		return true;
	}

	/** Whether the modifiers held make a shortcut of the application, not a level of the layout. */
	private static boolean commands(int state) {
		boolean altgr = (state & KeyEvent.META_ALT_RIGHT_ON) != 0,
			ctrl = (state & KeyEvent.META_CTRL_ON) != 0;
		return (state & (KeyEvent.META_META_ON | KeyEvent.META_ALT_LEFT_ON)) != 0 || (ctrl && !altgr);
	}

	private boolean here(String name, boolean again) {
		int state = state();
		if (strikes != null && strikes.press(step(name, state), last, null, again)) return true;
		String shortcut = commands(state) ? Shortcuts.struck(Store.prefs(k), name, state) : null;
		if (shortcut != null) {
			if (!again || Layers.repeats(shortcut)) act(shortcut);
			return true;
		}
		if (k.picked(name, state, again)) return true;
		if (commands(state)) return false;
		if (name.equals("caps_lock") && engine.handles(name)) {
			lock = !lock;
			return true;
		}
		if (state == 0 && name.equals("backspace")) return k.erased();
		if (state == 0 && (name.equals("enter") || name.equals("NumpadEnter"))) return k.entered();
		String text = text(name);
		if (text == null) return Places.writes(name);
		// Held down, a letter comes again; a dead key would end itself, and ★ would write its text again.
		if (!again || !(Layout.isDead(text) || text.equals(Hotstrings.MAGIC))) k.struck(text);
		return true;
	}

	/** What a key is in a shortcut: with the modifiers of a command the letter the application gets, else the one it writes. */
	private String step(String name, int state) {
		if ((state & KeyEvent.META_ALT_RIGHT_ON) != 0) return null;
		KeyEvent e = seen.get(name);
		int key = e == null ? Places.sent(name) : e.getKeyCode();
		int[] letter = letter(name);
		if (letter == null && !commands(state) && Places.writes(name)) {
			Layout l = k.layout();
			String v = l.at(Places.code(name, shape, l), 0);
			letter = v == null || Layout.isDead(v) ? null : Modifiers.key(v);
			if (letter == null && !name.equals("space")) return null;
		}
		return Strikes.step(letter == null ? key : letter[0], state);
	}

	/** What a key writes in the layout with the modifiers held now, or null. */
	private String text(String name) {
		Layout l = k.layout();
		int state = state();
		boolean shift = (state & KeyEvent.META_SHIFT_ON) != 0,
			altgr = (state & KeyEvent.META_ALT_RIGHT_ON) != 0;
		String v = l.at(Places.code(name, shape, l), (shift ? 1 : 0) + (altgr ? 2 : 0));
		if (v == null) return name.equals("space") ? " " : null;
		boolean capital = !shift && (capsLocked() || k.starts()) && Layout.letter(v) && !Layout.isDead(v);
		return capital ? Hotstrings.upper(v) : v;
	}

	/** The key event of the letter the layout has there, for a shortcut the user wants to follow it; else null. */
	private int[] letter(String name) {
		if (!commands(state()) || Places.state(name) != 0) return null;
		Layout l = k.layout();
		return letter(Store.prefs(k), l, Places.code(name, shape, l));
	}

	/** The key an application gets for one at this place, or null when it gets the key itself. */
	static int[] letter(SharedPreferences p, Layout l, String place) {
		if (!p.getString(Clavier.PHYSICAL_SHORTCUTS, Shared.Defaults.PHYSICAL_SHORTCUTS).equals("layout")) return null;
		String v = l.at(place, 0);
		return v == null || Layout.isDead(v) ? null : Modifiers.key(v);
	}

	/** A key event of ours: the letter a shortcut follows, else what the keyboard gave there. */
	private void send(int action, String name, int repeat) {
		// Released after its Ctrl, a key is still the one the application saw go down.
		int[] letter = sent.containsKey(name) ? sent.get(name) : letter(name);
		if (action == KeyEvent.ACTION_DOWN) sent.put(name, letter);
		else sent.remove(name);
		KeyEvent e = seen.get(name);
		int key = letter != null ? letter[0] : e != null ? e.getKeyCode() : Places.sent(name),
			scan = letter != null || e == null ? 0 : e.getScanCode();
		emit(action, key, repeat, state() | (letter == null ? 0 : letter[1]), scan);
	}

	private void emit(int action, int key, int repeat, int state, int scan) {
		InputConnection c = k.getCurrentInputConnection();
		if (c == null || key == 0) return;
		long t = SystemClock.uptimeMillis();
		c.sendKeyEvent(new KeyEvent(t, t, action, key, repeat, state, KeyCharacterMap.VIRTUAL_KEYBOARD, scan, 0));
	}

	private void act(String action) {
		InputConnection c = k.getCurrentInputConnection();
		if (!action.equals(Roles.PLAIN)) k.act(action);
		else if (c != null) c.performContextMenuAction(android.R.id.pasteAsPlainText);
	}

	/** A key of the layer: see Navigation.on. */
	private void layer(String name, boolean again) {
		String what = Navigation.on(Store.prefs(k), name);
		if (what.startsWith(Navigation.ACTION)) {
			String action = what.substring(Navigation.ACTION.length());
			if (!again || Layers.repeats(action)) act(action);
			return;
		}
		if (what.equals("-")) return;
		if (what.startsWith("#")) {
			times = Integer.parseInt(what.substring(1));
			return;
		}
		boolean counted = what.endsWith("*");
		if (again && !counted) return;
		String[] all = (counted ? what.substring(0, what.length() - 1) : what).split(",");
		for (int i = 0; i < all.length; i++) for (int n = i < all.length - 1 || !counted ? 1 : times; n > 0; n--) chord(
			all[i]
		);
		times = 1;
	}

	private void chord(String keys) {
		int state = state();
		String[] f = keys.split("\\+");
		for (int i = 0; i < f.length - 1; i++) state |= Places.state("left_" + f[i]);
		int key = Places.sent(f[f.length - 1]);
		emit(KeyEvent.ACTION_DOWN, key, 0, state, 0);
		emit(KeyEvent.ACTION_UP, key, 0, state, 0);
	}

	// ----- What the shortcuts struck in a row ask -----

	@Override
	public void fire(String action) {
		act(action);
	}

	@Override
	public void waits(boolean waiting) {
		hand.removeCallbacks(hint);
		if (hinted) {
			hinted = false;
			k.follows("");
		}
		if (waiting) hand.postDelayed(hint, Shared.Sequences.HINT_MS);
	}

	/** Puts the keys that may follow in the bar, where a finger strikes them too; false when nothing waits. */
	boolean offers(List<Tip> bar) {
		if (!hinted) return false;
		for (final Sequences.Hint h : strikes.engine().hints(null)) {
			Tip t = new Tip("", Strikes.hint(k, h), null) {
				public void run() {
					strikes.press(h.step, now(SystemClock.uptimeMillis()), null, false);
					wake();
				}
			};
			t.change = true;
			bar.add(t);
		}
		return true;
	}

	// ----- What the engine asks -----

	@Override
	public String keyText(String key) {
		String v = commands(state()) ? null : text(key);
		// A dead key waits for its letter, which takes the capital.
		return Layout.isDead(v) ? null : v;
	}

	@Override
	public List<Step> planText(String text) {
		// Whatever the layout has for it, the field takes the text itself.
		return null;
	}

	@Override
	public String oneShotResult(String character) {
		return Roles.once(character);
	}

	@Override
	public boolean capsLocked() {
		return lock != (caps && !engine.handles("caps_lock"));
	}

	@Override
	public boolean layerMaps(String layer, String key) {
		return Navigation.on(Store.prefs(k), key) != null;
	}

	// ----- What the letters of the home row give -----

	@Override
	public void key(String key, boolean down) {
		play(engine.process(down ? Event.Type.DOWN : Event.Type.UP, key, last));
	}

	@Override
	public void modifier(String modifier, boolean down, boolean unused) {
		play(engine.modifier(HomeKeys.key(modifier), down, last));
	}

	@Override
	public boolean layerActive() {
		return engine.layer() != null;
	}

	@Override
	public boolean modifierHeld() {
		return state() != 0;
	}

	@Override
	public void trace(String why) {}
}
