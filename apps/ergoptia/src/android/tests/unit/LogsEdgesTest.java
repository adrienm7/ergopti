package keyboard;

import static org.junit.Assert.*;

import android.app.ActivityManager;
import android.app.ApplicationExitInfo;
import android.content.Context;
import android.os.SystemClock;
import android.text.InputType;
import android.view.FrameMetrics;
import android.view.MotionEvent;
import android.view.View;
import android.view.Window;
import java.io.ByteArrayInputStream;
import java.io.File;
import java.io.IOException;
import java.io.InputStream;
import java.lang.reflect.Field;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.time.Duration;
import java.time.LocalDate;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import org.json.JSONObject;
import org.junit.After;
import org.junit.Test;
import org.robolectric.RuntimeEnvironment;
import org.robolectric.Shadows;
import org.robolectric.annotation.Config;
import org.robolectric.shadow.api.Shadow;
import org.robolectric.shadows.ShadowActivityManager;
import org.robolectric.shadows.ShadowSystemClock;

/** What the logs do at their edges: a finger that writes nothing, a file that stays, a process without them. */
@Config(sdk = 34, qualifiers = "w390dp-h860dp-xhdpi")
public class LogsEdgesTest extends BigBench {

	private static final int TEXT = InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_CAP_SENTENCES;

	private static Context app() {
		return RuntimeEnvironment.getApplication();
	}

	private void detailed() throws Exception {
		start(NARROW);
		ready();
		LogsTest.detail(true);
		field(TEXT);
		v.shift = 0;
	}

	@After
	public void off() {
		LogsTest.detail(false);
	}

	private void touch(int action, float x, float y, float mm) {
		touch(action, x, y, mm, 0);
	}

	private void touch(int action, float x, float y, float mm, int flags) {
		MotionEvent.PointerProperties p = new MotionEvent.PointerProperties();
		MotionEvent.PointerCoords c = new MotionEvent.PointerCoords();
		c.x = x;
		c.y = y;
		c.touchMajor = (mm * k.getResources().getDisplayMetrics().xdpi) / 25.4f;
		c.touchMinor = c.touchMajor / 1.5f;
		long t = SystemClock.uptimeMillis();
		v.dispatchTouchEvent(
			MotionEvent.obtain(
				t,
				t,
				action,
				1,
				new MotionEvent.PointerProperties[] { p },
				new MotionEvent.PointerCoords[] { c },
				0,
				0,
				1,
				1,
				0,
				0,
				0,
				flags
			)
		);
	}

	private static String last(String kind, String name) throws Exception {
		List<JSONObject> l = LogsTest.of(kind);
		return l.isEmpty() ? "none" : l.get(l.size() - 1).getString(name);
	}

	/** A line that waits to be told again is told before the files leave, and only once. */
	@Test
	public void theLinesHeldBackAreTold() throws Exception {
		detailed();
		Logger.warn("test", "the same line");
		Logger.warn("test", "the same line");
		String first = LogsTest.plain(),
			second = LogsTest.plain();
		assertTrue(first, first.contains("1 identical line suppressed"));
		assertEquals(
			first.split("identical line suppressed", -1).length,
			second.split("identical line suppressed", -1).length
		);
	}

	// ----- The fingers -----

