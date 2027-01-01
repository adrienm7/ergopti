package keyboard;

import android.app.AlertDialog;
import android.app.AppOpsManager;
import android.app.job.JobScheduler;
import android.app.usage.UsageEvents;
import android.app.usage.UsageStatsManager;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.content.pm.*;
import android.database.Cursor;
import android.database.sqlite.SQLiteDatabase;
import android.os.Process;
import android.view.View;
import android.view.ViewGroup;
import android.widget.TextView;
import ergopti.metrics.ScreenTime;
import java.time.*;
import java.util.*;
import org.json.JSONObject;
import org.junit.*;
import org.junit.runner.RunWith;
import org.robolectric.*;
import org.robolectric.android.controller.ActivityController;
import org.robolectric.annotation.Config;
import org.robolectric.annotation.Implementation;
import org.robolectric.annotation.Implements;
import org.robolectric.shadows.*;
import org.robolectric.util.ReflectionHelpers;
import org.robolectric.util.ReflectionHelpers.ClassParameter;

/** The time in each application, from Android's notes to the tables, the page and what the user erases or hides. */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 34)
public class ScreenLogTest {

	private static final long MINUTE = 60000,
		DAY = 24 * 60 * MINUTE;
	private static final String MAIL = "org.mail",
		WEB = "org.web",
		HOME = "org.home";

	private final Context c = RuntimeEnvironment.getApplication();
	private ShadowUsageStatsManager usage;
	private long noon;

	@Before
	public void phone() {
		ScreenLog.restart();
		c.deleteDatabase(ScreenLog.FILE);
		Store.prefs(c).edit().clear().commit();
		usage = Shadows.shadowOf(c.getSystemService(UsageStatsManager.class));
		noon = LocalDate.of(2027, 1, 14).atTime(12, 0).atZone(ZoneId.systemDefault()).toInstant().toEpochMilli();
		permission(AppOpsManager.MODE_ALLOWED);
		install(MAIL, "Courrier", ApplicationInfo.CATEGORY_PRODUCTIVITY, Intent.CATEGORY_LAUNCHER);
		install(WEB, "Navigateur", ApplicationInfo.CATEGORY_UNDEFINED, Intent.CATEGORY_LAUNCHER);
		install(HOME, "Accueil", ApplicationInfo.CATEGORY_UNDEFINED, Intent.CATEGORY_HOME);
	}

	@After
	public void close() {
		ScreenLog.restart();
	}

	private void permission(int mode) {
		Shadows.shadowOf(c.getSystemService(AppOpsManager.class)).setMode(
			AppOpsManager.OPSTR_GET_USAGE_STATS,
			Process.myUid(),
			c.getPackageName(),
			mode
		);
	}

	private void install(String app, String name, int category, String kind) {
		PackageInfo p = new PackageInfo();
		p.packageName = app;
		p.applicationInfo = new ApplicationInfo();
		p.applicationInfo.packageName = app;
		p.applicationInfo.nonLocalizedLabel = name;
		p.applicationInfo.category = category;
		ShadowPackageManager all = Shadows.shadowOf(c.getPackageManager());
		all.installPackage(p);
		ResolveInfo r = new ResolveInfo();
		r.activityInfo = new ActivityInfo();
		r.activityInfo.packageName = app;
		r.activityInfo.name = "Main";
		all.addResolveInfoForIntent(new Intent(Intent.ACTION_MAIN).addCategory(kind), r);
	}

	private void event(long at, int kind, String app) {
		usage.addEvent(
			ShadowUsageStatsManager.EventBuilder.buildEvent()
				.setTimeStamp(at)
				.setEventType(kind)
				.setPackage(app)
				.setClass("Main")
				.build()
		);
	}

	/** An application in front for some minutes. */
	private void stay(String app, long from, long minutes) {
		event(from, UsageEvents.Event.ACTIVITY_RESUMED, app);
		event(from + minutes * MINUTE, UsageEvents.Event.ACTIVITY_PAUSED, app);
	}

	private long sum(String app, long now) {
		Long ms = ScreenLog.sums(c, 1, now).get(app);
		return ms == null ? 0 : ms / MINUTE;
	}

