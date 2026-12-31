package keyboard;

import android.app.Notification;
import android.app.NotificationManager;
import android.content.Context;
import android.content.Intent;
import android.graphics.Bitmap;
import android.os.SystemClock;
import android.text.InputType;
import android.view.MotionEvent;
import android.view.View;
import android.view.inputmethod.EditorInfo;
import android.widget.PopupWindow;
import java.util.concurrent.TimeUnit;
import org.junit.Assert;
import org.junit.Before;
import org.junit.Test;
import org.robolectric.Robolectric;
import org.robolectric.RuntimeEnvironment;
import org.robolectric.Shadows;
import org.robolectric.shadows.ShadowLooper;

/** The speed outside the keyboard: only while the user types, never where nothing is counted, and gone a moment after. */
public class OutsideTest extends Bench {

	private static final int TEXT = InputType.TYPE_CLASS_TEXT;
	private NotificationManager all;

	@Before
	public void open() throws Exception {
		Context c = RuntimeEnvironment.getApplication();
		StatusSpeed.dismissed = false;
		all = (NotificationManager) c.getSystemService(Context.NOTIFICATION_SERVICE);
		Stats.restart();
		Stats.forget(c);
		start(1170);
		field(TEXT);
	}

	private void turn(String key, boolean on) {
		Store.prefs(k).edit().putBoolean(key, on).commit();
		ShadowLooper.idleMainLooper();
	}

	private void keys(int n) {
		for (int i = 0; i < n; i++) {
			k.value("e");
			pass(200);
		}
	}

	private static void pass(int ms) {
		ShadowLooper.idleMainLooper(ms, TimeUnit.MILLISECONDS);
	}

	private Notification seen() {
		return Shadows.shadowOf(all).getNotification(StatusSpeed.ID);
	}

	private static String title(Notification n) {
		return n.extras.getString(Notification.EXTRA_TITLE);
	}

	@Test
	public void nothingUntilItIsTurnedOn() throws Exception {
		keys(20);
		Assert.assertNull(seen());
		Assert.assertNull("nothing is even made", f(k, "status"));
		Assert.assertNull(f(k, "bubble"));
	}

	@Test
	public void theNumberStandsWhileTheUserTypesAndLeaves() {
		turn(StatusSpeed.ON, true);
		Assert.assertNull("not before the first keys", seen());
		keys(20);
		Notification n = seen();
		Assert.assertNotNull(n);
		Assert.assertTrue(title(n), title(n).matches("\\d+ .+"));
		Assert.assertEquals("hidden while the phone is locked", Notification.VISIBILITY_SECRET, n.visibility);
		Assert.assertTrue((n.flags & Notification.FLAG_ONGOING_EVENT) != 0);
		Assert.assertEquals(
			"silent",
			NotificationManager.IMPORTANCE_LOW,
			all.getNotificationChannel(n.getChannelId()).getImportance()
		);
		pass(Shared.Tuning.LIVE_IDLE + Shared.Tuning.LIVE_EVERY);
		Assert.assertNull(seen());
		keys(20);
		Assert.assertNotNull("it comes back with the keys", seen());
		k.onFinishInputView(true);
		Assert.assertNull("it goes with the keyboard", seen());
	}

	@Test
	public void atMostOneASecond() {
		turn(StatusSpeed.ON, true);
		keys(20);
		int changes = 0;
		Notification last = seen();
		int seconds = 5;
		for (int i = 0; i < seconds * 20; i++) {
			if (i % 2 == 0) k.value("e");
			pass(50);
			if (seen() != last) changes++;
			last = seen();
		}
		Assert.assertTrue("" + changes, changes > 1 && changes <= seconds + 1);
	}

	@Test
	public void neverWhereNothingIsCounted() throws Exception {
		turn(StatusSpeed.ON, true);
		turn(Bubble.ON, true);
		field(TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD);
		keys(20);
		Assert.assertNull(seen());
		k.i.imeOptions = EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING;
		field(TEXT);
		keys(20);
		Assert.assertNull("nor in a private field", seen());
		k.i.imeOptions = 0;
		field(TEXT);
		turn(Stats.ON, false);
		keys(20);
		Assert.assertNull("nor without the statistics", seen());
	}

	@Test
	public void aNumberLeavesWhenAPasswordIsNext() throws Exception {
		turn(StatusSpeed.ON, true);
		keys(20);
		Assert.assertNotNull(seen());
		field(TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD);
		Assert.assertNull(seen());
	}

