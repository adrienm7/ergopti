package keyboard;

import android.app.ActivityManager;
import android.app.ApplicationExitInfo;
import android.content.Context;
import android.content.Intent;
import android.net.Uri;
import android.os.ParcelFileDescriptor;
import android.os.SystemClock;
import android.text.InputType;
import android.util.JsonWriter;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewGroup;
import android.view.inputmethod.EditorInfo;
import android.widget.TextView;
import java.io.BufferedReader;
import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.io.StringReader;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.time.LocalDate;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.concurrent.TimeUnit;
import java.util.zip.GZIPInputStream;
import org.json.JSONArray;
import org.json.JSONObject;
import org.junit.After;
import org.junit.Assert;
import org.junit.Test;
import org.robolectric.Robolectric;
import org.robolectric.RuntimeEnvironment;
import org.robolectric.Shadows;
import org.robolectric.annotation.Config;
import org.robolectric.shadows.ShadowActivityManager;
import org.robolectric.shadows.ShadowLog;
import org.robolectric.shadows.ShadowLooper;

/** The logs: the plain one that never holds what was typed, the detailed one, and how they leave the phone. */
@Config(qualifiers = "w390dp-h860dp-night-480dpi")
public class LogsTest extends Bench {

	private static final int TEXT =
		InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_CAP_SENTENCES | InputType.TYPE_TEXT_FLAG_MULTI_LINE;

	private static Context app() {
		return RuntimeEnvironment.getApplication();
	}

	private static JSONObject json(Path f) throws Exception {
		return new JSONObject(new String(Files.readAllBytes(f), StandardCharsets.UTF_8));
	}

	private static JSONObject shared() throws Exception {
		return json(
			Paths.get(System.getProperty("ergopti.packages"), "features/touch-keyboard/tests/common/unit/log_vectors.json")
		);
	}

	private static Path logger(String file) {
		return Paths.get(System.getProperty("ergopti.corpus")).resolveSibling(file);
	}

	/** The detailed logs of a keyboard that is open, in a field for sentences. */
	private void detailed() throws Exception {
		start(1170);
		ready();
		detail(true);
		field(TEXT);
	}

	private static void detail(boolean on) {
		Store.prefs(app()).edit().putBoolean(Logger.DETAILED, on).commit();
		ShadowLooper.idleMainLooper();
	}

	/** Every line written until now, as a phone would send it, without the header. */
	private static List<JSONObject> lines() throws Exception {
		ByteArrayOutputStream b = new ByteArrayOutputStream();
		Logger.now().export(b);
		return read(b.toByteArray());
	}

	private static List<JSONObject> read(byte[] gzip) throws Exception {
		List<JSONObject> l = new ArrayList<JSONObject>();
		BufferedReader r = new BufferedReader(
			new InputStreamReader(new GZIPInputStream(new ByteArrayInputStream(gzip)), StandardCharsets.UTF_8)
		);
		for (String s; (s = r.readLine()) != null; ) l.add(new JSONObject(s));
		return l;
	}

	private static List<JSONObject> of(String kind) throws Exception {
		List<JSONObject> l = new ArrayList<JSONObject>();
		for (JSONObject o : lines()) if (o.getString("k").equals(kind)) l.add(o);
		return l;
	}

	/** The plain log as one text. */
	private static String plain() throws Exception {
		StringBuilder b = new StringBuilder();
		for (JSONObject o : of("log")) b.append(o.getString("line")).append('\n');
		return b.toString();
	}

	private static void holds(String text) throws Exception {
		Assert.assertTrue(plain(), plain().contains(text));
	}

	@After
	public void off() {
		detail(false);
	}

	// ----- The shared cases -----

	private static List<LogFiles.Part> parts(JSONArray files) throws Exception {
		List<LogFiles.Part> l = new ArrayList<LogFiles.Part>();
		for (int i = 0; i < files.length(); i++) l.add(
			new LogFiles.Part(files.getJSONArray(i).getString(0), files.getJSONArray(i).getLong(1))
		);
		return l;
	}

	private static LogFiles.Kind kind(JSONObject one) throws Exception {
		for (LogFiles.Kind k : LogFiles.Kind.values()) if (k.name.equals(one.getString("kind"))) return k;
		throw new AssertionError(one.getString("kind"));
	}

	@Test
	public void theFilesThatStayAreThoseOfTheSharedCases() throws Exception {
		JSONObject files = shared().getJSONObject("files");
		JSONArray next = files.getJSONArray("next"),
			gone = files.getJSONArray("gone");
		Assert.assertTrue(next.length() > 3 && gone.length() > 3);
		for (int i = 0; i < next.length(); i++) {
			JSONObject o = next.getJSONObject(i);
			Assert.assertEquals(
				o.getString("id"),
				o.getString("name"),
				LogFiles.next(parts(o.getJSONArray("files")), kind(o), LocalDate.parse(o.getString("day")), o.getLong("more"))
			);
		}
		for (int i = 0; i < gone.length(); i++) {
			JSONObject o = gone.getJSONObject(i);
			List<LogFiles.Part> all = parts(o.getJSONArray("files"));
			JSONArray left = new JSONArray();
			for (LogFiles.Part p : LogFiles.gone(all, kind(o), LocalDate.parse(o.getString("today"))))
				left.put(all.indexOf(p));
			Assert.assertEquals(o.getString("id"), o.getJSONArray("gone").toString(), left.toString());
		}
	}