	private List<String> table(String sql) {
		List<String> l = new ArrayList<>();
		try (
			SQLiteDatabase db = SQLiteDatabase.openDatabase(
				c.getDatabasePath(ScreenLog.FILE).getPath(),
				null,
				SQLiteDatabase.OPEN_READONLY
			);
			Cursor q = db.rawQuery(sql, null)
		) {
			while (q.moveToNext()) {
				StringBuilder s = new StringBuilder();
				for (int i = 0; i < q.getColumnCount(); i++) s.append(i == 0 ? "" : "|").append(q.getString(i));
				l.add(s.toString());
			}
		}
		return l;
	}

	@Test
	public void nothingIsReadWithoutThePermission() {
		stay(MAIL, noon, 5);
		permission(AppOpsManager.MODE_IGNORED);
		Assert.assertFalse(ScreenLog.read(c, noon + 10 * MINUTE));
		permission(AppOpsManager.MODE_DEFAULT);
		Assert.assertFalse(ScreenLog.read(c, noon + 10 * MINUTE));
		Shadows.shadowOf(RuntimeEnvironment.getApplication()).grantPermissions(
			android.Manifest.permission.PACKAGE_USAGE_STATS
		);
		Assert.assertTrue("a phone of a company may grant it itself", ScreenLog.read(c, noon + 10 * MINUTE));
		Assert.assertEquals(5, sum(MAIL, noon + 10 * MINUTE));
	}

	@Test
	public void theRowsAreThoseOfTheComputers() {
		stay(MAIL, noon, 5);
		stay(HOME, noon + 5 * MINUTE, 1);
		stay(WEB, noon + 6 * MINUTE, 3);
		event(noon + 9 * MINUTE, UsageEvents.Event.SCREEN_NON_INTERACTIVE, "android");
		event(noon + 20 * MINUTE, UsageEvents.Event.SCREEN_INTERACTIVE, "android");
		event(noon + 20 * MINUTE, UsageEvents.Event.KEYGUARD_HIDDEN, "android");
		Assert.assertTrue(ScreenLog.read(c, noon + 21 * MINUTE));
		String at = Instant.ofEpochMilli(noon + 5 * MINUTE)
			.toString()
			.replace("Z", ".000Z");
		int offset = ZoneId.systemDefault().getRules().getOffset(Instant.ofEpochMilli(noon)).getTotalSeconds() / 60;
		Assert.assertEquals(
			Arrays.asList(
				"1|" + at + "|2027-01-14|org.mail|org.web|300000|" + offset,
				"2|" + at.replace(":05:", ":09:") + "|2027-01-14|org.web|null|180000|" + offset
			),
			table("SELECT id, ts, date, prev_app, next_app, duration_ms, utc_offset_min FROM events_app_switch")
		);
		Assert.assertEquals(
			Arrays.asList("wake|null", "passive_period|{\"kind\":\"lock\",\"duration_ms\":660000}", "unlock|null"),
			table("SELECT action, metadata_json FROM events_system ORDER BY id")
		);
	}

	@Test
	public void aKeyboardKilledBetweenTwoReadingsMissesNothingAndCountsNothingTwice() {
		stay(MAIL, noon, 5);
		ScreenLog.read(c, noon + 3 * MINUTE);
		Assert.assertEquals(3, sum(MAIL, noon));
		ScreenLog.restart();
		stay(WEB, noon + 5 * MINUTE, 3);
		for (int i = 0; i < 3; i++) {
			ScreenLog.read(c, noon + 10 * MINUTE);
			Assert.assertEquals(5, sum(MAIL, noon));
			Assert.assertEquals(3, sum(WEB, noon));
			ScreenLog.restart();
		}
		// The day after, the one before is closed and stays.
		stay(MAIL, noon + DAY, 2);
		ScreenLog.read(c, noon + DAY + 5 * MINUTE);
		ScreenLog.read(c, noon + DAY + 6 * MINUTE);
		Assert.assertEquals(2, sum(MAIL, noon + DAY));
		Assert.assertEquals(7 * MINUTE, (long) ScreenLog.sums(c, 7, noon + DAY).get(MAIL));
		Assert.assertNull(ScreenLog.lost(c));
		Assert.assertEquals(noon + DAY + 6 * MINUTE, ScreenLog.lastRead(c));
	}

