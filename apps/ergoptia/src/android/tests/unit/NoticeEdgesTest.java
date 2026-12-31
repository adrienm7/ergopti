package keyboard;

import android.app.AlertDialog;
import android.app.Notification;
import android.app.NotificationManager;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.os.Build;
import android.provider.Settings;
import android.text.InputType;
import android.view.MotionEvent;
import android.view.View;
import android.widget.PopupWindow;
import java.io.File;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.security.GeneralSecurityException;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import org.json.JSONArray;
import org.junit.After;
import org.junit.Assert;
import org.junit.Before;
import org.junit.Test;
import org.robolectric.Robolectric;
import org.robolectric.RuntimeEnvironment;
import org.robolectric.Shadows;
import org.robolectric.shadows.ShadowAlertDialog;
import org.robolectric.shadows.ShadowLooper;
import org.robolectric.util.ReflectionHelpers;

/** The notifications, the speed outside and the phrases at their limits: an older Android, a damaged file, a broken Keystore. */
public class NoticeEdgesTest extends Bench {

	private static final int TEXT = InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_MULTI_LINE;
	private static final LocalDate DAY = LocalDate.of(2026, 12, 29);
	private final int real = Build.VERSION.SDK_INT;
	private final Vault.Box usual = Vault.box;
	private final PhraseBook.Printer printer = PhraseBook.printer;
	private Context c;
	private SharedPreferences prefs;
	private NotificationManager all;

	@Before
	public void open() throws Exception {
		c = RuntimeEnvironment.getApplication();
		prefs = Store.prefs(c);
		all = (NotificationManager) c.getSystemService(Context.NOTIFICATION_SERVICE);
		Shadows.shadowOf(all).setNotificationsEnabled(true);
		StatusSpeed.dismissed = false;
		Stats.restart();
		Stats.forget(c);
		Vault.box = SecretsTest.box();
		PhraseBook.printer = PhrasesTest.printer();
	}

	@After
	public void close() {
		sdk(real);
		Vault.box = usual;
		PhraseBook.printer = printer;
	}

	private static void sdk(int version) {
		ReflectionHelpers.setStaticField(Build.VERSION.class, "SDK_INT", version);
	}

	private void on(String id, int hour, String days) {
		prefs
			.edit()
			.putBoolean(id, true)
			.putInt(id + Notices.HOUR, hour)
			.putString(id + Notices.DAYS, days)
			.commit();
	}

	private Map<String, Object> facts(boolean whole) {
		Map<String, Notices.Choice> on = Told.on(c);
		List<Map<String, Object>> f = NoticeFacts.counted(c, on, DAY);
		NoticeFacts.read(c, on, DAY, f, whole);
		return f.get(0);
	}

	private static void done() throws Exception {
		written();
		ShadowLooper.idleMainLooper();
	}

	// ----- When and what -----

	@Test
	public void theNextOneIsTheFirstOfThoseTurnedOn() {
		LocalDateTime noon = DAY.atTime(12, 0);
		Map<String, Notices.Choice> on = new java.util.LinkedHashMap<String, Notices.Choice>();
		on.put("late", new Notices.Choice(20, "all"));
		on.put("soon", new Notices.Choice(15, "all"));
		on.put("later", new Notices.Choice(18, "all"));
		Assert.assertEquals(DAY.atTime(15, 0), Notices.next(on, noon));
		on.clear();
		on.put("never", new Notices.Choice(15, "8"));
		Assert.assertNull("no day of the week", Notices.next(on, noon));
	}

	@Test
	public void theFiguresOfTheDayAndOfTheWeek() {
		on("noticeDay", 20, "all");
		on("noticeWeek", 18, "all");
		Map<String, Object> f = facts(false);
		Assert.assertEquals(0, f.get("dayKeys"));
		Assert.assertEquals(0, f.get("weekMinutes"));
	}

	private static final String STREAK = "noticeStreak",
		GOAL = "noticeGoal",
		RECORD = "noticeRecord";