	@Test
	public void eachFingerSaysWhatItDid() throws Exception {
		detailed();
		Store.prefs(k).edit().putBoolean("swipe", true).commit();
		float[] p = at(Board.CHAR, "KeyF");
		float row = (float) g("rowH");
		touch(0, p[0], p[1], 9);
		touch(2, p[0], p[1] - row, 9);
		touch(1, p[0], p[1] - row, 9);
		assertEquals("the capital above", "slide", last("touch", "did"));
		touch(0, p[0], p[1], 9);
		ShadowSystemClock.advanceBy(Duration.ofSeconds(2));
		org.robolectric.shadows.ShadowLooper.idleMainLooper();
		touch(1, p[0], p[1], 9);
		assertEquals("held for its other signs", "hold", last("touch", "did"));
		float[] space = at(Board.SPACE, null);
		touch(0, space[0], space[1], 9);
		touch(2, space[0] + 3 * row, space[1], 9);
		touch(1, space[0] + 3 * row, space[1], 9);
		assertEquals("the cursor it moved", "slide", last("touch", "did"));
		int told = LogsTest.of("touch").size();
		touch(0, p[0], p[1], 9);
		touch(2, p[0], p[1], 40);
		touch(1, p[0], p[1], 40);
		assertEquals("a palm is told once", told + 1, LogsTest.of("touch").size());
		assertEquals("palm", last("touch", "did"));
		touch(0, p[0], p[1], 9);
		touch(1, p[0], p[1], 9, MotionEvent.FLAG_CANCELED);
		assertEquals("one that Android takes back", told + 2, LogsTest.of("touch").size());
		assertEquals("palm", last("touch", "did"));
		touch(0, p[0], 1, 9);
		touch(1, p[0], 1, 9);
		assertEquals("no key there", told + 2, LogsTest.of("touch").size());
	}

	/** A finger still down when the setting goes off leaves nothing: the logs may have been erased meanwhile. */
	@Test
	public void aFingerThatOutlivesThemIsNotTold() throws Exception {
		detailed();
		float[] p = at(Board.CHAR, "KeyF");
		touch(0, p[0], p[1], 9);
		LogsTest.detail(false);
		touch(1, p[0], p[1], 9);
		assertTrue(LogsTest.of("touch").isEmpty());
		assertEquals("its key still writes", 1, k.f.e.length());
	}

	/** The big keys do not weigh their neighbors, and the name the user gave to a layout stays theirs. */
	@Test
	public void theBoardsThatAreNotOurs() throws Exception {
		board("board-thumbs", OPEN);
		LogsTest.detail(true);
		field(TEXT);
		v.shift = 0;
		float[] big = middle(keys().get(0));
		touch(0, big[0], big[1], 9);
		touch(1, big[0], big[1], 9);
		assertFalse(LogsTest.of("touch").get(0).has("near"));
		String own = Store.importLayout(app(), "", FilesTest.layout("Zorglub", "a").getBytes(StandardCharsets.UTF_8));
		Store.choose(k, own);
		field(TEXT);
		tap(Board.CHAR, "KeyF");
		String id = last("board", "id");
		assertTrue(id, id.startsWith("own/") && !id.contains("orglub"));
	}

	@Test
	public void theSameKeysAreToldAgainAfterAWhile() throws Exception {
		detailed();
		float[] frame = { 1, 2 };
		List<Object[]> none = new ArrayList<Object[]>();
		int first = Trace.now.board("x", frame, none);
		assertEquals(first, Trace.now.board("x", frame, none));
		ShadowSystemClock.advanceBy(Duration.ofMillis(Shared.Tuning.LOGS_BOARD_MS));
		assertEquals(first + 1, Trace.now.board("x", frame, none));
	}

	// ----- What is never told -----

	@Test
	public void aFieldThatIsLeftSaysNothing() throws Exception {
		detailed();
		Trace t = Trace.now;
		t.closes();
		t.writes(Trace.By.KEY, 0, "a");
		t.offers(new ArrayList<Object[]>());
		t.mends("a", "b");
		t.refuses("a", "b");
		t.erases();
		assertNull(t.lands(0));
		for (String kind : new String[] { "write", "offer", "mend", "refuse", "erase" })
			assertTrue(kind, LogsTest.of(kind).isEmpty());
	}

	/** The application begins its field again while a search of the keyboard is open: the keys still write in the search. */
	@Test
	public void aSearchThatOutlivesTheField() throws Exception {
		detailed();
		k.aside(new PageInput(new View(k), () -> {}));
		int told = LogsTest.of("session").size();
		k.onStartInputView(k.i, true);
		tap(Board.CHAR, "KeyF");
		assertEquals(told, LogsTest.of("session").size());
		assertTrue(LogsTest.of("write").isEmpty());
	}