	@Test
	public void aHoleIsSaidAndWhatWasKnownStays() {
		stay(MAIL, noon, 5);
		ScreenLog.read(c, noon + 10 * MINUTE);
		stay(WEB, noon + 20 * DAY, 3);
		ScreenLog.read(c, noon + 20 * DAY + 10 * MINUTE);
		Assert.assertEquals("2027-01-27", ScreenLog.lost(c));
		Assert.assertEquals(5 * MINUTE, (long) ScreenLog.sums(c, 30, noon + 20 * DAY).get(MAIL));
		Assert.assertEquals(3, sum(WEB, noon + 20 * DAY));
	}

	@Test
	public void aDayStaysUntilTheUserErasesIt() {
		stay(MAIL, noon, 5);
		ScreenLog.read(c, noon + 10 * MINUTE);
		ScreenLog.read(c, noon + 3 * 366 * DAY);
		Assert.assertEquals(1, table("SELECT 1 FROM events_app_switch").size());
		ScreenLog.forget(c, noon + 3 * 366 * DAY);
		Assert.assertEquals(0, table("SELECT 1 FROM events_app_switch").size());
	}

	@Test
	public void whatIsErasedIsNotTakenAgainFromAndroid() {
		stay(MAIL, noon, 5);
		ScreenLog.read(c, noon + 10 * MINUTE);
		ScreenLog.forget(c, noon + 11 * MINUTE);
		Assert.assertTrue(ScreenLog.sums(c, 365, noon).isEmpty());
		stay(WEB, noon + 12 * MINUTE, 3);
		ScreenLog.read(c, noon + 20 * MINUTE);
		Assert.assertEquals(Collections.singleton(WEB), ScreenLog.sums(c, 365, noon).keySet());
	}

	@Test
	public void aHiddenApplicationLeavesNoTrace() {
		stay(WEB, noon - DAY, 5);
		stay(MAIL, noon - DAY + 5 * MINUTE, 5);
		stay(WEB, noon, 5);
		stay(MAIL, noon + 5 * MINUTE, 5);
		stay(WEB, noon + 10 * MINUTE, 5);
		ScreenLog.read(c, noon + 20 * MINUTE);
		ScreenLog.hide(c, MAIL, true);
		for (int i = 0; i < 2; i++) {
			Assert.assertEquals(
				Collections.emptyList(),
				table("SELECT 1 FROM events_app_switch WHERE prev_app='org.mail' OR next_app='org.mail'")
			);
			Assert.assertEquals(10, sum(WEB, noon));
			ScreenLog.read(c, noon + 21 * MINUTE);
		}
		Assert.assertEquals(Collections.singleton(MAIL), ScreenLog.hidden(c));
		ScreenLog.hide(c, MAIL, false);
		ScreenLog.read(c, noon + 22 * MINUTE);
		Assert.assertEquals("the day under way counts it again", 5, sum(MAIL, noon));
		Assert.assertTrue(ScreenLog.hidden(c).isEmpty());
	}

	@Test
	public void thePageOfTheComputersReadsTheDays() throws Exception {
		install("org.other", "Courrier", ApplicationInfo.CATEGORY_GAME, Intent.CATEGORY_LAUNCHER);
		// A category of a later Android
		install("org.reader", "Lecteur", 99, Intent.CATEGORY_LAUNCHER);
		for (int i = 0; i < 2; i++) stay("org.reader", noon - (7 * 60 - 4 * i) * MINUTE, 1);
		stay(MAIL, noon - 10 * MINUTE, 15);
		stay("org.other", noon + 5 * MINUTE, 1);
		stay("org.gone", noon + 6 * MINUTE, 1);
		event(noon + 7 * MINUTE, UsageEvents.Event.SCREEN_NON_INTERACTIVE, "android");
		event(noon + 9 * MINUTE, UsageEvents.Event.SCREEN_INTERACTIVE, "android");
		event(noon + 9 * MINUTE, UsageEvents.Event.KEYGUARD_HIDDEN, "android");
		ScreenLog.read(c, noon + 10 * MINUTE);
		JSONObject day = ScreenLog.manifest(c).getJSONObject("2027-01-14"),
			mail = day.getJSONObject("Courrier");
		Assert.assertEquals(15 * MINUTE, mail.getLong("app_time_ms"));
		Assert.assertEquals("productivity", mail.getString("category"));
		Assert.assertEquals(10 * MINUTE, mail.getJSONObject("hourly").getJSONObject("11").getLong("time_ms"));
		Assert.assertEquals(5 * MINUTE, mail.getJSONObject("hourly").getJSONObject("12").getLong("time_ms"));
		Assert.assertEquals(1, mail.getJSONObject("switches_to").getInt("Courrier (org.other)"));
		Assert.assertEquals("games", day.getJSONObject("Courrier (org.other)").getString("category"));
		Assert.assertEquals("general", day.getJSONObject("org.gone").getString("category"));
		Assert.assertEquals("general", day.getJSONObject("Lecteur").getString("category"));
		Assert.assertEquals(2 * MINUTE, day.getJSONObject("Lecteur").getLong("app_time_ms"));
		Assert.assertTrue(day.getJSONObject("Lecteur").getJSONObject("hourly").has("05"));
		Assert.assertEquals(1, day.getJSONObject("_sys").getInt("unlock"));
		Assert.assertEquals(2 * MINUTE, day.getJSONObject("_system").getLong("locked_ms"));
		Assert.assertEquals(1, day.getJSONObject("_system").getInt("passive_count"));
	}