	private void receives(String what) {
		new Told().onReceive(k, new Intent(what));
		ShadowLooper.idleMainLooper();
	}

	@Test
	public void swipedAwayItStaysAwayAndItsButtonTurnsItOff() {
		turn(StatusSpeed.ON, true);
		keys(20);
		receives("dismissed");
		all.cancel(StatusSpeed.ID);
		keys(20);
		Assert.assertNull(seen());
		StatusSpeed.dismissed = false;
		keys(20);
		Assert.assertEquals(Shared.Texts.NOTICES_STOP, seen().actions[0].title.toString());
		receives("stop");
		Assert.assertFalse(Store.prefs(k).getBoolean(StatusSpeed.ON, true));
		Assert.assertNull(seen());
	}

	@Test
	public void takenAwayByAndroidAtItsTimeIsNoRefusal() {
		turn(StatusSpeed.ON, true);
		keys(20);
		SystemClock.sleep(Shared.Tuning.LIVE_IDLE + Shared.Tuning.LIVE_EVERY);
		receives("dismissed");
		Assert.assertFalse(StatusSpeed.dismissed);
	}

	@Test
	public void theIconHoldsTheWholeNumber() {
		StatusSpeed s = new StatusSpeed(k);
		for (int n : new int[] { 1, 47, 120, 1000 }) {
			Bitmap b = s.icon(n);
			int ink = 0;
			for (int y = 0; y < b.getHeight(); y++) for (int x = 0; x < b.getWidth(); x++) if (
				android.graphics.Color.alpha(b.getPixel(x, y)) > 0
			) ink++;
			Assert.assertTrue(n + " is drawn", ink > b.getWidth());
		}
	}

	@Test
	public void theChipOfAndroid16() {
		turn(StatusSpeed.ON, true);
		keys(20);
		Assert.assertEquals(Shared.Defaults.STATUS_CHIP, seen().extras.getBoolean("android.requestPromotedOngoing"));
		turn(StatusSpeed.CHIP, !Shared.Defaults.STATUS_CHIP);
		keys(10);
		Assert.assertEquals(!Shared.Defaults.STATUS_CHIP, seen().extras.getBoolean("android.requestPromotedOngoing"));
	}

	// ----- The tile -----

	private static int state(SpeedTile t) {
		t.onStartListening();
		return t.getQsTile().getState();
	}

	@Test
	public void theTileTurnsItOnAndOff() {
		SpeedTile t = Robolectric.buildService(SpeedTile.class).create().get();
		Shadows.shadowOf(all).setNotificationsEnabled(true);
		Assert.assertEquals(android.service.quicksettings.Tile.STATE_INACTIVE, state(t));
		t.onClick();
		Assert.assertTrue(Store.prefs(k).getBoolean(StatusSpeed.ON, false));
		Assert.assertEquals(android.service.quicksettings.Tile.STATE_ACTIVE, state(t));
		t.onClick();
		Assert.assertFalse(Store.prefs(k).getBoolean(StatusSpeed.ON, true));
	}

	@Test
	public void thePauseTileStopsTheCountAndTheWordsAtOnce() throws Exception {
		PauseTile t = Robolectric.buildService(PauseTile.class).create().get();
		int before = Stats.sum(k, 1, System.currentTimeMillis()).keys;
		keys(10);
		int counted = keysOfToday();
		Assert.assertTrue("counted while nothing is paused", counted > before);
		t.onClick();
		ShadowLooper.idleMainLooper();
		t.onStartListening();
		Assert.assertEquals(android.service.quicksettings.Tile.STATE_ACTIVE, t.getQsTile().getState());
		Assert.assertEquals("the field in use pauses too", false, f(k, "learns"));
		keys(10);
		Assert.assertEquals(counted, keysOfToday());
		field(TEXT);
		keys(10);
		Assert.assertEquals("so does the next one", counted, keysOfToday());
		t.onClick();
		ShadowLooper.idleMainLooper();
		keys(10);
		Assert.assertTrue(keysOfToday() > counted);
	}

	private int keysOfToday() throws Exception {
		((Stats) f(k, "stats")).save();
		return Stats.sum(k, 1, System.currentTimeMillis()).keys;
	}