	@Test
	public void eachCharacterHasItsWordAsInTheSharedCases() throws Exception {
		JSONArray all = shared().getJSONObject("words").getJSONArray("cases");
		Assert.assertTrue(all.length() > 5);
		for (int i = 0; i < all.length(); i++) {
			WordIds words = new WordIds();
			JSONArray steps = all.getJSONObject(i).getJSONArray("steps");
			for (int s = 0; s < steps.length(); s++) {
				JSONArray step = steps.getJSONArray(s);
				String at = all.getJSONObject(i).getString("id") + ", step " + s;
				if (step.getString(0).equals("forget")) words.forget();
				else if (step.getString(0).equals("erase")) Assert.assertEquals(at, step.getInt(1), words.erase());
				else Assert.assertEquals(at, step.getInt(3), words.write(step.getInt(1), step.getString(2)));
			}
		}
		// It holds the text near the cursor alone.
		WordIds words = new WordIds();
		for (int i = 0; i < Shared.Tuning.LOGS_WORD_CHARS; i++) words.write(0, "a ");
		for (int i = 0; i < Shared.Tuning.LOGS_WORD_CHARS; i++) Assert.assertTrue(words.erase() > 1);
		Assert.assertEquals(0, words.erase());
	}

	private static EditorInfo info(int type, int options) {
		EditorInfo a = new EditorInfo();
		a.inputType = InputType.TYPE_CLASS_TEXT | type;
		a.imeOptions = options;
		return a;
	}

	@Test
	public void aFieldSaysWhatItTakesAndWhatEnterDoes() throws Exception {
		int[] types = {
				0,
				InputType.TYPE_TEXT_VARIATION_SHORT_MESSAGE,
				InputType.TYPE_TEXT_VARIATION_LONG_MESSAGE,
				InputType.TYPE_TEXT_VARIATION_EMAIL_SUBJECT,
				InputType.TYPE_TEXT_VARIATION_WEB_EDIT_TEXT,
				InputType.TYPE_TEXT_VARIATION_FILTER,
				InputType.TYPE_TEXT_VARIATION_PERSON_NAME,
				InputType.TYPE_TEXT_VARIATION_POSTAL_ADDRESS,
			},
			options = {
				EditorInfo.IME_ACTION_NONE,
				EditorInfo.IME_ACTION_SEARCH,
				EditorInfo.IME_ACTION_SEND,
				EditorInfo.IME_ACTION_GO,
				EditorInfo.IME_ACTION_NEXT,
				EditorInfo.IME_ACTION_PREVIOUS,
				EditorInfo.IME_ACTION_DONE,
			};
		StringBuilder told = new StringBuilder();
		for (int type : types) told.append(LogLine.id(Trace.Kind.of(info(type, 0)))).append(' ');
		for (int option : options) told.append(LogLine.id(Trace.Ends.of(info(0, option)))).append(' ');
		told.append(LogLine.id(Trace.Kind.of(info(0, EditorInfo.IME_ACTION_SEARCH))));
		Assert.assertEquals(
			"text message message subject web filter person person line search send open next previous done search",
			told.toString()
		);
		detailed();
		Trace.now.field(true, info(InputType.TYPE_TEXT_VARIATION_SHORT_MESSAGE, EditorInfo.IME_ACTION_SEND));
		List<JSONObject> all = of("session");
		JSONObject last = all.get(all.size() - 1);
		Assert.assertEquals("message send", last.getString("field") + " " + last.getString("enter"));
		Trace.now.field(true, info(InputType.TYPE_TEXT_VARIATION_PERSON_NAME, 0));
		Trace.now.erases();
		Assert.assertEquals("the name of somebody", all.size(), of("session").size());
		Assert.assertTrue(of("erase").isEmpty());
	}

	/** What is typed again in the place of a letter tells that it is the same word. */
	@Test
	public void aLetterTypedAgainHasTheWordOfTheFirst() throws Exception {
		detailed();
		v.shift = 0;
		chars("ab");
		k.back();
		chars("c");
		List<JSONObject> writes = of("write");
		int word = of("erase").get(0).getInt("word");
		Assert.assertTrue(word > 0);
		for (JSONObject o : writes) Assert.assertEquals("" + o, word, o.getInt("word"));
	}

	@Test
	public void theFieldsThatAreKeptAreThoseOfTheSharedCases() throws Exception {
		JSONArray all = shared().getJSONObject("fields").getJSONArray("cases");
		Assert.assertTrue(all.length() > 5);
		for (int i = 0; i < all.length(); i++) {
			JSONObject o = all.getJSONObject(i);
			Assert.assertEquals(
				o.getString("id"),
				o.getBoolean("kept"),
				Trace.takes(
					o.getBoolean("learns"),
					o.getBoolean("secret"),
					o.getBoolean("plain"),
					o.getBoolean("numbers"),
					o.getBoolean("ours")
				)
			);
		}
	}

	private static Trace.Touch touch(JSONObject o) throws Exception {
		Trace.Touch t = new Trace.Touch(o.getInt("n"), o.getLong("ms"));
		t.up = o.getLong("up");
		t.late = o.getLong("late");
		t.board = o.getInt("board");
		t.key = o.getString("key");
		t.level = o.getInt("level");
		for (Trace.Did d : Trace.Did.values()) if (d.id().equals(o.getString("did"))) t.did = d;
		t.text = o.getJSONArray("ns").getLong(0);
		t.offers = o.getJSONArray("ns").getLong(1);
		JSONArray path = o.getJSONArray("path"),
			may = o.getJSONArray("chances");
		for (int i = 0; i < path.length(); i++) {
			JSONArray p = path.getJSONArray(i);
			t.went(
				t.down + p.getLong(0),
				(float) p.getDouble(1),
				(float) p.getDouble(2),
				(float) p.getDouble(3),
				(float) p.getDouble(4)
			);
		}
		for (int i = 0; i < may.length(); i++) t.may(may.getJSONArray(i).getString(0), may.getJSONArray(i).getDouble(1));
		return t;
	}

	private static Object[] array(JSONArray a) throws Exception {
		Object[] l = new Object[Math.max(3, a.length())];
		for (int i = 0; i < a.length(); i++) l[i] = a.isNull(i) ? null : a.get(i);
		return l;
	}