	@Test
	public void aPhoneNotYetUnlockedAnswersNothingAndNothingIsLost() {
		Shadows.shadowOf(c.getSystemService(android.os.UserManager.class)).setUserUnlocked(false);
		stay(MAIL, noon, 5);
		boolean read = ScreenLog.read(c, noon + 10 * MINUTE);
		Shadows.shadowOf(c.getSystemService(android.os.UserManager.class)).setUserUnlocked(true);
		ScreenLog.read(c, noon + 11 * MINUTE);
		Assert.assertEquals("read before: " + read, 5, sum(MAIL, noon));
	}

	/** What Android answers before the first unlocking. */
	@Implements(UsageStatsManager.class)
	public static class Locked extends ShadowUsageStatsManager {

		@Implementation
		protected UsageEvents queryEvents(long from, long to) {
			return null;
		}
	}

	@Test
	@Config(shadows = Locked.class)
	public void noAnswerIsNotAReading() {
		Assert.assertFalse(ScreenLog.read(c, noon));
		Assert.assertEquals(0, ScreenLog.lastRead(c));
	}

	@Test
	public void aFileOfAnotherVersionIsRefused() {
		ScreenLog.read(c, noon);
		ScreenLog.restart();
		try (
			SQLiteDatabase db = SQLiteDatabase.openDatabase(
				c.getDatabasePath(ScreenLog.FILE).getPath(),
				null,
				SQLiteDatabase.OPEN_READWRITE
			)
		) {
			db.setVersion(db.getVersion() + 1);
		}
		Assert.assertThrows(RuntimeException.class, () -> ScreenLog.due(c, noon));
	}

	@Test
	public void aFileThatNoVersionHereKnowsHowToChangeIsRefused() {
		ScreenLog log = ReflectionHelpers.callConstructor(ScreenLog.class, ClassParameter.from(Context.class, c));
		Exception e = Assert.assertThrows(IllegalStateException.class, () -> log.onUpgrade(null, 1, 2));
		Assert.assertEquals("screen time: version 1 to 2", e.getMessage());
	}

	@Test
	public void theKeyboardAsksAgainAfterAWhileOnly() {
		Assert.assertTrue(ScreenLog.due(c, noon));
		ScreenLog.read(c, noon);
		Assert.assertFalse(ScreenLog.due(c, noon + 14 * MINUTE));
		Assert.assertTrue(ScreenLog.due(c, noon + 15 * MINUTE));
		Assert.assertTrue("the clock was put back", ScreenLog.due(c, noon - DAY));
	}

	@Test
	public void theJobWaitsForThePermissionAndEndsWithIt() {
		JobScheduler jobs = c.getSystemService(JobScheduler.class);
		permission(AppOpsManager.MODE_IGNORED);
		ScreenJob.plan(c);
		Assert.assertTrue(jobs.getAllPendingJobs().isEmpty());
		permission(AppOpsManager.MODE_ALLOWED);
		ScreenJob.plan(c);
		ScreenJob.plan(c);
		Assert.assertEquals(1, jobs.getAllPendingJobs().size());
		Assert.assertEquals(Shared.ScreenTime.JOB_MS, jobs.getAllPendingJobs().get(0).getIntervalMillis());
		permission(AppOpsManager.MODE_IGNORED);
		ScreenJob.plan(c);
		Assert.assertTrue(jobs.getAllPendingJobs().isEmpty());
	}

