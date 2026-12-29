// packages/features/tap-hold/src/android/engine/OneShot.java
package ergopti.taphold;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;

/** The one-shot Shift: what arms it, which key spends it and what that key then writes. The Java of one_shot.js. */
final class OneShot {
	static final long NO_LIMIT = Long.MAX_VALUE,
		OFF = -1;
	/** The keys that spend it and stay as they are. */
	private static final List<String> SPENT = Arrays.asList(
		"backspace",
		"enter",
		"delete",
		"tab",
		"escape",
		"NumpadEnter"
	);
	private static final List<String> LEVELS = Arrays.asList("left_shift", "right_shift", "alt_gr");

	/** What a key becomes under it: a Shift around the key, or a text in its place; null, nothing. */
	static final class Verdict {
		final boolean shift;
		final String text;

		Verdict(boolean shift, String text) {
			this.shift = shift;
			this.text = text;
		}
	}

	/** How a key it changed is held: with its Shift, or without it since another key was struck. */
	enum Wrap {
		SHIFT,
		SPENT
	}

	private final Host host;
	private final Output output;
	private final int timeoutMs;
	/** When it ends, or OFF. */
	long until = OFF;
	final Map<String, Wrap> keys = new LinkedHashMap<>();
	/** The keys that wrote a text: their repeats and their release say nothing. */
	final Set<String> swallowed = new HashSet<>();

	OneShot(Host host, Output output, int timeoutMs) {
		this.host = host;
		this.output = output;
		this.timeoutMs = timeoutMs;
	}

	void arm(List<Event> out, long now) {
		until = timeoutMs == 0 ? NO_LIMIT : now + timeoutMs;
		out.add(Event.oneShot(until));
	}

	/** Takes the Shift back from every key it still wraps; whether one went up. */
	boolean spend(List<Event> out) {
		boolean spent = false;
		for (Map.Entry<String, Wrap> e : keys.entrySet())
			if (e.getValue() == Wrap.SHIFT) {
				e.setValue(Wrap.SPENT);
				output.release(out, "left_shift");
				spent = true;
			}
		return spent;
	}

	/** The first letter of each word a capital, the others small. */
	static String title(String text) {
		StringBuilder b = new StringBuilder();
		boolean start = true;
		String small = text.toLowerCase(Locale.ROOT);
		for (int i = 0; i < small.length(); ) {
			int c = small.codePointAt(i);
			String one = new String(Character.toChars(c));
			boolean space = Character.isWhitespace(c) || Character.isSpaceChar(c);
			b.append(start && !space ? one.toUpperCase(Locale.ROOT) : one);
			start = space;
			i += one.length();
		}
		return b.toString();
	}

	private boolean shiftOf(String key, String text) {
		if (host.capsLocked()) return false;
		List<Host.Step> steps = host.planText(text);
		if (steps == null || steps.size() != 1) return false;
		Host.Step step = steps.get(0);
		return step.key.equals(key) && step.mods.size() == 1 && step.mods.get(0).equals("shift");
	}

	/** What it does with a key that goes down. */
	Verdict take(String key, long now) {
		if (until == OFF || Output.modifier(key) || key.equals("caps_lock")) return null;
		if (SPENT.contains(key)) {
			until = OFF;
			return null;
		}
		String text = host.keyText(key);
		if (text == null || text.isEmpty()) return null;
		boolean armed = now <= until;
		until = OFF;
		if (!armed) return null;
		String special = host.oneShotResult(text);
		if (special != null) return new Verdict(false, special);
		String title = title(text);
		return title.equals(text) ? null : new Verdict(shiftOf(key, title), title);
	}

	/** The keys of a level that are down now. */
	List<String> levels() {
		List<String> down = new ArrayList<>();
		for (String key : LEVELS) if (output.down(key)) down.add(key);
		return down;
	}

	/** Writes a text by its strokes, the levels held now lifted around it; or hands it over. */
	void write(List<Event> out, String text) {
		List<Host.Step> steps = host.planText(text);
		if (steps == null) {
			out.add(Event.text(text));
			return;
		}
		List<String> lifted = levels();
		for (String key : lifted) out.add(Event.key(Event.Type.UP, key));
		boolean locked = host.capsLocked();
		if (locked) output.tap(out, "caps_lock");
		for (Host.Step step : steps) {
			for (String mod : step.mods) out.add(Event.key(Event.Type.DOWN, level(mod)));
			output.tap(out, step.key);
			for (int i = step.mods.size() - 1; i >= 0; i--) out.add(Event.key(Event.Type.UP, level(step.mods.get(i))));
		}
		if (locked) output.tap(out, "caps_lock");
		for (int i = lifted.size() - 1; i >= 0; i--) out.add(Event.key(Event.Type.DOWN, lifted.get(i)));
	}

	private static String level(String mod) {
		if (mod.equals("shift")) return "left_shift";
		if (mod.equals("altgr")) return "alt_gr";
		throw new IllegalArgumentException("level " + mod);
	}

	/** Writes the key a tap stands for, as the same key struck by hand. */
	void tap(List<Event> out, String key, long now) {
		Verdict v = take(key, now);
		if (v != null && !v.shift) {
			write(out, v.text);
			return;
		}
		if (v != null) output.press(out, "left_shift");
		output.tap(out, key);
		if (v != null) output.release(out, "left_shift");
	}
}