	private static List<Object[]> arrays(JSONArray a) throws Exception {
		List<Object[]> l = new ArrayList<Object[]>();
		for (int i = 0; i < a.length(); i++) l.add(array(a.getJSONArray(i)));
		return l;
	}

	private static void fields(String kind, JSONObject o, JsonWriter j) throws Exception {
		if (kind.equals("touch")) Trace.touch(j, touch(o));
		else if (kind.equals("offer")) Trace.offer(j, arrays(o.getJSONArray("tips")));
		else if (kind.equals("write")) Trace.write(
			j,
			Trace.By.valueOf(o.getString("by").toUpperCase(java.util.Locale.ROOT)),
			o.getInt("gone"),
			o.getString("text")
		);
		else {
			JSONArray f = o.getJSONArray("frame");
			float[] frame = new float[f.length()];
			for (int i = 0; i < frame.length; i++) frame[i] = (float) f.getDouble(i);
			Trace.board(j, o.getInt("board"), o.getString("id"), frame, arrays(o.getJSONArray("keys")));
		}
	}

	/** Two values say the same, whatever the order of their fields. */
	private static void same(String where, Object a, Object b) throws Exception {
		if (a instanceof JSONObject) {
			JSONObject x = (JSONObject) a,
				y = (JSONObject) b;
			Assert.assertEquals(where + " " + b, x.length(), y.length());
			for (java.util.Iterator<String> k = x.keys(); k.hasNext(); ) {
				String name = k.next();
				same(where + " " + name, x.get(name), y.get(name));
			}
		} else if (a instanceof JSONArray) {
			Assert.assertEquals(where + " " + b, ((JSONArray) a).length(), ((JSONArray) b).length());
			for (int i = 0; i < ((JSONArray) a).length(); i++) same(
				where + " " + i,
				((JSONArray) a).get(i),
				((JSONArray) b).get(i)
			);
		} else if (a instanceof Number) Assert.assertEquals(
			where,
			((Number) a).doubleValue(),
			((Number) b).doubleValue(),
			0
		);
		else Assert.assertEquals(where, a, b);
	}

	@Test
	public void theLinesAreThoseOfTheSharedCases() throws Exception {
		JSONObject all = shared().getJSONObject("lines");
		int replayed = 0;
		for (final String kind : new String[] { "touch", "board", "write", "offer" }) {
			JSONArray cases = all.getJSONArray(kind);
			for (int i = 0; i < cases.length(); i++, replayed++) {
				final JSONObject o = cases.getJSONObject(i);
				String line = new LogLine(kind) {
					void fields(JsonWriter j) throws java.io.IOException {
						try {
							LogsTest.fields(kind, o.getJSONObject("given"), j);
						} catch (java.io.IOException e) {
							throw e;
						} catch (Exception e) {
							throw new AssertionError(e);
						}
					}
				}.toString();
				Assert.assertTrue(line, line.endsWith("}\n") && line.indexOf('\n') == line.length() - 1);
				same(o.getString("id"), o.getJSONObject("line").put("k", kind), new JSONObject(line));
			}
		}
		Assert.assertTrue("" + replayed, replayed > 8);
	}

	/** The words, the levels and the lines kept back are those of the logger of the computers. */
	@Test
	public void aLineIsThatOfTheComputers() throws Exception {
		JSONArray all = json(logger("../core/logger/data/test_vectors.json").normalize()).getJSONArray("vectors");
		int replayed = 0;
		for (int i = 0; i < all.length(); i++) {
			JSONObject o = all.getJSONObject(i);
			// The keyboard puts its own words together: it has no format to fill.
			if (o.getJSONArray("args").length() > 0 || !o.has("message")) continue;
			String[] line = new Logger.Repeats().lines(
				Logger.Variant.valueOf(o.getString("variant").toUpperCase(java.util.Locale.ROOT)),
				o.getString("module"),
				o.getString("message"),
				0
			);
			Assert.assertEquals(o.getString("id"), o.getString("expected"), "TIMESTAMP " + line[0]);
			replayed++;
		}
		Assert.assertTrue("" + replayed, replayed > 8);
		JSONObject same = json(logger("corpus/logger/behaviour_vectors.json")).getJSONObject("dedup");
		JSONArray cases = same.getJSONArray("cases");
		Assert.assertEquals(same.getLong("window_seconds") * 1000, Shared.Tuning.LOGS_SAME_MS);
		for (int i = 0; i < cases.length(); i++) {
			JSONObject o = cases.getJSONObject(i);
			String id = o.getString("id");
			Logger.Repeats r = new Logger.Repeats();
			Logger.Variant v = Logger.Variant.valueOf(o.optString("variant", "info").toUpperCase(java.util.Locale.ROOT));
			List<String> written = new ArrayList<String>();
			JSONArray emit = o.getJSONArray("emit");
			for (int e = 0; e < emit.length(); e++) written.addAll(Arrays.asList(r.lines(v, "m", emit.getString(e), e)));
			if (o.has("expect_delivered")) Assert.assertEquals(id, o.getInt("expect_delivered"), written.size());
			if (o.has("expect_ring_entries")) Assert.assertEquals(id, o.getInt("expect_ring_entries"), written.size());
			if (o.has("expect_summary_count")) Assert.assertEquals(
				id,
				"[INFO] [logger] ↑ " + o.getInt("expect_summary_count") + " identical lines suppressed",
				written.get(1)
			);
			if (o.has("expect_suppressed")) {
				int held = o.getInt("expect_suppressed");
				String told = r.ends();
				Assert.assertEquals(id, held > 0, told != null);
				if (held > 0) Assert.assertTrue(told, told.contains("↑ " + held + " identical line"));
			}
			if (o.has("then_emit")) {
				String[] after = r.lines(Logger.Variant.INFO, "m", o.getJSONArray("then_emit").getString(0), emit.length());
				Assert.assertEquals("[ERROR] [logger] ↑ 1 identical line suppressed", after[0]);
				Assert.assertEquals("[INFO] [m] b", after[1]);
			}
		}
		// Once the moment has passed, the same line says that it goes on.
		Logger.Repeats r = new Logger.Repeats();
		r.lines(Logger.Variant.INFO, "m", "a", 0);
		Assert.assertEquals(0, r.lines(Logger.Variant.INFO, "m", "a", Shared.Tuning.LOGS_SAME_MS - 1).length);
		Assert.assertEquals(2, r.lines(Logger.Variant.INFO, "m", "a", Shared.Tuning.LOGS_SAME_MS).length);
	}

