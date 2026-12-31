package keyboard;

import android.app.AlarmManager;
import android.app.AlertDialog;
import android.app.Notification;
import android.app.NotificationManager;
import android.content.Context;
import android.content.DialogInterface;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.PackageManager;
import android.provider.Settings;
import android.view.View;
import android.view.ViewGroup;
import android.widget.TextView;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.util.List;
import java.util.Map;
import org.junit.Assert;
import org.junit.Before;
import org.junit.Test;
import org.robolectric.Robolectric;
import org.robolectric.RuntimeEnvironment;
import org.robolectric.Shadows;
import org.robolectric.shadows.ShadowAlarmManager;
import org.robolectric.shadows.ShadowAlertDialog;
import org.robolectric.shadows.ShadowLooper;

/** The notifications on Android: off until asked for, called without waking the phone, private while it is locked. */
public class ToldTest extends Bench {

	private static final String DAY = "noticeDay",
		BACKUP = "noticeBackup",
		WORDS = "noticeWords",
		READY = "noticeReady",
		TRICK = "noticeTrick",
		EXERCISE = "noticeExercise";
	private Context c;
	private SharedPreferences prefs;
	private NotificationManager all;

	@Before
	public void open() {
		c = RuntimeEnvironment.getApplication();
		prefs = Store.prefs(c);
		all = (NotificationManager) c.getSystemService(Context.NOTIFICATION_SERVICE);
		Shadows.shadowOf(all).setNotificationsEnabled(true);
	}

	private ShadowAlarmManager alarms() {
		return Shadows.shadowOf((AlarmManager) c.getSystemService(Context.ALARM_SERVICE));
	}

	private void on(String id, int hour) {
		prefs
			.edit()
			.putBoolean(id, true)
			.putInt(id + Notices.HOUR, hour)
			.commit();
	}

	private List<Map<String, Object>> facts(LocalDate today, boolean whole) {
		Map<String, Notices.Choice> on = Told.on(c);
		List<Map<String, Object>> f = NoticeFacts.counted(c, on, today);
		NoticeFacts.read(c, on, today, f, whole);
		return f;
	}

	@Test
	public void allOffAtFirst() {
		Assert.assertTrue(Told.on(c).isEmpty());
		Told.arm(c);
		Assert.assertTrue(alarms().getScheduledAlarms().isEmpty());
		Told.closed(c);
		Assert.assertEquals(0, Shadows.shadowOf(all).size());
	}

	@Test
	public void onlyWhatTheApplicationOffersCanCome() {
		for (int k = 0; k < Shared.Notices.KINDS_ID.length; k++) prefs
			.edit()
			.putBoolean(Shared.Notices.KINDS_ID[k], true)
			.commit();
		for (int k = 0; k < Shared.Notices.KINDS_ID.length; k++) Assert.assertEquals(
			Shared.Notices.KINDS_ID[k],
			Shared.Notices.KINDS_OFFERED[k],
			Told.on(c).containsKey(Shared.Notices.KINDS_ID[k])
		);
	}

	@Test
	public void androidCallsAtTheHourWithoutWakingThePhone() {
		on(DAY, 20);
		Told.arm(c);
		Assert.assertEquals(1, alarms().getScheduledAlarms().size());
		ShadowAlarmManager.ScheduledAlarm a = alarms().getScheduledAlarms().get(0);
		Assert.assertEquals(AlarmManager.RTC, a.type);
		Assert.assertEquals(
			20,
			java.time.Instant.ofEpochMilli(a.triggerAtTime).atZone(java.time.ZoneId.systemDefault()).getHour()
		);
		prefs.edit().putBoolean(DAY, false).commit();
		Told.arm(c);
		Assert.assertTrue(alarms().getScheduledAlarms().isEmpty());
	}

	/** Shows what is due at this hour, whichever it is. */
	private void due() throws Exception {
		new Told().onReceive(c, new Intent("due"));
		written();
		ShadowLooper.idleMainLooper();
	}

	@Test
	public void anOldBackupIsSaidOnceAndNotOnTheLockedScreen() throws Exception {
		on(BACKUP, LocalDateTime.now().getHour());
		prefs
			.edit()
			.putString(BACKUP + Notices.DAYS, "all")
			.commit();
		NoticeFacts.savedOn(c, LocalDate.now().minusDays(400));
		due();
		Assert.assertEquals(1, Shadows.shadowOf(all).size());
		Notification n = Shadows.shadowOf(all).getAllNotifications().get(0);
		Assert.assertEquals(Notification.VISIBILITY_PRIVATE, n.visibility);
		Assert.assertFalse(n.publicVersion.extras.getString(Notification.EXTRA_TITLE).matches(".*\\d.*"));
		Assert.assertNull("no text there", n.publicVersion.extras.getCharSequence(Notification.EXTRA_TEXT));
		Assert.assertEquals(
			NotificationManager.IMPORTANCE_LOW,
			all.getNotificationChannel(n.getChannelId()).getImportance()
		);
		all.cancelAll();
		due();
		Assert.assertEquals("not twice the same day", 0, Shadows.shadowOf(all).size());
	}