	/** The name of a contact is only counted, typed from the bar or offered by it. */
	@Test
	public void theNamesOfTheContacts() throws Exception {
		detailed();
		Field named = Clavier.class.getDeclaredField("named");
		named.setAccessible(true);
		((Names.Reader) named.get(k)).names().add("Zorglub");
		chars("zorgl");
		Tip name = null;
		for (Tip x : v.tips) if ("Zorglub".equals(x.said)) name = x;
		assertNotNull("the bar offers it", name);
		for (JSONObject o : LogsTest.of("offer")) assertFalse("" + o, ("" + o).contains("orglub"));
		k.takes(name);
		assertEquals("other", last("write", "by"));
		for (JSONObject o : LogsTest.of("write")) assertFalse("" + o, ("" + o).contains("orglub"));
	}

	/** A word that the next one changes is told, and not the one that made it change. */
	@Test
	public void onlyTheWordThatChangesIsAMend() throws Exception {
		detailed();
		chars("les voitures son grandes ");
		eq("les voitures sont grandes ");
		List<JSONObject> l = LogsTest.of("mend");
		assertEquals("" + l, 1, l.size());
		assertEquals("son sont", l.get(0).getString("typed") + " " + l.get(0).getString("good"));
	}

	@Test
	public void theHeaderKeepsOnlyWhatThePagesDeclare() throws Exception {
		LogsTest.open(Reglages.MENU);
		Store.prefs(app())
			.edit()
			.putString("look", "secret")
			.putString("keyShape", "secret")
			.putString("caps", "secret")
			.commit();
		Map<String, Object> all = LogHeader.changed(Store.prefs(app()));
		assertFalse("" + all, all.containsValue("secret"));
	}

	// ----- The frames -----

	private static FrameMetrics frame(boolean first, long ns) throws Exception {
		FrameMetrics m = Shadow.newInstanceOf(FrameMetrics.class);
		Field all = FrameMetrics.class.getDeclaredField("mTimingData");
		all.setAccessible(true);
		long[] times = new long[64];
		// The first number holds the flags, and a duration runs from the vertical sync to the end of the frame.
		times[0] = first ? 1 : 0;
		java.util.Arrays.fill(times, 3, times.length, ns);
		all.set(m, times);
		return m;
	}

	@Test
	public void theFramesOfTheKeyboardAreCounted() throws Exception {
		detailed();
		Window w = k.getWindow().getWindow();
		Frames frames = new Frames();
		long slow = 50_000_000;
		frames.onFrameMetricsAvailable(w, frame(false, slow), 0);
		frames.follows(w);
		frames.follows(w);
		frames.onFrameMetricsAvailable(w, frame(true, slow), 0);
		frames.onFrameMetricsAvailable(w, frame(false, slow), 0);
		frames.onFrameMetricsAvailable(w, frame(false, 1000), 0);
		frames.leaves(w);
		frames.leaves(w);
		frames.follows(w);
		frames.leaves(w);
		List<JSONObject> l = LogsTest.of("frames");
		assertEquals(1, l.size());
		assertEquals("2 1", l.get(0).getInt("n") + " " + l.get(0).getInt("slow"));
		LogsTest.detail(false);
		frames.follows(w);
		frames.onFrameMetricsAvailable(w, frame(false, slow), 0);
		assertEquals("none while they are off", 1, LogsTest.of("frames").size());
	}

	// ----- The process -----

	/** Android opens the application without its own class to make a backup: there is no log then. */
	@Test
	public void aProcessWithoutALogStillSpeaksToThePhone() throws Exception {
		Field now = Logger.class.getDeclaredField("now");
		now.setAccessible(true);
		Object was = now.get(null);
		now.set(null, null);
		try {
			Logger.error("test", "before the log");
		} finally {
			now.set(null, was);
		}
		assertTrue(LogsTest.said("before the log"));
	}