	/** Android alone can open a page from a tile. */
	public static class Closed extends SpeedTile {

		int opened;

		@Override
		void open() {
			opened++;
		}
	}

	@Test
	public void theTileChangesNothingWithoutThePermissionOrTheStatistics() {
		Closed t = Robolectric.buildService(Closed.class).create().get();
		Shadows.shadowOf(all).setNotificationsEnabled(false);
		t.onClick();
		Assert.assertFalse(Store.prefs(k).getBoolean(StatusSpeed.ON, false));
		Shadows.shadowOf(all).setNotificationsEnabled(true);
		turn(Stats.ON, false);
		t.onClick();
		Assert.assertFalse(Store.prefs(k).getBoolean(StatusSpeed.ON, false));
		Assert.assertEquals("the page says why, both times", 2, t.opened);
	}

	@Test
	public void aLongPressOnTheTileOpensTheStatistics() throws Exception {
		Intent i = new Intent(android.service.quicksettings.TileService.ACTION_QS_TILE_PREFERENCES);
		Reglages a = Robolectric.buildActivity(Reglages.class, i).setup().get();
		java.lang.reflect.Field page = Reglages.class.getDeclaredField("page");
		page.setAccessible(true);
		Assert.assertEquals(Reglages.STATS, page.get(a));
	}

	// ----- The bubble -----

	private static Object in(Object o, String name) throws Exception {
		java.lang.reflect.Field f = Bubble.class.getDeclaredField(name);
		f.setAccessible(true);
		return f.get(o);
	}

	/** Puts the keyboard in a window, as Android does. */
	private void shown() {
		android.app.Activity a = Robolectric.buildActivity(android.app.Activity.class).setup().get();
		a.setContentView(fr);
		ShadowLooper.idleMainLooper();
		lay();
	}

	@Test
	public void theBubbleSaysTheSpeedAndGoes() throws Exception {
		shown();
		turn(Bubble.ON, true);
		keys(20);
		Bubble b = (Bubble) f(k, "bubble");
		Assert.assertTrue(b.stands());
		View pill = ((PopupWindow) in(b, "window")).getContentView();
		String said = pill.getContentDescription().toString();
		Assert.assertTrue(said, said.matches(".*\\d+.*"));
		Assert.assertNull("it needs no notification", seen());
		pass(Shared.Tuning.LIVE_IDLE + Shared.Tuning.LIVE_EVERY);
		Assert.assertFalse(b.stands());
	}

	private static void touch(View v, int action, float x, float y) {
		long t = SystemClock.uptimeMillis();
		MotionEvent e = MotionEvent.obtain(t, t, action, x, y, 0);
		v.dispatchTouchEvent(e);
		e.recycle();
	}

	@Test
	public void aFingerDragsTheBubbleAndATapChangesItsSide() throws Exception {
		shown();
		turn(Bubble.ON, true);
		keys(20);
		Bubble b = (Bubble) f(k, "bubble");
		View pill = ((PopupWindow) in(b, "window")).getContentView();
		touch(pill, MotionEvent.ACTION_DOWN, 10, 10);
		touch(pill, MotionEvent.ACTION_MOVE, -50, -90);
		touch(pill, MotionEvent.ACTION_UP, -50, -90);
		int x = Store.prefs(k).getInt(Bubble.PLACE[0], -1),
			y = Store.prefs(k).getInt(Bubble.PLACE[1], -1);
		Assert.assertTrue(x + " " + y, x > 0 && y > Shared.Tuning.LIVE_MARGIN);
		touch(pill, MotionEvent.ACTION_DOWN, 10, 10);
		touch(pill, MotionEvent.ACTION_UP, 10, 10);
		Assert.assertEquals("the left side", Shared.Tuning.LIVE_MARGIN, Store.prefs(k).getInt(Bubble.PLACE[0], -1));
		Assert.assertEquals("as high as before", y, Store.prefs(k).getInt(Bubble.PLACE[1], -1));
		touch(pill, MotionEvent.ACTION_DOWN, 10, 10);
		touch(pill, MotionEvent.ACTION_CANCEL, 10, 10);
		touch(pill, MotionEvent.ACTION_DOWN, 10, 10);
		touch(pill, MotionEvent.ACTION_UP, 10, 10);
		Assert.assertTrue("back to the right", Store.prefs(k).getInt(Bubble.PLACE[0], -1) > x);
	}
}
