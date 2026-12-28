// packages/features/tap-hold/src/android/engine/Output.java
package ergopti.taphold;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;

/**
 * What the engine sends: the Java of output.js. A key is counted by those that hold it: only the first press and the
 * last release leave, and never while the hand holds the key itself.
 */
final class Output {
	/** The modifiers whose lone release opens a menu or a launcher. */
	private static final List<String> MENUS = Arrays.asList("left_alt", "alt_gr", "win", "MetaRight");

	private final Map<String, Integer> holders = new HashMap<>();
	/** The keys the engine holds, in the order they went down. */
	final List<String> order = new ArrayList<>();
	/** The keys, then the modifiers, the hand holds and that went through. */
	final Set<String> passed = new HashSet<>();
	final Set<String> modifiers = new HashSet<>();

	static boolean modifier(String key) {
		return TapHoldData.MODIFIERS.contains(key);
	}

	boolean down(String key) {
		return passed.contains(key) || holders.containsKey(key);
	}

	void press(List<Event> out, String key) {
		int n = holders.containsKey(key) ? holders.get(key) + 1 : 1;
		holders.put(key, n);
		if (n > 1) return;
		order.add(key);
		if (!passed.contains(key)) out.add(Event.key(Event.Type.DOWN, key));
	}

	void release(List<Event> out, String key) {
		int n = holders.containsKey(key) ? holders.get(key) - 1 : 0;
		if (n > 0) {
			holders.put(key, n);
			return;
		}
		holders.remove(key);
		int at = order.lastIndexOf(key);
		if (at >= 0) order.remove(at);
		if (!passed.contains(key)) out.add(Event.key(Event.Type.UP, key));
	}

	/** Lets an event through; a key the engine already holds is not pressed again. */
	void pass(List<Event> out, String key, Event.Type edge) {
		if (edge == Event.Type.REPEAT) {
			out.add(Event.key(edge, key));
			return;
		}
		boolean down = edge == Event.Type.DOWN;
		if (modifier(key)) set(modifiers, key, down);
		set(passed, key, down);
		if (!holders.containsKey(key)) out.add(Event.key(edge, key));
	}

	private static void set(Set<String> all, String key, boolean in) {
		if (in) all.add(key);
		else all.remove(key);
	}

	/** Before a lone Alt or Win that a hold pressed goes up. */
	void mask(List<Event> out, List<String> emitted) {
		for (String mod : emitted)
			if (MENUS.contains(mod) && holders.get(mod) == 1 && !passed.contains(mod)) {
				out.add(Event.mask());
				return;
			}
	}

	/** A key a tap writes; held already, it is lifted and pressed again. */
	void tap(List<Event> out, String key) {
		boolean held = down(key);
		out.add(Event.key(held ? Event.Type.UP : Event.Type.DOWN, key));
		out.add(Event.key(held ? Event.Type.DOWN : Event.Type.UP, key));
	}
}