	@Test
	public void theJobReads() throws Exception {
		stay(MAIL, System.currentTimeMillis() - 1000, 0);
		ScreenJob job = Robolectric.setupService(ScreenJob.class);
		Assert.assertTrue(job.onStartJob(null));
		for (int i = 0; i < 200 && ScreenLog.lastRead(c) == 0; i++) Thread.sleep(20);
		Assert.assertTrue(ScreenLog.lastRead(c) > 0);
		Assert.assertFalse(job.onStopJob(null));
	}

	// ----- Another phone -----

	@Test
	public void anotherPhoneGoesOnWithTheDaysAndTheHiddenOnes() throws Exception {
		stay(WEB, noon, 5);
		ScreenLog.hide(c, MAIL, true);
		ScreenLog.read(c, noon + 10 * MINUTE);
		String before = table("SELECT value FROM meta WHERE key='device_id'").get(0);
		java.io.File copy = new java.io.File(c.getFilesDir(), "copy");
		Assert.assertTrue(ScreenLog.copy(c, copy));
		ScreenLog.restart();
		c.deleteDatabase(ScreenLog.FILE);
		Assert.assertFalse(ScreenLog.copy(c, new java.io.File(c.getFilesDir(), "none")));
		// The same day: what the phone before counted must not be written again from the events of this one.
		ScreenLog.takes(c, copy, noon + 20 * MINUTE);
		stay(WEB, noon + 30 * MINUTE, 2);
		ScreenLog.read(c, noon + 40 * MINUTE);
		ScreenLog.read(c, noon + 41 * MINUTE);
		Assert.assertEquals(7, sum(WEB, noon));
		Assert.assertEquals(Collections.singleton(MAIL), ScreenLog.hidden(c));
		Assert.assertEquals(2, table("SELECT DISTINCT device_id FROM events_app_switch").size());
		Assert.assertNotEquals(before, table("SELECT value FROM meta WHERE key='device_id'").get(0));
		Assert.assertFalse(copy.exists());
	}

	// ----- The background -----

	private Reglages background() {
		ActivityController<Reglages> a = Robolectric.buildActivity(
			Reglages.class,
			new Intent().putExtra(Reglages.PAGE, Reglages.BACKGROUND)
		);
		a.setup();
		return a.get();
	}

	private boolean says(String text) {
		return find(background().getWindow().getDecorView(), text) != null;
	}

	/** A phone that opens a page of its settings only when it is the one named. */
	private void opens(String action) {
		ComponentName settings = new ComponentName("org.android", "Settings");
		ShadowPackageManager all = Shadows.shadowOf(c.getPackageManager());
		all.addActivityIfNotPresent(settings);
		IntentFilter page = new IntentFilter(action);
		page.addCategory(Intent.CATEGORY_DEFAULT);
		all.addIntentFilterForActivity(settings, page);
		Shadows.shadowOf(RuntimeEnvironment.getApplication()).checkActivities(true);
	}

	@Test
	public void aPhoneWithoutTheExactPageOpensTheNearestOne() {
		Reglages a = background();
		opens(android.provider.Settings.ACTION_SETTINGS);
		tap(a, Shared.Texts.BACKGROUND_OPEN);
		Assert.assertEquals(
			android.provider.Settings.ACTION_SETTINGS,
			Shadows.shadowOf(a).getNextStartedActivity().getAction()
		);
		Shadows.shadowOf(RuntimeEnvironment.getApplication()).checkActivities(false);
		permission(AppOpsManager.MODE_IGNORED);
		a = page();
		opens(android.provider.Settings.ACTION_USAGE_ACCESS_SETTINGS);
		tap(a, Shared.Texts.SCREEN_TIME_ALLOW);
		Assert.assertNull("the list, not a page", Shadows.shadowOf(a).getNextStartedActivity().getData());
	}