	// ----- The plain log -----

	@Test
	public void theLifeOfTheKeyboardIsAlwaysWritten() throws Exception {
		start(1170);
		k.onWindowHidden();
		k.onDestroy();
		String all = plain();
		int from = all.indexOf("[START] [keyboard] Creating the keyboard…"),
			to = all.indexOf("[SUCCESS] [keyboard] Keyboard created.");
		Assert.assertTrue(all, from > 0 && to > from);
		holds("[INFO] [process] Process started, version " + Starts.version(app()));
		holds("[INFO] [keyboard] Keyboard closed by Android.");
		for (String line : all.trim().split("\n"))
			Assert.assertTrue(
				line,
				line.matches("\\d{4}-\\d\\d-\\d\\d \\d\\d:\\d\\d:\\d\\d:\\d{3} \\[[A-Z]+] \\[[a-z]+] .+")
			);
	}

	@Test
	public void nothingTypedIsEverInThePlainLog() throws Exception {
		start(1170);
		ready();
		field(TEXT);
		chars("maisno abricot ");
		k.back();
		k.onFinishInputView(true);
		for (JSONObject o : lines()) Assert.assertFalse("" + o, ("" + o).contains("abri") || ("" + o).contains("mais"));
		Assert.assertEquals(0, Logger.now().files.size(LogFiles.Kind.DETAILED));
	}

	@Test
	public void anErrorKeepsItsPlaceAndLosesItsWords() throws Exception {
		Logger.warn(
			"test",
			"a file",
			new IllegalStateException("the user typed azerty", new java.io.IOException("in qwerty"))
		);
		Logger.warn("test", "another file: ", "azerty.txt");
		Logger.error("test", "a third one");
		holds("[WARNING] [test] a file: java.lang.IllegalStateException at keyboard.LogsTest.anErrorKeepsItsPlace");
		holds(" by java.io.IOException at keyboard.LogsTest.");
		holds("[WARNING] [test] another file: \n");
		Assert.assertFalse(plain(), plain().contains("erty"));
		// Whoever has the phone in hand and a cable reads all of it.
		StringBuilder phone = new StringBuilder();
		for (ShadowLog.LogItem i : ShadowLog.getLogsForTag("Clavier")) phone.append(i.type).append(i.msg).append('\n');
		Assert.assertTrue(
			phone.toString(),
			phone.toString().contains("5a file\njava.lang.IllegalStateException: the user typed")
		);
		Assert.assertTrue(phone.toString(), phone.toString().contains("5another file: azerty.txt\n"));
	}

	@Test
	public void theLeastLevelIsForTheDetailedLogs() throws Exception {
		Logger.debug("test", "unheard");
		detail(true);
		Logger.debug("test", "heard");
		String all = plain();
		Assert.assertTrue(all, all.contains("[DEBUG] [test] heard") && !all.contains("unheard"));
	}

	@Test
	public void aCrashIsWrittenAndAndroidStillKnowsOfIt() throws Exception {
		Thread.UncaughtExceptionHandler watch = Thread.getDefaultUncaughtExceptionHandler();
		Assert.assertTrue("" + watch, watch instanceof Crash);
		final List<Throwable> told = new ArrayList<Throwable>();
		java.lang.reflect.Field then = Crash.class.getDeclaredField("then");
		java.lang.reflect.Constructor<Crash> make = Crash.class.getDeclaredConstructor(then.getType());
		make.setAccessible(true);
		detail(true);
		Trace.now.erases();
		RuntimeException e = new RuntimeException("azerty");
		make
			.newInstance((Thread.UncaughtExceptionHandler) (t, x) -> told.add(x))
			.uncaughtException(Thread.currentThread(), e);
		Assert.assertEquals(Arrays.asList((Throwable) e), told);
		// Alone in its process, without another handler, it still writes.
		make.newInstance((Object) null).uncaughtException(Thread.currentThread(), new Error());
		String all = plain();
		Assert.assertTrue(all, all.contains("[ERROR] [crash] The keyboard stopped on the thread « "));
		Assert.assertTrue(all, all.contains("»: java.lang.RuntimeException at keyboard.LogsTest.aCrashIsWritten"));
		Assert.assertTrue(all, all.contains("»: java.lang.Error at ") && !all.contains("azerty"));
		Crash.watch();
		Assert.assertSame("watched once", watch, Thread.getDefaultUncaughtExceptionHandler());
	}

	private static void told(android.content.SharedPreferences kept) {
		Starts.tell(app(), kept);
	}