	@Test
	public void nobodyIsToldOfABackupTheDayTheyStart() {
		on(BACKUP, 10);
		LocalDate today = LocalDate.of(2026, 12, 29);
		Assert.assertEquals(0, facts(today, true).get(0).get("backupAge"));
		Assert.assertEquals("counted from that day", 3, facts(today.plusDays(3), true).get(0).get("backupAge"));
		NoticeFacts.savedOn(c, today.plusDays(3));
		Assert.assertEquals(0, facts(today.plusDays(3), true).get(0).get("backupAge"));
		Assert.assertEquals("each day after is older", 1, facts(today.plusDays(3), true).get(1).get("backupAge"));
	}

	@Test
	public void theWordsLearnedSinceThePageWasOpened() {
		on(WORDS, 10);
		LocalDate today = LocalDate.of(2026, 12, 29);
		NoticeFacts.reviewed(c, 0);
		Assert.assertEquals(new Learned(c).all().size(), facts(today, true).get(0).get("newWords"));
		NoticeFacts.reviewed(c, 1000);
		Assert.assertEquals("erased since: counted from now", 0, facts(today, true).get(0).get("newWords"));
	}

	@Test
	public void aLanguageIsReadyOnlyForWhoAskedAndOnlyOnce() {
		LocalDate today = LocalDate.of(2026, 12, 29);
		NoticeFacts.ready(c);
		on(READY, 10);
		Assert.assertEquals(0, facts(today, false).get(0).get("ready"));
		NoticeFacts.ready(c);
		Assert.assertEquals(1, facts(today, false).get(0).get("ready"));
		NoticeFacts.told(c, READY);
		Assert.assertEquals(0, facts(today, false).get(0).get("ready"));
	}

	@Test
	public void theHotstringOfTheDayIsOneOfOursAndChanges() {
		on(TRICK, 10);
		on(EXERCISE, 10);
		LocalDate today = LocalDate.of(2026, 12, 29);
		List<Map<String, Object>> f = facts(today, true);
		Assert.assertEquals(Shared.Notices.RULES_DAYS, f.size());
		java.util.Set<Object> seen = new java.util.HashSet<Object>();
		for (Map<String, Object> d : f) {
			seen.add(d.get("trigger"));
			boolean ours = false;
			for (Hotstrings.Entry e : Store.shipped(c).all)
				ours |= e.trigger.equals(d.get("trigger")) && e.output.equals(d.get("output"));
			Assert.assertTrue("" + d.get("trigger"), ours);
		}
		Assert.assertTrue("" + seen, seen.size() > 1);
		Assert.assertFalse("not read when the keyboard closes", facts(today, false).get(0).containsKey("trick"));
	}

	@Test
	public void eachOpensItsPage() {
		for (int k = 0; k < Shared.Notices.KINDS_ID.length; k++) {
			String what = Shared.Notices.KINDS_OPENS[k];
			Intent i = Shadows.shadowOf(Told.opens(c, what, k)).getSavedIntent();
			String at = i.getComponent().getClassName();
			if (what.equals("practice")) Assert.assertEquals(Practice.class.getName(), at);
			else Assert.assertTrue(what, at.equals(Reglages.class.getName()) && i.getIntExtra(Reglages.PAGE, -1) >= 0);
		}
	}

	// ----- The permission -----

	private Reglages settings() {
		return Robolectric.buildActivity(Reglages.class, new Intent().putExtra(Reglages.PAGE, Reglages.NOTICES))
			.setup()
			.get();
	}

