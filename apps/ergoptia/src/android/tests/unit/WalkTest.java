package keyboard;

import android.content.Context;
import android.hardware.*;
import android.os.SystemClock;
import android.view.View;
import org.junit.*;
import org.robolectric.Shadows;
import org.robolectric.shadows.*;

/** The help to aim that widens during a walk, once the user asks for it. */
public class WalkTest extends Bench {

	private static final float EARTH = 9.8f;
	private static final int EACH_MS = 60;

	private ShadowSensorManager sensors() {
		return Shadows.shadowOf((SensorManager) k.getSystemService(Context.SENSOR_SERVICE));
	}

	private void open(boolean on) {
		start(1080);
		sensors().addSensor(ShadowSensor.newInstance(Sensor.TYPE_ACCELEROMETER));
		Store.prefs(k).edit().putBoolean(Walk.ON, on).commit();
		v.onWindowVisibilityChanged(View.VISIBLE);
	}

	/** Shakes the phone once every so many ms, for a while; what the help to aim becomes. */
	private int shaken(int every, int times, float strong) {
		for (int t = 0; t < every * times; t += EACH_MS) {
			SystemClock.sleep(EACH_MS);
			v.walk.felt(t % every < EACH_MS ? EARTH + strong : EARTH, SystemClock.uptimeMillis());
		}
		return v.walk.reach(KeyboardView.REACH);
	}

	@Test
	public void onlyAWalkWidens() {
		open(true);
		Assert.assertEquals("still", KeyboardView.REACH, shaken(540, 8, .3f));
		Assert.assertEquals("walking", Walk.REACH, shaken(540, 8, 4));
		Assert.assertEquals("no help stays none", 0, v.walk.reach(0));
		Assert.assertEquals("wider already", 60, v.walk.reach(60));
		SystemClock.sleep(1500);
		Assert.assertEquals("it stopped", KeyboardView.REACH, v.walk.reach(KeyboardView.REACH));
		Assert.assertEquals("a train", KeyboardView.REACH, shaken(1500, 8, 4));
		Assert.assertEquals("one knock", KeyboardView.REACH, shaken(540, 2, 4));
	}

	/** The sensor is read only while the keyboard shows, and only when asked for. */
	@Test
	public void theSensorRests() {
		open(true);
		Assert.assertTrue(sensors().hasListener(v.walk));
		SensorEvent e = ShadowSensorManager.createSensorEvent(3);
		e.values[2] = EARTH;
		sensors().sendSensorEventToListeners(e);
		v.onWindowVisibilityChanged(View.GONE);
		Assert.assertFalse(sensors().hasListener(v.walk));
		Assert.assertEquals(KeyboardView.REACH, shaken(540, 8, 4));
	}

	@Test
	public void offAtFirst() {
		open(false);
		Assert.assertFalse(sensors().hasListener(v.walk));
		Assert.assertEquals(KeyboardView.REACH, shaken(540, 8, 4));
	}
}