	/** A day of so many words, at so many words a minute; today is the last of them. */
	private static Figures typed(int[]... days) {
		Figures f = new Figures();
		for (int i = 0; i < days.length; i++) {
			if (days[i] == null) continue;
			Stats.Day d = new Stats.Day();
			d.keys = days[i][0] * 5;
			d.time = (days[i][0] * 60000L) / days[i][1];
			f.days[days.length - 1 - i] = d;
		}
		return f;
	}

	@Test
	public void theStreakEndsTonightOrTomorrow() {
		int[] some = { 100, 50 };
		Figures open = typed(some, some, some, null);
		Assert.assertEquals("nothing typed today", 3, open.ending(0));
		Assert.assertEquals("over tomorrow", 0, open.ending(1));
		Figures safe = typed(some, some, some, some);
		Assert.assertEquals("today counts already", 0, safe.ending(0));
		Assert.assertEquals("tomorrow without a key ends it", 4, safe.ending(1));
		Assert.assertEquals(0, safe.ending(2));
		Assert.assertEquals("a day without a key ended it before", 1, typed(some, null, some, null).ending(0));
	}

	@Test
	public void theGoalIsReachedInWords() {
		int[] day = { 500, 50 };
		Assert.assertEquals(500, typed(day).reached(500));
		Assert.assertEquals(0, typed(day).reached(501));
		Assert.assertEquals("yesterday is not today", 0, typed(day, null).reached(500));
	}

	@Test
	public void aRecordBeatsEveryOtherDay() {
		int[] slow = { 200, 40 },
			fast = { 200, 60 };
		Assert.assertEquals(60, typed(slow, null, fast).record());
		Assert.assertEquals("as fast is no record", 0, typed(fast, slow, fast).record());
		Assert.assertEquals("the first day beats none", 0, typed(fast).record());
		Assert.assertEquals("a few words have no speed", 0, typed(slow, new int[] { 10, 90 }).record());
	}

	@Test
	public void theDaysBeforeAreReadForWhoAsked() {
		for (int back = 0; back < 4; back++) {
			Stats.Day d = new Stats.Day();
			d.keys = 3000 - back;
			d.time = 600000 + back * 60000;
			c.getSharedPreferences(Stats.FILE, Context.MODE_PRIVATE)
				.edit()
				.putString(DAY.minusDays(back).toString(), d.write())
				.commit();
		}
		Stats.restart();
		Map<String, Object> f = facts(false);
		Assert.assertFalse(
			"off, nothing is read",
			f.containsKey("goal") || f.containsKey("record") || f.containsKey("streakAtRisk")
		);
		on(GOAL, 8, "all");
		Assert.assertFalse("the goal alone", facts(false).containsKey("record"));
		prefs.edit().putBoolean(GOAL, false).commit();
		on(RECORD, 8, "all");
		f = facts(false);
		Assert.assertEquals(60, f.get("record"));
		Assert.assertFalse(f.containsKey("goal") || f.containsKey("streakAtRisk"));
		on(STREAK, 19, "all");
		on(GOAL, 8, "all");
		f = facts(false);
		Assert.assertEquals(0, f.get("streakAtRisk"));
		Assert.assertEquals(1, f.get("goal"));
		Assert.assertEquals(600, f.get("dayWords"));
		prefs.edit().putInt("noticeGoalWords", 700).commit();
		Assert.assertEquals(0, facts(false).get("goal"));
		prefs.edit().putBoolean(RECORD, false).putBoolean(GOAL, false).commit();
		Assert.assertFalse(facts(false).containsKey("record"));
		Assert.assertEquals("tomorrow", 4, NoticeFacts.counted(c, Told.on(c), DAY).get(1).get("streakAtRisk"));
	}

	@Test
	public void theExerciseIsForTheLayoutsThatTeach() throws Exception {
		on("noticeExercise", 10, "all");
		Assert.assertEquals("a usual keyboard is not learned here", 0, facts(true).get("exercise"));
		int taught = 0,
			silent = 0;
		JSONArray all = new JSONArray(Store.asset(c, "index.json"));
		for (int i = 0; i < all.length(); i++) {
			String id = all.getJSONArray(i).getString(0);
			prefs.edit().putString("layout", id).commit();
			Big big = Store.layout(c).big;
			if (big == null || (big.teaches() ? taught++ : silent++) > 0) continue;
			Assert.assertEquals(id, big.teaches() ? 1 : 0, facts(true).get("exercise"));
			Assert.assertEquals("not read when the keyboard closes", 0, facts(false).get("exercise"));
		}
		Assert.assertTrue(taught > 0 && silent > 0);
	}