	@Test
	public void theBackgroundIsSaidAsItIs() {
		ShadowPowerManager power = Shadows.shadowOf(c.getSystemService(android.os.PowerManager.class));
		Assert.assertTrue(says(Shared.Texts.BACKGROUND_SAVED));
		Assert.assertTrue(says(Shared.Texts.BACKGROUND_NEVER));
		Assert.assertTrue(says(Shared.Texts.BACKGROUND_NONE_LOST));
		Assert.assertFalse(says(Shared.Texts.BACKGROUND_FORBIDDEN));
		power.setIgnoringBatteryOptimizations(c.getPackageName(), true);
		Shadows.shadowOf(c.getSystemService(android.app.ActivityManager.class)).setBackgroundRestricted(true);
		Assert.assertTrue(says(Shared.Texts.BACKGROUND_FREE));
		Assert.assertTrue(says(Shared.Texts.BACKGROUND_FORBIDDEN));
		ScreenLog.read(c, noon);
		ScreenLog.read(c, noon + 20 * DAY);
		Assert.assertTrue(says("Avant le 27 janvier 2027"));
		Assert.assertFalse(says(Shared.Texts.BACKGROUND_NEVER));
		permission(AppOpsManager.MODE_IGNORED);
		Assert.assertFalse(says(Shared.Texts.BACKGROUND_NONE_LOST));
	}

	@Test
	public void theBatteryOfAndroidOpens() {
		Reglages a = background();
		tap(a, Shared.Texts.BACKGROUND_OPEN);
		Assert.assertEquals(
			android.provider.Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS,
			Shadows.shadowOf(a).getNextStartedActivity().getAction()
		);
	}

	@Test
	public void eachMakerHasItsSteps() {
		Assert.assertFalse(says(Shared.Texts.BACKGROUND_MAKER));
		for (int i = 0; i < Shared.Background.MAKERS_NAME.length; i++) for (String brand : Shared.Background.MAKERS_BRANDS[
			i
		].split("\n")) {
			ShadowBuild.setManufacturer(brand.toUpperCase(Locale.ROOT));
			Assert.assertTrue(brand, says(Shared.Background.MAKERS_NAME[i]));
			Assert.assertTrue(brand, says("1. " + Shared.Background.MAKERS_STEPS[i].split("\n")[0]));
			Assert.assertTrue(brand, says("D’après " + Shared.Background.MAKERS_SOURCE[i]));
		}
	}

	// ----- The page -----

	private Reglages page() {
		ActivityController<Reglages> a = Robolectric.buildActivity(
			Reglages.class,
			new Intent().putExtra(Reglages.PAGE, Reglages.STATS)
		);
		a.setup();
		return a.get();
	}

