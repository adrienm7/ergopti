package keyboard;

import android.content.SharedPreferences;
import ergopti.taphold.HomeRow;
import ergopti.taphold.TapHoldData;
import java.util.Arrays;

/** The settings of the home row modifiers of a physical keyboard, whose defaults are those of the computers. */
final class HomeKeys {

	static final String ON = "home",
		ORDER = "homeOrder",
		HOLD = "homeHold",
		IDLE = "homeIdle",
		OPPOSITE = "homeOpposite",
		ONCE = "homeOnce";

	private HomeKeys() {}

	/** The key that is each modifier. */
	static String key(String modifier) {
		return modifier.equals(TapHoldData.HOME_SYSTEM) ? "win" : "left_" + modifier;
	}

	private static String[] order(String name) {
		for (String s : TapHoldData.HOME_ORDERS)
			if (s.startsWith(name + " ")) return s.substring(name.length() + 1).split(" ");
		throw new IllegalArgumentException("home row order " + name);
	}

	/** The machine the user asked for, or null while the letters are letters. */
	static HomeRow machine(SharedPreferences p, HomeRow.Host host) {
		boolean holds = p.getBoolean(ON, false),
			once = p.getBoolean(ONCE, false);
		if (!holds && !once) return null;
		HomeRow.Settings s = new HomeRow.Settings();
		String[] order = order(p.getString(ORDER, Shared.Choices.HOME_ORDER_ID[0]));
		for (int i = 0; i < order.length; i++) {
			s.keys.put(TapHoldData.HOME_LEFT[i], order[i]);
			s.keys.put(TapHoldData.HOME_RIGHT[i], order[i]);
			// On the layer, the right hand moves: the left one holds.
			if (once) s.oneShot.add(TapHoldData.HOME_LEFT[i]);
		}
		for (String k : TapHoldData.HAND_LEFT) s.hands.put(k, "left");
		for (String k : TapHoldData.HAND_RIGHT) s.hands.put(k, "right");
		s.flow.addAll(Arrays.asList(TapHoldData.TYPED));
		s.modifiers.addAll(Arrays.asList(TapHoldData.HOME_MODIFIERS));
		s.escape = "escape";
		s.tapHold = holds;
		s.oppositeHand = p.getBoolean(OPPOSITE, true);
		s.holdMs = p.getInt(HOLD, TapHoldData.HOME_HOLD_MS);
		s.priorIdleMs = p.getInt(IDLE, TapHoldData.HOME_IDLE_MS);
		s.quickTapMs = TapHoldData.HOME_QUICK_MS;
		s.loneTapMs = TapHoldData.LONE_TAP_MAX_MS;
		return new HomeRow(s, host);
	}
}