	@Test
	public void aPhraseIsToldOnlyWhileOneWaits() throws Exception {
		on("noticePhrase", 10, "all");
		Assert.assertEquals(0, facts(false).get("phrase"));
		Files.write(new File(c.getFilesDir(), "phrases.bin").toPath(), new byte[] { 1 });
		Assert.assertEquals(1, facts(false).get("phrase"));
		prefs.edit().putBoolean(PhraseBook.ON, false).commit();
		Assert.assertEquals("the option is off", 0, facts(false).get("phrase"));
	}

	@Test
	public void theWordsAreCountedFromTheFirstDay() {
		on("noticeWords", 10, "all");
		Assert.assertEquals(0, facts(true).get("newWords"));
	}

	// ----- Showing them -----

	@Test
	public void theClosingKeyboardLooksOnlyForWhatComesAtOnce() throws Exception {
		on("noticeReady", 0, "all");
		NoticeFacts.ready(c);
		Told.look(c, DAY.atTime(22, 0), false, null);
		done();
		Assert.assertEquals("too late in the evening", 0, Shadows.shadowOf(all).size());
		Told.look(c, DAY.atTime(15, 0), false, null);
		done();
		Assert.assertEquals(1, Shadows.shadowOf(all).size());
		// Whatever the hour of the test: the keyboard asks, and one that came does not come twice.
		Told.closed(c);
		done();
		Assert.assertEquals(1, Shadows.shadowOf(all).size());
	}

	@Test
	public void androidIsToldOnceThisIsDone() throws Exception {
		on("noticeBackup", LocalDateTime.now().getHour(), "all");
		prefs.edit().putBoolean("noticeSound", true).commit();
		NoticeFacts.savedOn(c, LocalDate.now().minusDays(400));
		c.sendBroadcast(new Intent(c, Told.class).setAction("due"));
		ShadowLooper.idleMainLooper();
		done();
		Notification n = Shadows.shadowOf(all).getAllNotifications().get(0);
		Assert.assertEquals(
			"with a sound for who asked for one",
			NotificationManager.IMPORTANCE_DEFAULT,
			all.getNotificationChannel(n.getChannelId()).getImportance()
		);
	}

	@Test
	public void whatIsForLaterIsNotShownNow() throws Exception {
		LocalDateTime now = LocalDateTime.now();
		// Tomorrow's day alone, so that nothing is due whatever the hour of the test.
		on("noticeBackup", 12, String.valueOf(now.plusDays(1).getDayOfWeek().getValue()));
		NoticeFacts.savedOn(c, now.toLocalDate().minusDays(400));
		new Told().onReceive(c, new Intent("due"));
		done();
		Assert.assertEquals(0, Shadows.shadowOf(all).size());
	}

	@Test
	public void anotherMessageDoesNothing() {
		new Told().onReceive(c, new Intent("other"));
		Assert.assertEquals(0, Shadows.shadowOf(all).size());
		Assert.assertFalse(StatusSpeed.dismissed);
	}

	// ----- The permission -----

	private Reglages settings() {
		return Robolectric.buildActivity(Reglages.class, new Intent().putExtra(Reglages.PAGE, Reglages.NOTICES))
			.setup()
			.get();
	}

	private void turnsOn(String id) {
		prefs.edit().putBoolean(id, true).commit();
		ShadowLooper.idleMainLooper();
	}

	@Test
	public void theSentenceClosedWithoutAnAnswerAsksNothing() {
		Shadows.shadowOf(all).setNotificationsEnabled(false);
		Reglages a = settings();
		turnsOn("noticeDay");
		ShadowAlertDialog.getLatestAlertDialog().cancel();
		ShadowLooper.idleMainLooper();
		Assert.assertFalse(prefs.getBoolean("noticeDay", true));
		Assert.assertFalse("no refusal either", prefs.getBoolean(Consent.REFUSED, false));
		Assert.assertNull(Shadows.shadowOf(a).getLastRequestedPermission());
	}