	private static String text(View v) {
		StringBuilder all = new StringBuilder();
		if (v instanceof TextView) all.append(((TextView) v).getText()).append('\n');
		if (v instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) v).getChildCount(); i++) all.append(
			text(((ViewGroup) v).getChildAt(i))
		);
		return all.toString();
	}

	private void turnsOn(String id) {
		prefs.edit().putBoolean(id, true).commit();
		ShadowLooper.idleMainLooper();
	}

	private static void answer(int button) {
		AlertDialog d = ShadowAlertDialog.getLatestAlertDialog();
		d.getButton(button).performClick();
		ShadowLooper.idleMainLooper();
	}

	@Test
	public void thePermissionIsAskedForAtTheFirstOneAndNeverAgainOnceRefused() {
		Shadows.shadowOf(all).setNotificationsEnabled(false);
		Reglages a = settings();
		String before = text(a.getWindow().getDecorView());
		Assert.assertFalse("nothing asked, nothing refused", before.contains(Shared.Texts.NOTICES_REFUSED));
		Assert.assertNull(ShadowAlertDialog.getLatestAlertDialog());
		turnsOn(DAY);
		Assert.assertEquals(
			Shared.Texts.NOTICES_WHY,
			Shadows.shadowOf(ShadowAlertDialog.getLatestAlertDialog()).getMessage().toString()
		);
		answer(DialogInterface.BUTTON_NEGATIVE);
		Assert.assertFalse("off again", prefs.getBoolean(DAY, true));
		Assert.assertFalse("later is no refusal", prefs.getBoolean(Consent.REFUSED, false));
		turnsOn(DAY);
		answer(DialogInterface.BUTTON_POSITIVE);
		Assert.assertEquals(Consent.PERMISSION, Shadows.shadowOf(a).getLastRequestedPermission().requestedPermissions[0]);
		a.onRequestPermissionsResult(
			Consent.ASKED,
			new String[] { Consent.PERMISSION },
			new int[] { PackageManager.PERMISSION_DENIED }
		);
		ShadowLooper.idleMainLooper();
		Assert.assertFalse(prefs.getBoolean(DAY, true));
		Assert.assertTrue(prefs.getBoolean(Consent.REFUSED, false));
		Assert.assertTrue(text(a.getWindow().getDecorView()).contains(Shared.Texts.NOTICES_REFUSED));
		ShadowAlertDialog.reset();
		turnsOn(BACKUP);
		Assert.assertNull("not asked again", ShadowAlertDialog.getLatestAlertDialog());
		Assert.assertFalse(prefs.getBoolean(BACKUP, true));
		Shadows.shadowOf(all).setNotificationsEnabled(true);
		turnsOn(BACKUP);
		Assert.assertTrue("given in the settings of Android", prefs.getBoolean(BACKUP, false));
		Assert.assertFalse("and Android will call", alarms().getScheduledAlarms().isEmpty());
	}

	@Test
	public void aFileOfSettingsAsksForNothing() {
		Shadows.shadowOf(all).setNotificationsEnabled(false);
		Robolectric.buildActivity(Reglages.class, new Intent().putExtra(Reglages.PAGE, Reglages.BACKUP)).setup().get();
		turnsOn(DAY);
		Assert.assertNull(ShadowAlertDialog.getLatestAlertDialog());
		Assert.assertTrue("kept as the file has it", prefs.getBoolean(DAY, false));
		Reglages a = settings();
		Assert.assertNull("nor when the page opens", ShadowAlertDialog.getLatestAlertDialog());
		row(a.getWindow().getDecorView(), Shared.Texts.NOTICES_MISSING).performClick();
		answer(DialogInterface.BUTTON_POSITIVE);
		Assert.assertEquals(Consent.PERMISSION, Shadows.shadowOf(a).getLastRequestedPermission().requestedPermissions[0]);
	}

	@Test
	public void onceGivenTheSwitchStays() {
		Shadows.shadowOf(all).setNotificationsEnabled(false);
		Reglages a = settings();
		turnsOn(StatusSpeed.ON);
		answer(DialogInterface.BUTTON_POSITIVE);
		Shadows.shadowOf(all).setNotificationsEnabled(true);
		a.onRequestPermissionsResult(
			Consent.ASKED,
			new String[] { Consent.PERMISSION },
			new int[] { PackageManager.PERMISSION_GRANTED }
		);
		Assert.assertTrue(prefs.getBoolean(StatusSpeed.ON, false));
	}

	@Test
	public void theBubbleNeedsNoPermission() {
		Shadows.shadowOf(all).setNotificationsEnabled(false);
		settings();
		turnsOn(Bubble.ON);
		Assert.assertTrue(prefs.getBoolean(Bubble.ON, false));
		Assert.assertNull(ShadowAlertDialog.getLatestAlertDialog());
	}

	@Test
	public void theWayToTheSettingsOfAndroid() {
		Shadows.shadowOf(all).setNotificationsEnabled(false);
		prefs.edit().putBoolean(Consent.REFUSED, true).commit();
		Reglages a = settings();
		View row = row(a.getWindow().getDecorView(), Shared.Texts.NOTICES_ALLOW);
		Assert.assertNotNull(row);
		row.performClick();
		Assert.assertEquals(
			Settings.ACTION_APP_NOTIFICATION_SETTINGS,
			Shadows.shadowOf(a).getNextStartedActivity().getAction()
		);
	}

	private static View row(View v, String says) {
		if (v.isClickable() && text(v).contains(says)) return v;
		if (v instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) v).getChildCount(); i++) {
			View r = row(((ViewGroup) v).getChildAt(i), says);
			if (r != null) return r;
		}
		return null;
	}
}