	@Test
	public void theEndsOfTheOtherProcessesAreToldOnce() throws Exception {
		android.content.SharedPreferences kept = app().getSharedPreferences("starts", 0);
		ShadowActivityManager m = Shadows.shadowOf((ActivityManager) app().getSystemService(Context.ACTIVITY_SERVICE));
		int[] all = {
			ApplicationExitInfo.REASON_EXIT_SELF,
			ApplicationExitInfo.REASON_SIGNALED,
			ApplicationExitInfo.REASON_LOW_MEMORY,
			ApplicationExitInfo.REASON_INITIALIZATION_FAILURE,
			ApplicationExitInfo.REASON_PERMISSION_CHANGE,
			ApplicationExitInfo.REASON_CRASH_NATIVE,
			ApplicationExitInfo.REASON_USER_REQUESTED,
		};
		for (int i = 0; i < all.length; i++) m.addApplicationExitInfo(end(all[i], 1000 + i));
		told(kept);
		String said = plain();
		Assert.assertTrue(said, said.contains("[ERROR] [process] Process ended: "));
		Assert.assertTrue(said, said.contains(", status 3, importance 100, 0 kB."));
		Assert.assertTrue(said, said.contains(" CRASH_NATIVE on ") && said.contains(" LOW_MEMORY on "));
		int[] later = {
			ApplicationExitInfo.REASON_CRASH,
			ApplicationExitInfo.REASON_ANR,
			ApplicationExitInfo.REASON_EXCESSIVE_RESOURCE_USAGE,
			ApplicationExitInfo.REASON_OTHER,
		};
		for (int i = 0; i < later.length; i++) m.addApplicationExitInfo(end(later[i], 2000 + i));
		told(kept);
		said = plain();
		Assert.assertEquals(said, 2, said.split("EXIT_SELF", -1).length);
		Assert.assertTrue(said, said.contains(" CRASH on ") && said.contains(" ANR on "));
		Assert.assertTrue(said, said.contains(" EXCESSIVE_RESOURCE_USAGE on ") && said.contains(" reason 13 on "));
	}

	private static ApplicationExitInfo end(int reason, long at) {
		return ShadowActivityManager.ApplicationExitInfoBuilder.newBuilder()
			.setReason(reason)
			.setTimestamp(at)
			.setStatus(3)
			.setImportance(100)
			.build();
	}

	@Test
	public void onlyTheMainThreadIsKeptOfAKeyboardThatDidNotAnswer() throws Exception {
		String stacks =
			"\"Signal Catcher\" daemon\n  at a.b(C.java:1)\n\n\"main\" prio=5\n  | state=S\n  at keyboard.Clips.load(Clips.java:9)\n" +
			"  - waiting\n  at keyboard.App.go(App.java:2)\n\n\"other\"\n  at d.e(F.java:3)\n";
		Assert.assertEquals(
			" at keyboard.Clips.load(Clips.java:9) < at keyboard.App.go(App.java:2)",
			Starts.stack(new BufferedReader(new StringReader(stacks)))
		);
		StringBuilder deep = new StringBuilder("\"main\"\n");
		for (int i = 0; i < 100; i++) deep.append("at x\n");
		Assert.assertEquals(
			Shared.Tuning.LOGS_FRAMES,
			Starts.stack(new BufferedReader(new StringReader(deep.toString()))).split("<").length
		);
	}

	@Test
	public void anUpdateIsToldOnce() throws Exception {
		android.content.SharedPreferences kept = app().getSharedPreferences("starts", 0);
		kept.edit().putString("version", "0.1 (1)").commit();
		told(kept);
		told(kept);
		Assert.assertEquals(plain(), 2, plain().split("Updated from 0.1 \\(1\\) to ", -1).length);
	}

	@Test
	@Config(sdk = 26)
	public void anOldAndroidTellsOfNoEnd() throws Exception {
		Logger.now().flush();
		holds("Process started");
	}

	@Test
	public void aProcessHasOneLog() {
		try {
			Logger.starts(RuntimeEnvironment.getApplication());
			Assert.fail("a second log");
		} catch (IllegalStateException e) {
			Assert.assertTrue(e.getMessage(), e.getMessage().contains("already"));
		}
	}

	// ----- The detailed logs -----

	private static String written(List<JSONObject> writes) throws Exception {
		StringBuilder b = new StringBuilder();
		for (JSONObject o : writes) {
			b.setLength(Math.max(0, b.length() - o.getInt("gone")));
			b.append(o.optString("text"));
		}
		return b.toString();
	}

	@Test
	public void eachTouchTellsWhereItFellAndWhatItWrote() throws Exception {
		detailed();
		Store.prefs(k).edit().putString(Clavier.CORRECT, "off").commit();
		field(TEXT);
		v.shift = 0;
		chars("abri");
		List<JSONObject> touches = of("touch"),
			writes = of("write"),
			boards = of("board");
		Assert.assertEquals(4, touches.size());
		Assert.assertEquals("abri", written(writes));
		Assert.assertEquals(1, boards.size());
		JSONObject board = boards.get(0);
		Assert.assertTrue("" + board, board.getString("id").startsWith("ergopti/"));
		JSONArray keys = board.getJSONArray("keys"),
			frame = board.getJSONArray("frame");
		Assert.assertEquals(1170, frame.getInt(0));
		for (int i = 0; i < 4; i++) {
			JSONObject t = touches.get(i);
			Assert.assertEquals(t.getInt("n"), writes.get(i).getInt("touch"));
			Assert.assertEquals("key", t.getString("did"));
			Assert.assertEquals(t.getString("key"), t.getJSONArray("near").getJSONArray(0).getString(0));
			Assert.assertTrue("" + t, t.getJSONArray("us").getLong(0) > 0);
			JSONArray at = t.getJSONArray("path").getJSONArray(0);
			boolean found = false;
			for (int j = 0; j < keys.length(); j++) {
				JSONArray q = keys.getJSONArray(j);
				if (!q.getString(0).equals(t.getString("key"))) continue;
				found = true;
				Assert.assertEquals("abri".substring(i, i + 1), q.getString(1));
				double x = frame.getDouble(2) + (q.getDouble(2) + q.getDouble(4) / 2) * frame.getDouble(4),
					y = frame.getDouble(3) + (q.getDouble(3) + q.getDouble(5) / 2) * frame.getDouble(5);
				Assert.assertEquals(x, at.getDouble(1), 1);
				Assert.assertEquals(y, at.getDouble(2), 1);
			}
			Assert.assertTrue("" + t, found);
		}
		List<JSONObject> offers = of("offer");
		Assert.assertFalse(offers.isEmpty());
		JSONArray last = offers.get(offers.size() - 1).getJSONArray("tips");
		List<String> bar = new ArrayList<String>(),
			told = new ArrayList<String>();
		for (Tip t : v.tips) if (t.kind != null) bar.add(t.said);
		boolean scored = false;
		for (int i = 0; i < last.length(); i++) {
			told.add(last.getJSONArray(i).getString(1));
			scored |= last.getJSONArray(i).length() == 3;
		}
		Assert.assertEquals(bar, told);
		Assert.assertTrue("" + last, scored && !bar.isEmpty());
	}

