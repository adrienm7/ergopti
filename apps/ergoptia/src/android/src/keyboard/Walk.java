package keyboard;

import android.content.Context;
import android.hardware.Sensor;
import android.hardware.SensorEvent;
import android.hardware.SensorEventListener;
import android.hardware.SensorManager;
import android.os.SystemClock;

/**
 * Tells whether the user walks, from the rhythm of the shakes of the phone, to aim wider meanwhile. Off at first: on
 * made-up touches it brought little, as the research page on touch keyboards says. The sensor is only read while the
 * keyboard shows, and nothing of it is kept beyond the last steps.
 */
final class Walk implements SensorEventListener {

	static final String ON = "walk";
	/** How far a likely letter reaches while walking, as the help to aim counts it: what the measure found best. */
	static final int REACH = Shared.Tuning.WALK_REACH;
	/** A step shakes the phone by more than this, in m/s², and comes this long after the one before, in ms. */
	private static final float SHAKE = Shared.Tuning.WALK_SHAKE;
	private static final int SOONEST = Shared.Tuning.WALK_SOONEST,
		LATEST = 1000;
	/** So many steps in a row are a walk: less is a phone put down or taken. */
	private static final int STEPS = Shared.Tuning.WALK_STEPS;
	/** How fast the usual pull, that of the Earth, follows what is felt. */
	private static final float FOLLOWS = .05f;

	private final SensorManager sensors;
	private boolean reads;
	private float usual;
	private boolean above;
	private int steps;
	private long last;

	Walk(Context c) {
		sensors = (SensorManager) c.getSystemService(Context.SENSOR_SERVICE);
	}

	/** Reads the sensor while the keyboard is in sight and the user wants it. */
	void read(boolean yes) {
		if (yes == reads) return;
		Sensor s = sensors.getDefaultSensor(Sensor.TYPE_ACCELEROMETER);
		if (s == null) return;
		reads = yes;
		steps = 0;
		usual = 0;
		if (yes) sensors.registerListener(this, s, SensorManager.SENSOR_DELAY_UI);
		else sensors.unregisterListener(this);
	}

	@Override
	public void onSensorChanged(SensorEvent e) {
		float[] v = e.values;
		felt((float) Math.sqrt(v[0] * v[0] + v[1] * v[1] + v[2] * v[2]), SystemClock.uptimeMillis());
	}

	@Override
	public void onAccuracyChanged(Sensor s, int accuracy) {}

	/** The phone is pulled this strongly, in m/s². */
	void felt(float pull, long now) {
		if (usual == 0) usual = pull;
		usual += (pull - usual) * FOLLOWS;
		boolean strong = pull - usual > SHAKE;
		if (strong && !above && now - last >= SOONEST) {
			steps = now - last <= LATEST ? steps + 1 : 1;
			last = now;
		}
		above = strong;
	}

	boolean walks(long now) {
		return reads && steps >= STEPS && now - last <= LATEST;
	}

	/** The help to aim for this moment; none stays none. */
	int reach(int usual) {
		return usual > 0 && walks(SystemClock.uptimeMillis()) ? Math.max(usual, REACH) : usual;
	}
}
