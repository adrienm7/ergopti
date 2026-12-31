package keyboard;

import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.os.BatteryManager;
import android.os.PowerManager;
import android.os.SystemClock;

/** Whether the keyboard should do less because the battery is low: no effect that moves, no word guessed. */
final class Sparing {

	static final String ON = "lowBattery";
	/** Low, in percent, for a phone that is not being charged; Android warns at the same level. */
	static final int LOW = 15;
	private static final int PERCENT = 100;
	/** The battery is asked this often at most: each question waits for another process. */
	private static final long FRESH_MS = 60000;

	private final Context c;
	private long asked = -FRESH_MS;
	private boolean low;

	Sparing(Context c) {
		this.c = c;
	}

	boolean now() {
		if (!Store.prefs(c).getBoolean(ON, Shared.Defaults.LOW_BATTERY)) return false;
		long t = SystemClock.elapsedRealtime();
		if (t - asked >= FRESH_MS) {
			asked = t;
			low = low(c);
		}
		return low;
	}

	/** Whether Android saves power, whatever the setting says: what moves for pleasure alone stops then. */
	boolean saves() {
		return ((PowerManager) c.getSystemService(Context.POWER_SERVICE)).isPowerSaveMode();
	}

	private static boolean low(Context c) {
		PowerManager p = (PowerManager) c.getSystemService(Context.POWER_SERVICE);
		if (p.isPowerSaveMode()) return true;
		// Nothing listens: Android gives the last state it told.
		Intent b = c.registerReceiver(null, new IntentFilter(Intent.ACTION_BATTERY_CHANGED));
		if (b == null || b.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0) != 0) return false;
		int most = b.getIntExtra(BatteryManager.EXTRA_SCALE, 0);
		return most > 0 && (PERCENT * b.getIntExtra(BatteryManager.EXTRA_LEVEL, most)) / most <= LOW;
	}
}