	@Test
	public void theRowThatAsksAgainTurnsNothingOff() {
		Shadows.shadowOf(all).setNotificationsEnabled(false);
		prefs.edit().putBoolean(StatusSpeed.ON, true).commit();
		ToldTest.row(settings().getWindow().getDecorView(), Shared.Texts.NOTICES_ACCESS).performClick();
		AlertDialog d = ShadowAlertDialog.getLatestAlertDialog();
		Assert.assertNotNull(d);
		d.cancel();
		ShadowLooper.idleMainLooper();
		Assert.assertTrue(prefs.getBoolean(StatusSpeed.ON, false));
	}

	@Test
	public void beforeAndroid13OnlyItsSettingsGiveIt() {
		Shadows.shadowOf(all).setNotificationsEnabled(false);
		Reglages a = settings();
		sdk(32);
		turnsOn("noticeDay");
		Assert.assertNull("that Android asks nothing", ShadowAlertDialog.getLatestAlertDialog());
		Assert.assertFalse(prefs.getBoolean("noticeDay", true));
		ToldTest.row(a.getWindow().getDecorView(), Shared.Texts.NOTICES_ALLOW).performClick();
		Assert.assertEquals(
			Settings.ACTION_APP_NOTIFICATION_SETTINGS,
			Shadows.shadowOf(a).getNextStartedActivity().getAction()
		);
	}

	@Test
	public void theHoursAreAskedAgainWhenEverythingChanges() {
		Reglages a = settings();
		on("noticeDay", 20, "all");
		a.onSharedPreferenceChanged(prefs, null);
		android.app.AlarmManager alarms = (android.app.AlarmManager) c.getSystemService(Context.ALARM_SERVICE);
		Assert.assertEquals(1, Shadows.shadowOf(alarms).getScheduledAlarms().size());
	}

	// ----- The speed outside -----

	@Test
	public void thePlaceOfTheBubbleStaysOnThisPhone() throws Exception {
		prefs.edit().putInt(Bubble.PLACE[0], 10).putInt(Bubble.PLACE[1], 20).putBoolean(Consent.REFUSED, true).commit();
		String file = Backup.write(c, false);
		for (String name : new String[] { Bubble.PLACE[0], Bubble.PLACE[1], Consent.REFUSED })
			Assert.assertFalse(name, file.contains(name));
	}

	@Test
	public void aFingerThatHardlyMovedTapsTheBubble() throws Exception {
		start(1170);
		field(TEXT);
		android.app.Activity a = Robolectric.buildActivity(android.app.Activity.class).setup().get();
		a.setContentView(fr);
		ShadowLooper.idleMainLooper();
		lay();
		Bubble b = new Bubble(k);
		b.show(v, 40);
		View pill = ReflectionHelpers.<PopupWindow>getField(b, "window").getContentView();
		for (int action : new int[] { MotionEvent.ACTION_DOWN, MotionEvent.ACTION_MOVE, MotionEvent.ACTION_CANCEL }) {
			MotionEvent e = MotionEvent.obtain(0, 0, action, action == MotionEvent.ACTION_MOVE ? 11 : 10, 10, 0);
			pill.dispatchTouchEvent(e);
			e.recycle();
		}
		Assert.assertFalse("nothing moved", prefs.contains(Bubble.PLACE[0]));
		b.hide();
	}

	@Test
	public void theSpeedLeavesOnceAndAsksAndroidNothingMore() {
		StatusSpeed s = new StatusSpeed(c);
		s.show(40, new int[] { 40 });
		s.hide();
		Assert.assertNull(Shadows.shadowOf(all).getNotification(StatusSpeed.ID));
		all.notify(StatusSpeed.ID, new Notification.Builder(c, StatusSpeed.CHANNEL).build());
		s.hide();
		Assert.assertNotNull("not ours any more", Shadows.shadowOf(all).getNotification(StatusSpeed.ID));
	}

