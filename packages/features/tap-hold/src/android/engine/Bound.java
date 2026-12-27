// packages/features/tap-hold/src/android/engine/Bound.java
package ergopti.taphold;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/**
 * One binding made ready for the decisions, with the rules of its key: the Java of bindings.js, which follows the
 * hotkeys of Windows (NO_HOLD_BY_KEY of the Linux engine names the source of each).
 */
final class Bound {
	/** The taps that are one key, written by the engine like the key itself. */
	static final List<String> KEY_TAPS = Arrays.asList(
		"enter",
		"tab",
		"backspace",
		"escape",
		"delete",
		"space",
		"caps_lock"
	);
	static final String ONE_SHOT = "one_shot_shift",
		NONE = "none";
	private static final List<String> NOTHING = Collections.emptyList();

	final String id, tap, layer;
	final List<String> mods, skipWhileDown, tapNeedsUp, tapNeedsUpAtRelease;
	final boolean swallowedOnLayer, holdsModifier, instant, tapAtDown, nativeUnderModifier, holdPastThreshold, roll, loneModifier;
	final int thresholdMs;

	/** What a key with a tap and no hold does while it is down. */
	private static final class Rule {
		boolean own, strictTap, tapAtDown, nativeUnderModifier, holdPastThreshold;
		List<String> mods = NOTHING,
			skipWhileDown = NOTHING;

		static Rule own(boolean strict) {
			Rule r = new Rule();
			r.own = true;
			r.strictTap = strict;
			return r;
		}

		static Rule holding(String mod) {
			Rule r = new Rule();
			r.mods = Collections.singletonList(mod);
			return r;
		}
	}

	private static Rule withoutHold(String id, String tap) {
		if (tap.equals("alt_tab_monitor") && (id.equals("tab") || id.equals("left_alt"))) {
			Rule r = Rule.holding("left_alt");
			r.strictTap = true;
			return r;
		}
		if (id.equals("left_alt") && tap.equals(ONE_SHOT)) {
			Rule r = Rule.holding("left_shift");
			r.tapAtDown = r.nativeUnderModifier = true;
			r.skipWhileDown = Arrays.asList("right_ctrl", "caps_lock", "left_shift", "left_ctrl");
			return r;
		}
		if (id.equals("right_ctrl") && tap.equals("tab")) return Rule.own(true);
		if (id.equals("right_ctrl") && tap.equals(ONE_SHOT)) {
			Rule r = Rule.holding("left_shift");
			r.holdPastThreshold = true;
			return r;
		}
		return Arrays.asList("left_shift", "left_ctrl", "right_shift", "alt_gr").contains(id) ? Rule.own(false) : null;
	}

	/** The key a modifier of the picker holds: its left one, or the side of the key itself, as on Windows. */
	private static String held(String id, String modifier) {
		if (!TapHoldData.HOLD_MODIFIERS.contains(modifier)) throw new IllegalArgumentException(
			"binding " + id + ": " + modifier + " is no modifier to hold"
		);
		if (modifier.equals("ctrl")) return id.equals("right_ctrl") ? id : "left_ctrl";
		if (modifier.equals("shift")) return id.equals("right_shift") ? id : "left_shift";
		return modifier.equals("alt") ? "left_alt" : modifier;
	}

	private Bound(String id, Binding b, List<String> held, String tap, Rule found) {
		Rule rule = found == null ? new Rule() : found;
		boolean noHold = held.isEmpty() && b.layer == null,
			rolls = TapHoldData.ROLLOVER.contains(id);
		this.id = id;
		this.tap = tap;
		layer = b.layer;
		mods = !noHold ? held : rule.own ? Collections.singletonList(id) : rule.mods;
		thresholdMs = b.thresholdMs;
		swallowedOnLayer = id.equals("left_alt") && tap.equals("backspace") && "nav".equals(b.layer);
		holdsModifier = b.hold != null;
		instant = noHold && found == null;
		tapAtDown = rule.tapAtDown;
		nativeUnderModifier = rule.nativeUnderModifier;
		holdPastThreshold = rule.holdPastThreshold;
		roll = rolls && !noHold && (tap.isEmpty() || (KEY_TAPS.contains(tap) && tap.equals(id)));
		skipWhileDown = rule.skipWhileDown;
		tapNeedsUp = id.equals("left_ctrl") ? Arrays.asList("caps_lock", "left_alt") : NOTHING;
		tapNeedsUpAtRelease =
			id.equals("left_alt") && tap.equals("backspace") && b.layer != null
				? Collections.singletonList("caps_lock")
				: NOTHING;
		loneModifier =
			!mods.isEmpty() &&
			layer == null &&
			!rolls &&
			!holdPastThreshold &&
			!tapAtDown &&
			!instant &&
			!rule.strictTap &&
			!tap.equals(ONE_SHOT);
	}

	/** One binding, or null for a key that keeps its own tap and holds nothing: it is left alone. */
	private static Bound of(String id, Binding b) {
		if (!TapHoldData.IDS.contains(id)) throw new IllegalArgumentException(id + " is no key of the tap-hold catalog");
		if (b.thresholdMs < 1 || b.thresholdMs > TapHoldData.MAX_ACTIVATION_MS) throw new IllegalArgumentException(
			"binding " + id + ": " + b.thresholdMs + " ms"
		);
		List<String> held = new ArrayList<>();
		if (b.hold != null) for (String part : b.hold.split("\\+", -1)) held.add(held(id, part));
		if (b.layer != null && (!held.isEmpty() || !TapHoldData.HOLD_LAYERS.contains(b.layer)))
			throw new IllegalArgumentException("binding " + id + ": layer " + b.layer);
		String tap = b.tap == null ? "" : b.tap;
		boolean noHold = held.isEmpty() && b.layer == null;
		return tap.isEmpty() && noHold ? null : new Bound(id, b, held, tap, noHold ? withoutHold(id, tap) : null);
	}

	/** Every binding that changes its key. */
	static Map<String, Bound> all(Map<String, Binding> bindings) {
		Map<String, Bound> all = new HashMap<>();
		for (Map.Entry<String, Binding> e : bindings.entrySet()) {
			Bound b = of(e.getKey(), e.getValue());
			if (b != null) all.put(e.getKey(), b);
		}
		return all;
	}
}
