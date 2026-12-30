package keyboard;

import android.content.Context;
import android.content.SharedPreferences;
import android.view.KeyEvent;
import ergopti.shortcuts.SequenceData;
import ergopti.shortcuts.Sequences;
import ergopti.shortcuts.Session;
import ergopti.shortcuts.Shortcut;
import ergopti.shortcuts.Trigger;
import ergopti.taphold.Binding;
import ergopti.taphold.TapHoldData;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.TreeSet;

/** The shortcuts a physical keyboard strikes several times or in a row: what is stored, what a key is in one, their names. */
final class Strikes {

	/** What begins the setting of each: the trigger follows, and its action is the value. */
	static final String KEY = "sequence_";
	/** What begins the setting of a key struck once under modifiers: its step follows. */
	static final String ONCE = "shortcut_";
	private static final String TIMES = "sequences";

	private Strikes() {}

	static boolean isKey(String key) {
		return key.startsWith(KEY) || key.startsWith(ONCE) || key.startsWith(TIMES);
	}

	/** The triggers that have an action. */
	static List<String> triggers(SharedPreferences p) {
		return set(p, KEY);
	}

	/** The keys struck once under modifiers that have an action. */
	static List<String> once(SharedPreferences p) {
		return set(p, ONCE);
	}

	private static List<String> set(SharedPreferences p, String start) {
		List<String> all = new ArrayList<String>();
		for (String k : new TreeSet<String>(p.getAll().keySet()))
			if (k.startsWith(start) && !p.getString(k, Gestes.NONE).equals(Gestes.NONE)) all.add(k.substring(start.length()));
		return all;
	}

	private static List<Shortcut> shortcuts(SharedPreferences p) {
		List<Shortcut> all = new ArrayList<Shortcut>();
		for (String t : triggers(p)) all.add(new Shortcut(t, p.getString(KEY + t, Gestes.NONE), false, Shortcut.Scope.ALL));
		return all;
	}

	/** The shortcuts at work, or null when there is none. */
	static Session session(SharedPreferences p, Session.Host host) {
		List<Shortcut> all = shortcuts(p);
		if (all.isEmpty()) return null;
		Sequences engine = new Sequences(
			all,
			"",
			new HashSet<String>(once(p)),
			p.getInt("sequencesTap", Shared.Defaults.SEQUENCES_TAP),
			p.getInt("sequencesNext", Shared.Defaults.SEQUENCES_NEXT),
			false
		);
		return new Session(engine, TapHoldData.LONE_TAP_MAX_MS, host);
	}

	/** Why this trigger cannot stand beside those stored, or null. */
	static String refused(SharedPreferences p, String trigger) {
		List<Shortcut> all = shortcuts(p);
		all.add(new Shortcut(trigger, Gestes.TAP, false, Shortcut.Scope.ALL));
		for (Shortcut.Problem x : problems(all, once(p)))
			if (x.trigger.equals(trigger)) switch (x.why) {
				case SLOT_TAKEN:
					return Shared.Sequences.TAKEN.replace("{other}", step(x.other));
				case DUPLICATE:
					return Shared.Sequences.DUPLICATE.replace("{other}", named(x.other));
				default:
					return Shared.Sequences.OVERLAP.replace("{other}", named(x.other));
			}
		return null;
	}

	/** Why this key struck once cannot stand beside the shortcuts stored, or null. */
	static String refusedOnce(SharedPreferences p, String step) {
		if (once(p).contains(step)) return Shared.Sequences.DUPLICATE.replace("{other}", step(step));
		List<Shortcut.Problem> all = problems(shortcuts(p), Collections.singletonList(step));
		return all.isEmpty() ? null : Shared.Sequences.OVERLAP.replace("{other}", named(all.get(0).trigger));
	}

	private static List<Shortcut.Problem> problems(List<Shortcut> all, List<String> once) {
		List<Shortcut.Problem> problems = new ArrayList<Shortcut.Problem>();
		Shortcut.check(all, "", new HashSet<String>(once), problems);
		return problems;
	}

	// ----- What a key is in a shortcut -----

	/** What a modifier key does, as a step names it, or null for any other key and AltGr. */
	static String role(String name) {
		int state = Places.state(name);
		if ((state & KeyEvent.META_ALT_RIGHT_ON) != 0) return null;
		String roles = roles(state);
		return roles.isEmpty() ? null : roles.substring(0, roles.length() - 1);
	}