	private static TextView find(View v, String text) {
		if (v instanceof TextView && ((TextView) v).getText().toString().equals(text)) return (TextView) v;
		if (v instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) v).getChildCount(); i++) {
			TextView t = find(((ViewGroup) v).getChildAt(i), text);
			if (t != null) return t;
		}
		return null;
	}

	private static void tap(Reglages a, String text) {
		View v = find(a.getWindow().getDecorView(), text);
		Assert.assertNotNull(text, v);
		while (!v.hasOnClickListeners()) v = (View) v.getParent();
		v.performClick();
		ShadowLooper.idleMainLooper();
	}

	private static void yes() {
		((AlertDialog) ShadowAlertDialog.getLatestDialog()).getButton(AlertDialog.BUTTON_POSITIVE).performClick();
		ShadowLooper.idleMainLooper();
	}

	@Test
	public void thePermissionIsOneTouchAway() {
		permission(AppOpsManager.MODE_IGNORED);
		Reglages a = page();
		Assert.assertNull(find(a.getWindow().getDecorView(), Shared.Texts.SCREEN_TIME_FORGET));
		tap(a, Shared.Texts.SCREEN_TIME_ALLOW);
		Intent opened = Shadows.shadowOf(a).getNextStartedActivity();
		Assert.assertEquals(android.provider.Settings.ACTION_USAGE_ACCESS_SETTINGS, opened.getAction());
		Assert.assertEquals("package:" + c.getPackageName(), opened.getDataString());
	}

	@Test
	public void thePageHidesCountsAgainAndErases() {
		long now = System.currentTimeMillis();
		event(now - 5000, UsageEvents.Event.ACTIVITY_RESUMED, MAIL);
		ScreenLog.read(c, now);
		Reglages a = page();
		tap(a, "Courrier");
		yes();
		Assert.assertEquals(Collections.singleton(MAIL), ScreenLog.hidden(c));
		Assert.assertNotNull(find(a.getWindow().getDecorView(), Shared.Texts.SCREEN_TIME_HIDDEN));
		Assert.assertNotNull(find(a.getWindow().getDecorView(), Shared.Texts.SCREEN_TIME_NONE));
		tap(a, Shared.Texts.SCREEN_TIME_COUNT_AGAIN);
		Assert.assertTrue(ScreenLog.hidden(c).isEmpty());
		ScreenLog.read(c, now + 1);
		tap(a, Shared.Texts.SCREEN_TIME_FORGET);
		yes();
		Assert.assertTrue(ScreenLog.sums(c, 7, now).isEmpty());
	}

	@Test
	public void thePageShowsTheLongestAndReadsAgain() throws Exception {
		long now = System.currentTimeMillis();
		int many = Shared.ScreenTime.LISTED + 1;
		for (int i = 0; i < many; i++) {
			install("org.a" + i, "Application " + i + " ", ApplicationInfo.CATEGORY_GAME, Intent.CATEGORY_LAUNCHER);
			event(now - (many - i) * 100 - 5000, UsageEvents.Event.ACTIVITY_RESUMED, "org.a" + i);
		}
		Reglages a = page(),
			gone = page();
		gone.finish();
		for (int i = 0; i < 200 && ScreenLog.lastRead(c) == 0; i++) Thread.sleep(20);
		String last = "Application " + (many - 1) + " ";
		for (int i = 0; i < 100 && find(a.getWindow().getDecorView(), last) == null; i++) {
			Thread.sleep(20);
			ShadowLooper.idleMainLooper();
		}
		int shown = 0;
		for (int i = 0; i < many; i++) if (find(a.getWindow().getDecorView(), "Application " + i + " ") != null) shown++;
		Assert.assertEquals(Shared.ScreenTime.LISTED, shown);
	}

	@Test
	public void aRecentReadingIsEnough() throws Exception {
		long now = System.currentTimeMillis();
		ScreenLog.read(c, now - 1);
		java.util.concurrent.CountDownLatch done = new java.util.concurrent.CountDownLatch(1);
		ScreenJob.soon(c, done::countDown);
		Assert.assertTrue(done.await(5, java.util.concurrent.TimeUnit.SECONDS));
		Assert.assertEquals(now - 1, ScreenLog.lastRead(c));
	}

	/** Waits for the readings under way, then for what they ask of the page. */
	private static void readingsEnd() throws Exception {
		for (Thread t : Thread.getAllStackTraces().keySet()) if (t.getName().equals("screen time")) t.join(5000);
		ShadowLooper.idleMainLooper();
	}

	@Test
	public void nothingIsReadAfterThePermissionIsTakenBack() throws Exception {
		stay(MAIL, System.currentTimeMillis() - 1000, 0);
		permission(AppOpsManager.MODE_IGNORED);
		ScreenJob.soon(c, null);
		readingsEnd();
		Assert.assertEquals(0, ScreenLog.lastRead(c));
	}

	@Test
	public void aPageLeftDuringTheReadingIsNotDrawnAgain() throws Exception {
		event(System.currentTimeMillis() - 5000, UsageEvents.Event.ACTIVITY_RESUMED, MAIL);
		ActivityController<Reglages> a = Robolectric.buildActivity(
			Reglages.class,
			new Intent().putExtra(Reglages.PAGE, Reglages.STATS)
		);
		// The reading waits for the file until the page is gone.
		synchronized (ScreenLog.class) {
			a.setup().pause().stop().destroy();
		}
		View left = a.get().getWindow().getDecorView();
		readingsEnd();
		Assert.assertTrue(ScreenLog.lastRead(c) > 0);
		Assert.assertNull(find(left, "Courrier"));
	}

	@Test
	public void theTimesAreWrittenShort() {
		Assert.assertEquals("0 min", ScreenPage.time(0));
		Assert.assertEquals("< 1 min", ScreenPage.time(30000));
		Assert.assertEquals("59 min", ScreenPage.time(59 * MINUTE));
		Assert.assertEquals("2 h 05 min", ScreenPage.time(125 * MINUTE));
		Assert.assertEquals("1 h 10 min", ScreenPage.time(70 * MINUTE));
	}
}