	@Test
	public void aMoveKeepsEveryPlaceAndASlideSaysSo() throws Exception {
		detailed();
		float[] p = at(0, "KeyF");
		long t = SystemClock.uptimeMillis();
		MotionEvent down = MotionEvent.obtain(t, t, 0, p[0], p[1], 0);
		v.dispatchTouchEvent(down);
		MotionEvent moves = MotionEvent.obtain(t, t + 8, 2, p[0] + 1, p[1], 0);
		moves.addBatch(t + 16, p[0] + 2, p[1] + 3, .5f, .2f, 0);
		v.dispatchTouchEvent(moves);
		v.dispatchTouchEvent(MotionEvent.obtain(t, t + 24, 1, p[0] + 2, p[1] + 3, 0));
		JSONObject one = of("touch").get(0);
		Assert.assertEquals("" + one, 4, one.getJSONArray("path").length());
		Assert.assertEquals(24, one.getInt("up"));
		Assert.assertEquals(.5, one.getJSONArray("path").getJSONArray(2).getDouble(3), 0);
	}

	@Test
	public void aCorrectionAndItsRefusalAreBothTold() throws Exception {
		detailed();
		v.shift = 0;
		chars("maisno ");
		eq("maison ");
		tap(Board.BACK, null);
		eq("maisno ");
		tap(Board.BACK, null);
		JSONObject mend = of("mend").get(0),
			refuse = of("refuse").get(0);
		for (JSONObject o : new JSONObject[] { mend, refuse }) {
			Assert.assertEquals("maisno", o.getString("typed"));
			Assert.assertEquals("maison", o.getString("good"));
		}
		Assert.assertEquals(1, of("erase").size());
		List<JSONObject> w = of("write");
		Assert.assertEquals("correction", w.get(w.size() - 2).getString("by"));
		Assert.assertEquals("undo", w.get(w.size() - 1).getString("by"));
		Assert.assertEquals("maisno ", written(w));
	}

	@Test
	public void aWordOfTheBarIsToldAsSuch() throws Exception {
		detailed();
		v.shift = 0;
		chars("abri");
		for (Tip t : v.tips)
			if ("word".equals(t.kind)) {
				k.takes(t);
				break;
			}
		List<JSONObject> w = of("write");
		Assert.assertEquals("bar", w.get(w.size() - 1).getString("by"));
		Assert.assertEquals(k.f.e.toString(), written(w));
	}

	private Tip tip(String kind, String said) {
		for (Tip t : v.tips) if (kind.equals(t.kind) && said.equals(t.said)) return t;
		throw new AssertionError("no " + kind + " " + said);
	}

	/** Kept as typed before Space changes it, or given back once the cursor returns: both say that the keyboard was wrong. */
	@Test
	public void aWordKeptAsTypedIsARefusal() throws Exception {
		detailed();
		v.shift = 0;
		chars("maisno");
		tip("typed", "maisno").run();
		JSONObject first = of("refuse").get(0);
		Assert.assertEquals("maisno maison", first.getString("typed") + " " + first.getString("good"));
		Assert.assertTrue(of("mend").isEmpty());
		field(TEXT);
		v.shift = 0;
		chars("bnojour ");
		eq("bonjour ");
		k.f.setSelection(3, 3);
		k.onUpdateSelection(0, 0, 3, 3, -1, -1);
		tip("typed", "bnojour").run();
		Assert.assertEquals(2, of("refuse").size());
		eq("bnojour ");
		List<JSONObject> w = of("write");
		JSONObject last = w.get(w.size() - 1);
		Assert.assertEquals(
			"bar 7 bnojour",
			last.getString("by") + " " + last.getInt("gone") + " " + last.getString("text")
		);
	}

	/** A finger that draws a word through the middle of its keys. */
	@Test
	public void aWordDrawnIsToldWithItsWay() throws Exception {
		Store.prefs(app()).edit().putBoolean(Drawn.ON, true).commit();
		detailed();
		v.shift = 0;
		Layout l = (Layout) g("layout");
		float[] a = null;
		for (char letter : "maison".toCharArray())
			for (Board.Key q : ((Board) g("board")).keys) {
				if (q.kind != Board.CHAR || !String.valueOf(letter).equals(l.at(q.code, 0))) continue;
				float[] b = at(0, q.code);
				if (a == null) ev(0, b[0], b[1]);
				else for (int s = 1; s <= 8; s++) ev(2, a[0] + ((b[0] - a[0]) * s) / 8, a[1] + ((b[1] - a[1]) * s) / 8);
				a = b;
			}
		ev(1, a[0], a[1]);
		eq("maison");
		JSONObject touch = of("touch").get(0),
			write = of("write").get(0);
		Assert.assertEquals("drawn", touch.getString("did"));
		Assert.assertTrue("" + touch, touch.getJSONArray("path").length() > 30);
		Assert.assertEquals("slide maison", write.getString("by") + " " + write.getString("text"));
	}

	@Test
	public void aHotstringAndACopyAreOnlyCounted() throws Exception {
		detailed();
		v.shift = 0;
		chars("bjr★");
		eq("bonjour ");
		k.paste("un texte copié");
		String all = "" + lines();
		Assert.assertFalse(all, all.contains("bonjour") || all.contains("copié"));
		List<JSONObject> w = of("write");
		Assert.assertEquals("hotstring", w.get(w.size() - 2).getString("by"));
		Assert.assertEquals(8, w.get(w.size() - 2).getInt("length"));
		Assert.assertEquals("other", w.get(w.size() - 1).getString("by"));
	}