	/** Whether this key already does something when it is tapped. */
	static boolean claims(Map<String, Binding> roles, String name) {
		Binding b = roles.get(name);
		return b != null && (b.tap != null || !b.taps.isEmpty());
	}

	/** Whether every key of this modifier does something else when it is tapped. */
	static boolean claimed(SharedPreferences p, String role) {
		Map<String, Binding> roles = Roles.bindings(p);
		for (String m : Places.modifiers()) if (role.equals(role(m)) && !claims(roles, m)) return false;
		return true;
	}

	/** The modifiers held, each followed by the sign that joins them to the key. */
	private static String roles(int state) {
		StringBuilder b = new StringBuilder();
		for (String r : SequenceData.ROLES) if ((state & held(r)) != 0) b.append(r).append('_');
		return b.toString();
	}

	private static int held(String role) {
		return role.equals("primary")
			? KeyEvent.META_CTRL_ON
			: role.equals("alt")
				? KeyEvent.META_ALT_ON
				: role.equals("meta")
					? KeyEvent.META_META_ON
					: role.equals("shift")
						? KeyEvent.META_SHIFT_ON
						: 0;
	}

	/** The step of a key event under these modifiers, or null when a shortcut cannot name it. */
	static String step(int key, int state) {
		if (key == KeyEvent.KEYCODE_ESCAPE) return SequenceData.CANCEL;
		String id =
			key >= KeyEvent.KEYCODE_A && key <= KeyEvent.KEYCODE_Z
				? String.valueOf((char) ('a' + key - KeyEvent.KEYCODE_A))
				: key >= KeyEvent.KEYCODE_0 && key <= KeyEvent.KEYCODE_9
					? String.valueOf((char) ('0' + key - KeyEvent.KEYCODE_0))
					: key == KeyEvent.KEYCODE_SPACE
						? "space"
						: key == KeyEvent.KEYCODE_ENTER
							? "enter"
							: key == KeyEvent.KEYCODE_PERIOD
								? "period"
								: key == KeyEvent.KEYCODE_COMMA
									? "comma"
									: null;
		return id == null ? null : roles(state) + id;
	}

	// ----- How they read -----

	private static String named(String[] ids, String[] names, String id) {
		return names[Arrays.asList(ids).indexOf(id)];
	}

	/** A step, as the settings name it. */
	static String step(String step) {
		if (Arrays.asList(Shared.Sequences.ALONE_ID).contains(step)) return named(
			Shared.Sequences.ALONE_ID,
			Shared.Sequences.ALONE_NAME,
			step
		);
		int at = step.lastIndexOf('_');
		String key = named(Shared.Sequences.KEYS_ID, Shared.Sequences.KEYS_NAME, step.substring(at + 1));
		if (at < 0) return key;
		return named(Shared.Sequences.UNDER_ID, Shared.Sequences.UNDER_NAME, step.substring(0, at)) + " + " + key;
	}

	static String path(List<String> steps) {
		StringBuilder b = new StringBuilder();
		for (String s : steps) b.append(b.length() == 0 ? "" : ", ").append(step(s));
		return b.toString();
	}

	/** A trigger, as the settings name it. */
	static String named(String trigger) {
		Trigger t = Trigger.parse(trigger);
		switch (t.kind) {
			case TAPS:
				return Shared.Sequences.TIMES.replace("{keys}", path(t.steps)).replace("{n}", String.valueOf(t.count));
			case RELEASE:
				return Shared.Sequences.TOGETHER.replace("{keys}", released(t.steps));
			default:
				return path(t.steps);
		}
	}

	static String released(List<String> keys) {
		StringBuilder b = new StringBuilder();
		for (String k : keys)
			b.append(b.length() == 0 ? "" : " + ").append(
				named(Shared.Sequences.RELEASED_ID, Shared.Sequences.RELEASED_NAME, k)
			);
		return b.toString();
	}

	/** What a screen reader says while a shortcut waits for its next key. */
	static String hint(Context c, Sequences s) {
		StringBuilder b = new StringBuilder(Shared.Sequences.WAITING.replace("{keys}", path(s.path())));
		for (Sequences.Hint h : s.hints(null)) b.append('\n').append(hint(c, h));
		return b.toString();
	}

	/** One key that may follow, and what it does. */
	static String hint(Context c, Sequences.Hint h) {
		return Shared.Sequences.HINT.replace("{key}", step(h.step)).replace(
			"{label}",
			h.runs == null ? Shared.Sequences.MORE : Gestes.name(c, h.runs.action)
		);
	}
}
