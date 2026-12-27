package keyboard;

import android.content.Intent;
import android.os.BatteryManager;
import android.os.PowerManager;
import android.text.Selection;
import java.time.Duration;
import org.junit.Assert;
import org.junit.Test;
import org.robolectric.RuntimeEnvironment;
import org.robolectric.Shadows;
import org.robolectric.shadows.ShadowSystemClock;

/** Less work when the battery is low, for who asked for it. */
public class SparingTest extends Bench {

	private void battery(int level, int plugged) {
		RuntimeEnvironment.getApplication().sendStickyBroadcast(
			new Intent(Intent.ACTION_BATTERY_CHANGED)
				.putExtra(BatteryManager.EXTRA_LEVEL, level)
				.putExtra(BatteryManager.EXTRA_SCALE, 200)
				.putExtra(BatteryManager.EXTRA_PLUGGED, plugged)
		);
		ShadowSystemClock.advanceBy(Duration.ofMinutes(2));
	}

	private void asks(boolean yes) {
		Store.prefs(RuntimeEnvironment.getApplication()).edit().putBoolean(Sparing.ON, yes).commit();
	}

	private String offers(String t) {
		k.onStartInputView(k.i, false);
		k.f.e.clear();
		k.f.e.append(t);
		Selection.setSelection(k.f.e, t.length());
		k.onUpdateSelection(0, 0, t.length(), t.length(), -1, -1);
		return bar();
	}

	@Test
	public void lowMeansFifteenPercentWithoutACharger() {
		Sparing s = new Sparing(RuntimeEnvironment.getApplication());
		battery(20, 0);
		Assert.assertFalse("not asked for", s.now());
		asks(true);
		Assert.assertTrue(s.now());
		battery(30, 0);
		Assert.assertTrue("15 %", s.now());
		battery(32, 0);
		Assert.assertFalse("16 %", s.now());
		battery(20, BatteryManager.BATTERY_PLUGGED_AC);
		Assert.assertFalse("charging", s.now());
		PowerManager p = (PowerManager) RuntimeEnvironment.getApplication().getSystemService("power");
		Shadows.shadowOf(p).setIsPowerSaveMode(true);
		Assert.assertFalse("the last answer still holds", s.now());
		ShadowSystemClock.advanceBy(Duration.ofMinutes(2));
		Assert.assertTrue("the saver of Android", s.now());
	}

	@Test
	public void noWordIsGuessedAndCorrectionStays() throws Exception {
		battery(100, 0);
		asks(true);
		start(1080);
		ready();
		Assert.assertTrue(offers("bonn").contains("bonne"));
		Assert.assertFalse(v.calm);
		battery(10, 0);
		Assert.assertFalse(offers("bonn").contains("bonne"));
		Assert.assertTrue(v.calm);
		Assert.assertTrue(v.likely.isEmpty());
		Assert.assertTrue(after("Elle etait ").contains("était"));
		tipped("bjr");
	}

	/** The hotstrings are no guess. */
	private void tipped(String t) {
		Assert.assertTrue(bar(), offers(t).contains("onjour"));
	}
}