	@Test
	public void theTileSaysOffWithoutTheStatistics() {
		SpeedTile t = Robolectric.buildService(SpeedTile.class).create().get();
		prefs.edit().putBoolean(StatusSpeed.ON, true).putBoolean(Stats.ON, false).commit();
		Assert.assertFalse(t.on());
		sdk(33);
		t.open();
		Intent page = Shadows.shadowOf(RuntimeEnvironment.getApplication()).getNextStartedActivity();
		Assert.assertEquals(Reglages.STATS, page.getIntExtra(Reglages.PAGE, -1));
	}

	@Test
	public void thePauseWaitsForTheKeyboard() throws Exception {
		k = Robolectric.buildService(K.class).create().get();
		prefs.edit().putBoolean(PauseTile.ON, true).commit();
		ShadowLooper.idleMainLooper();
		Assert.assertEquals(false, f(k, "learns"));
	}

	@Test
	public void thePauseWithoutAFieldWaitsForTheNextOne() throws Exception {
		start(1170);
		field(TEXT);
		k.i = null;
		prefs.edit().putBoolean(PauseTile.ON, true).commit();
		ShadowLooper.idleMainLooper();
		Assert.assertEquals(false, f(k, "learns"));
	}

	// ----- The phrases -----

	@Test
	public void whatIsTooLongIsNoPhrase() {
		StringBuilder b = new StringBuilder();
		while (b.length() <= Shared.Phrases.LONGEST) b.append("merci encore ");
		Assert.assertNull(Phrases.of(b + "."));
		Assert.assertEquals("", Phrases.same(" ."));
		Assert.assertEquals("a b", Phrases.same("  a  b"));
	}

	private PhraseBook book() throws Exception {
		PhraseBook b = new PhraseBook(
			c,
			new Runnable() {
				public void run() {}
			}
		);
		PhrasesTest.filed();
		return b;
	}

	private static void types(PhraseBook b, String phrase, int times) throws Exception {
		for (int i = 0; i < times; i++) {
			for (char x : phrase.toCharArray()) b.struck(String.valueOf(x));
			b.ended(phrase + ".");
		}
		PhrasesTest.filed();
	}

	private File file(String name) {
		return new File(c.getFilesDir(), name);
	}

	private static final String ONE = "merci pour votre message",
		OTHER = "bonne fin de journée à tous";

	@Test
	public void oneAnswerAtATime() throws Exception {
		PhraseBook b = book();
		types(b, ONE, Shared.Phrases.TIMES);
		Assert.assertEquals(ONE, Phrases.same(b.proposed()));
		types(b, ONE, 1);
		types(b, OTHER, Shared.Phrases.TIMES);
		Assert.assertEquals("the first still waits", ONE, Phrases.same(b.proposed()));
		b.answered();
		types(b, OTHER, 1);
		Assert.assertEquals(OTHER, Phrases.same(b.proposed()));
	}

	@Test
	public void anotherKeyboardFindsWhatWasCounted() throws Exception {
		types(book(), ONE, Shared.Phrases.TIMES - 1);
		PhraseBook b = book();
		Assert.assertNull(b.proposed());
		types(b, ONE, 1);
		Assert.assertEquals("and what is proposed", ONE, Phrases.same(book().proposed()));
		prefs.edit().putBoolean(PhraseBook.ON, false).commit();
		Assert.assertNull("turned off meanwhile", book().proposed());
		Assert.assertFalse(file("phrases.bin").exists());
		types(book(), ONE, 1);
		Assert.assertFalse(file("phrases.txt").exists());
	}

	@Test
	public void turnedOffTheNumbersGoToo() throws Exception {
		types(book(), ONE, 1);
		Assert.assertTrue(file("phrases.txt").exists());
		prefs.edit().putBoolean(PhraseBook.ON, false).commit();
		book();
		Assert.assertFalse(file("phrases.txt").exists());
	}

	@Test
	public void aDamagedFileBeginsAgain() throws Exception {
		Files.write(file("phrases.txt").toPath(), "x\n".getBytes(StandardCharsets.UTF_8));
		types(book(), ONE, Shared.Phrases.TIMES);
		Assert.assertTrue("counted all the same", PhraseBook.waits(c));
	}