	private void private_(int type) throws Exception {
		field(type);
		v.shift = 0;
		for (int i = 0; i < 3; i++) tap(Board.CHAR, "KeyF");
		k.back();
		Assert.assertTrue("" + lines(), of("touch").isEmpty() && of("write").isEmpty() && of("offer").isEmpty());
		Assert.assertTrue("" + lines(), of("erase").isEmpty() && of("session").size() == 1);
	}

	@Test
	public void aPrivateFieldLeavesNothing() throws Exception {
		detailed();
		private_(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD);
		private_(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD);
		private_(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS);
		private_(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_URI);
		private_(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS);
		k.i.imeOptions |= EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING;
		private_(TEXT);
		k.i.imeOptions = EditorInfo.IME_ACTION_NONE;
		lock(true);
		private_(TEXT);
		lock(false);
		field(InputType.TYPE_CLASS_NUMBER);
		k.value("1");
		Assert.assertTrue("" + lines(), of("write").isEmpty());
	}

	/** A field that is known while the keys are not on the screen yet is no field to keep. */
	@Test
	public void nothingIsKeptBeforeTheFieldIsKnown() throws Exception {
		detailed();
		k.onStartInput(k.i, true);
		k.value("a");
		Assert.assertTrue("" + lines(), of("write").isEmpty());
	}

	@Test
	public void aSearchOfTheKeyboardLeavesNothing() throws Exception {
		detailed();
		k.aside(new PageInput(new View(k), () -> {}));
		tap(Board.CHAR, "KeyF");
		Assert.assertTrue("" + lines(), of("touch").isEmpty() && of("write").isEmpty());
		k.aside(null);
		tap(Board.CHAR, "KeyF");
		Assert.assertEquals(1, of("touch").size());
	}

	@Test
	public void theyEndByThemselves() throws Exception {
		detailed();
		long day = TimeUnit.DAYS.toMillis(1),
			until = Logger.now().until();
		Assert.assertEquals(
			System.currentTimeMillis() + Shared.Tuning.LOGS_DETAILED_DAYS * day,
			until,
			TimeUnit.MINUTES.toMillis(5)
		);
		Assert.assertFalse(Trace.now.over(until - 1));
		android.content.SharedPreferences kept = app().getSharedPreferences("journal", 0);
		// Begun again after its last day, as in a process that starts later.
		detail(false);
		Assert.assertEquals(0, Logger.now().until());
		kept
			.edit()
			.putLong("until", System.currentTimeMillis() - 1)
			.commit();
		detail(true);
		Assert.assertNull(Trace.now);
		Assert.assertFalse(Store.prefs(app()).getBoolean(Logger.DETAILED, true));
		holds("Detailed logs reached their last day.");
		// A date a clock put back left too far away is the usual one again.
		kept
			.edit()
			.putLong("until", System.currentTimeMillis() + 400 * day)
			.commit();
		detail(true);
		Assert.assertEquals(until, Logger.now().until(), TimeUnit.MINUTES.toMillis(5));
	}

	@Test
	public void aFieldAfterTheLastDayTurnsThemOff() throws Exception {
		detailed();
		java.lang.reflect.Field until = Trace.class.getDeclaredField("until");
		until.setAccessible(true);
		until.setLong(Trace.now, 0);
		field(TEXT);
		ShadowLooper.idleMainLooper();
		Assert.assertNull(Trace.now);
		Assert.assertFalse(Store.prefs(app()).getBoolean(Logger.DETAILED, true));
	}

	@Test
	public void theFramesAndTheMemoryAreToldWhenTheKeysLeave() throws Exception {
		detailed();
		k.onWindowShown();
		Trace.now.frame(4000000, false);
		Trace.now.frame(30000000, true);
		k.onWindowHidden();
		JSONObject f = of("frames").get(0);
		Assert.assertEquals(2, f.getInt("n"));
		Assert.assertEquals(1, f.getInt("slow"));
		Assert.assertEquals(17000, f.getInt("mean"));
		Assert.assertEquals(30000, f.getInt("worst"));
		Assert.assertTrue(of("memory").get(0).getLong("java") > 0);
		k.onWindowHidden();
		Assert.assertEquals("nothing drawn since", 1, of("frames").size());
	}

	/** A full batch goes at once, and a palm that was a finger for a moment is told once. */
	@Test
	public void manyTouchesAreWrittenTogether() throws Exception {
		detailed();
		for (int i = 0; i < Shared.Tuning.LOGS_BATCH; i++) Trace.now.erases();
		for (int i = 0; i < 200 && Logger.now().files.size(LogFiles.Kind.DETAILED) == 0; i++) Thread.sleep(20);
		Assert.assertTrue(Logger.now().files.size(LogFiles.Kind.DETAILED) > 0);
	}

	// ----- Leaving the phone -----