	private static ApplicationExitInfo stuck(InputStream stacks, long at) {
		return ShadowActivityManager.ApplicationExitInfoBuilder.newBuilder()
			.setReason(ApplicationExitInfo.REASON_ANR)
			.setTimestamp(at)
			.setTraceInputStream(stacks)
			.build();
	}

	@Test
	public void theStacksOfAProcessThatDidNotAnswer() throws Exception {
		ShadowActivityManager m = Shadows.shadowOf((ActivityManager) app().getSystemService(Context.ACTIVITY_SERVICE));
		String stacks = "\"main\" prio=5\n  at keyboard.Clips.load(Clips.java:9)\n";
		m.addApplicationExitInfo(stuck(new ByteArrayInputStream(stacks.getBytes(StandardCharsets.UTF_8)), 1000));
		m.addApplicationExitInfo(
			stuck(
				new InputStream() {
					@Override
					public int read() throws IOException {
						throw new IOException("gone");
					}
				},
				2000
			)
		);
		Starts.tell(app(), app().getSharedPreferences("starts", 0));
		LogsTest.holds("at keyboard.Clips.load(Clips.java:9)");
		LogsTest.holds("The stacks of the process that did not answer cannot be read.");
	}

	@Test
	public void aLongChainOfCausesIsCut() {
		String told = Crash.told(new Error(new IllegalStateException(new RuntimeException())), 2);
		assertTrue(told, told.contains("IllegalStateException") && !told.contains("RuntimeException"));
	}

	/** The keys leave the screen again and again; how long they took to come is told once. */
	@Test
	public void theOpeningIsToldOnce() throws Exception {
		detailed();
		k.onWindowHidden();
		int told = LogsTest.of("phase").size();
		k.onWindowHidden();
		assertEquals(told, LogsTest.of("phase").size());
	}

	// ----- The files -----

	@Test
	public void theOldFilesGoAndOneThatStaysIsAnError() throws Exception {
		File folder = new File(app().getCacheDir(), "turned");
		LogFiles files = new LogFiles(folder);
		LocalDate day = LocalDate.of(2026, 1, 1);
		for (LogFiles.Kind kind : LogFiles.Kind.values()) files.add(kind, day, "a line\n");
		assertEquals(2, folder.list().length);
		files.tidy(day.plusDays(Shared.Tuning.LOGS_DAYS));
		assertEquals(2, folder.list().length);
		files.tidy(day.plusDays(Shared.Tuning.LOGS_DAYS + 1));
		assertEquals(0, folder.list().length);
		VaultTest.stuck(new File(folder, LogFiles.Part.named(LogFiles.Kind.PLAIN, day, 0)));
		try {
			files.tidy(day.plusYears(1));
			fail("a file that stays");
		} catch (IOException e) {
			assertTrue(e.getMessage(), e.getMessage().endsWith(" not deleted"));
		}
	}

	/** Erasing the logs takes the copies given before, and nothing else that is kept beside them. */
	@Test
	public void onlyTheCopiesOfTheLogsAreErased() throws Exception {
		File beside = new File(app().getCacheDir(), "picture.png");
		Files.write(beside.toPath(), new byte[] { 0 });
		Reglages a = LogsTest.open(Reglages.LOGS);
		View page = a.findViewById(android.R.id.content);
		Shadows.shadowOf(RuntimeEnvironment.getApplication()).checkActivities(true);
		LogsTest.find(page, Shared.Texts.LOGS_SEND).performClick();
		LogsTest.waited();
		assertTrue(LogsTest.said("No application takes the logs"));
		LogsTest.find(page, Shared.Texts.LOGS_FORGET).performClick();
		LogsTest.waited();
		assertArrayEquals(
			new String[] { "picture.png" },
			app()
				.getCacheDir()
				.list((folder, name) -> !new File(folder, name).isDirectory())
		);
	}
}