	@Test
	public void aFileThatCannotBeReadNorWrittenStopsNothing() throws Exception {
		// A folder in its place, with something inside: Android can neither read, replace nor delete it.
		Assert.assertTrue(new File(file("phrases.txt"), "in").mkdirs());
		PhraseBook b = book();
		types(b, ONE, 1);
		b.forget();
		types(b, ONE, Shared.Phrases.TIMES);
		Assert.assertEquals(ONE, Phrases.same(b.proposed()));
	}

	/** A Keystore that answers with one of the errors of a phone where it is broken. */
	private static PhraseBook.Printer broken(final int how) {
		return new PhraseBook.Printer() {
			public byte[] print(byte[] text) throws GeneralSecurityException, IOException {
				if (how == 0) throw new IOException("broken");
				if (how == 1) throw new GeneralSecurityException("broken");
				throw new IllegalStateException("broken");
			}
		};
	}

	@Test
	public void aBrokenKeystoreCountsNothingAndStillTakesTheAnswer() throws Exception {
		PhraseBook b = book();
		b.answered();
		types(b, ONE, Shared.Phrases.TIMES);
		for (int how = 0; how < 3; how++) {
			PhraseBook.printer = broken(how);
			types(b, OTHER, Shared.Phrases.TIMES);
		}
		b.answered();
		PhrasesTest.filed();
		Assert.assertNull(b.proposed());
		Assert.assertFalse(file("phrases.bin").exists());
	}

	@Test
	public void theBookOfTheKeyboardIsTheOneOfTheSettings() throws Exception {
		PhraseBook first = book(),
			next = book();
		first.begin();
		next.begin();
		first.stop();
		Assert.assertSame("the next one stays", next, PhraseBook.of(c, null));
		next.stop();
	}

	/** The files are read on their own thread: their answer may come once the keys are gone, or before they are there. */
	@Test
	public void theBarFollowsAPhraseOnlyWhileItIsSeen() throws Exception {
		start(1170);
		field(TEXT);
		Runnable then = ReflectionHelpers.getField(f(k, "phrases"), "then");
		v.tips = new java.util.ArrayList<Tip>();
		k.shown = false;
		then.run();
		ReflectionHelpers.setField(Clavier.class, k, "view", null);
		then.run();
		Assert.assertTrue(v.tips.isEmpty());
	}

	@Test
	public void aSearchOfOursIsNotCounted() throws Exception {
		start(1170);
		field(TEXT);
		k.aside(
			new PageInput(
				v,
				new Runnable() {
					public void run() {}
				}
			)
		);
		for (int i = 0; i < Shared.Phrases.TIMES; i++) type(ONE + ".");
		k.aside(null);
		Assert.assertEquals("written in our own search", "", k.f.e.toString());
		PhrasesTest.filed();
		Assert.assertFalse(file("phrases.txt").exists());
	}

	@Test
	public void theSettingsShowThePhraseOnceItIsRead() throws Exception {
		PhraseBook kept = book();
		types(kept, ONE, Shared.Phrases.TIMES);
		// No keyboard lives, not even one of another test: the page reads the files itself.
		kept.begin();
		kept.stop();
		Reglages a = Robolectric.buildActivity(Reglages.class, new Intent().putExtra(Reglages.PAGE, Reglages.SUGGESTIONS))
			.setup()
			.get();
		PhrasesTest.filed();
		Assert.assertNotNull(ToldTest.row(a.getWindow().getDecorView(), Shared.Texts.PHRASES_TAKE));
	}

	@Test
	public void whatIsNotTheTextOfTheFieldIsNotCounted() throws Exception {
		start(1170);
		int address = InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_URI,
			mail = InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS;
		for (int type : new int[] { address, mail }) {
			field(type);
			for (int i = 0; i <= Shared.Phrases.TIMES; i++) for (char x : (ONE + ".").toCharArray())
				k.value(String.valueOf(x));
		}
		PhrasesTest.filed();
		Assert.assertFalse(file("phrases.txt").exists());
	}
}