	private static View find(View v, String text) {
		if (v instanceof TextView && text.contentEquals(((TextView) v).getText())) return v;
		if (v instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) v).getChildCount(); i++) {
			View found = find(((ViewGroup) v).getChildAt(i), text);
			if (found != null) return found;
		}
		return null;
	}

	/** Lets the thread of the log do what it was asked, then the page. */
	private static void waited() throws Exception {
		final java.util.concurrent.CountDownLatch l = new java.util.concurrent.CountDownLatch(1);
		Logger.now().later(l::countDown);
		Assert.assertTrue(l.await(1, TimeUnit.MINUTES));
		ShadowLooper.idleMainLooper();
	}

	private static Reglages open(int page) {
		return Robolectric.buildActivity(Reglages.class, new Intent().putExtra(Reglages.PAGE, page)).setup().get();
	}

	@Test
	public void thePageSaysWhileTheyAreOnAndGivesOneFile() throws Exception {
		Reglages a = open(Reglages.LOGS);
		View page = a.findViewById(android.R.id.content);
		Assert.assertNull(
			find(page, LogsPage.summary().equals(Shared.Texts.LOGS_SUMMARY_OFF) ? "Logs détaillés activés" : "")
		);
		detail(true);
		a.show(Reglages.MENU);
		Assert.assertNotNull(find(page, LogsPage.sign()));
		Assert.assertNotNull(find(page, LogsPage.summary()));
		Assert.assertTrue(
			LogsPage.sign(),
			LogsPage.sign().matches("Logs détaillés activés.* jusqu’au \\p{L}+ \\d+ \\p{L}+\\.")
		);
		Trace.now.field(true, info(0, 0));
		Trace.now.erases();
		Logger.now().saveAll();
		a.show(Reglages.LOGS);
		Assert.assertNotNull(find(page, LogsPage.sign()));
		Assert.assertNotNull(find(page, Shared.Texts.LOGS_WARNING));
		find(page, Shared.Texts.LOGS_SEND).performClick();
		waited();
		Intent i = Shadows.shadowOf(a).getNextStartedActivity().getParcelableExtra(Intent.EXTRA_INTENT);
		Assert.assertEquals(Intent.ACTION_SEND, i.getAction());
		Assert.assertEquals("application/gzip", i.getType());
		Assert.assertTrue((i.getFlags() & Intent.FLAG_GRANT_READ_URI_PERMISSION) != 0);
		Uri u = i.getParcelableExtra(Intent.EXTRA_STREAM);
		Partage p = Robolectric.setupContentProvider(Partage.class);
		Assert.assertEquals("application/gzip", p.getType(u));
		ByteArrayOutputStream b = new ByteArrayOutputStream();
		try (ParcelFileDescriptor d = p.openFile(u, "r"); InputStream in = new FileInputStream(d.getFileDescriptor())) {
			for (int c; (c = in.read()) >= 0; ) b.write(c);
		}
		List<JSONObject> all = read(b.toByteArray());
		JSONObject head = all.get(0);
		Assert.assertEquals("header", head.getString("k"));
		Assert.assertEquals(Shared.Tuning.LOGS_FORMAT, head.getInt("format"));
		Assert.assertEquals("android", head.getString("system"));
		Assert.assertEquals(1170, head.getJSONArray("screen").getInt(0));
		Assert.assertTrue("" + head, head.getJSONObject("settings").getBoolean(Logger.DETAILED));
		Assert.assertEquals("erase", all.get(all.size() - 1).getString("k"));
		find(page, Shared.Texts.LOGS_FORGET).performClick();
		waited();
		File[] left = app()
			.getCacheDir()
			.listFiles((folder, name) -> LogsPage.names(name));
		Assert.assertEquals(0, left.length);
		Assert.assertEquals(0, Logger.now().files.size(LogFiles.Kind.DETAILED));
		Assert.assertEquals(0, Logger.now().files.size(LogFiles.Kind.PLAIN));
		Assert.assertNotNull(find(page, Shared.Texts.LOGS_EMPTY));
	}

	/** Without a place to write, the page says so and the keyboard goes on. */
	@Test
	public void aFullPhoneIsSaid() throws Exception {
		File folder = new File(app().getNoBackupFilesDir(), "logs");
		Logger.now().forget();
		Assert.assertTrue(!folder.exists() || folder.delete());
		Files.write(folder.toPath(), new byte[] { 0 });
		Logger.error("test", "lost");
		Logger.now().saveAll();
		Assert.assertTrue(ShadowLog.getLogsForTag("Clavier").toString(), said("logs not written"));
		File cache = app().getCacheDir(),
			old = new File(cache, "Ergopti-logs_2026-01-01_00-00-00.jsonl.gz");
		Assert.assertTrue(old.mkdir() && new File(old, "full").mkdir());
		Reglages a = open(Reglages.LOGS);
		View page = a.findViewById(android.R.id.content);
		for (String button : new String[] { Shared.Texts.LOGS_SEND, Shared.Texts.LOGS_FORGET }) {
			find(page, button).performClick();
			waited();
			Assert.assertEquals(Shared.Texts.LOGS_FAILED, org.robolectric.shadows.ShadowToast.getTextOfLatestToast());
		}
		Assert.assertTrue(said("Logs not gathered") && said("Logs not erased"));
	}

	private static boolean said(String text) {
		for (ShadowLog.LogItem i : ShadowLog.getLogsForTag("Clavier")) if (i.msg.startsWith(text)) return true;
		return false;
	}

	@Test
	public void theHeaderHoldsNoWordOfTheUser() throws Exception {
		open(Reglages.MENU);
		Store.prefs(app())
			.edit()
			.putString("own_ergopti", "{\"KeyF\":[\"secret\"]}")
			.putString("correct", "off")
			.putInt("round", Shared.Defaults.ROUND + 3)
			.putBoolean("caps", Shared.Defaults.CAPS)
			.putString("theme", "secret")
			.putString("addresses", "a@b.c")
			.commit();
		ByteArrayOutputStream b = new ByteArrayOutputStream();
		Logger.now().export(b);
		JSONObject s = read(b.toByteArray()).get(0).getJSONObject("settings");
		Assert.assertEquals("" + s, "off", s.getString("correct"));
		Assert.assertEquals("" + s, Shared.Defaults.ROUND + 3, s.getInt("round"));
		Assert.assertEquals("" + s, 2, s.length());
	}

	/** They stay on the phone where they were asked: neither a file of the settings nor a backup turns them on elsewhere. */
	@Test
	public void noBackupCarriesThem() throws Exception {
		detail(true);
		Assert.assertFalse(Backup.write(app()).contains(Logger.DETAILED));
		Assert.assertTrue(
			new File(app().getNoBackupFilesDir(), "logs").getPath(),
			app().getNoBackupFilesDir().getPath().contains("no_backup")
		);
	}
}
