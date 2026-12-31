package keyboard;

import android.graphics.Canvas;
import android.graphics.Picture;
import android.os.Looper;
import android.text.Editable;
import android.text.InputType;
import android.text.Selection;
import android.text.TextUtils;
import android.view.KeyEvent;
import android.view.MotionEvent;
import android.view.View;
import android.view.inputmethod.BaseInputConnection;
import android.view.inputmethod.EditorInfo;
import android.view.inputmethod.InputConnection;
import android.widget.FrameLayout;
import java.io.PrintWriter;
import java.lang.management.ManagementFactory;
import java.util.Arrays;
import java.util.Locale;
import java.util.Map;
import java.util.TreeMap;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.Robolectric;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.Shadows;
import org.robolectric.annotation.Config;
import org.robolectric.annotation.GraphicsMode;

/**
 * What the keyboard costs (« npm run bench:android » runs it and reads what it prints). Each line is « name, unit, median, 95th
 * percentile, most ». The times are those of a computer: only their change says something of a phone. What is
 * counted (bytes allocated, questions to the application, bytes kept) is the same on both, whatever the load.
 */
@RunWith(RobolectricTestRunner.class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = 34, qualifiers = "+fr-w411dp-h891dp-xxhdpi")
public class Bench {

	private static final int WARM = 6,
		ROUNDS = 6,
		SHOWS = 60,
		COLD = 5,
		TURNS = 3;
	/** The share of a memory by which its turns may differ. */
	private static final double UNSTEADY = .01;
	private static final long LOAD_MS = 30000;
	private static final double MILLION = 1e6;
	/** Ordinary French, with a mistake, a capital, a hotstring beginning and a word of the other language. */
	private static final String TEXT =
		"bonjour je voulais savoir si la reunion de demain est toujours prevue car le meeting de lundi etait anule ";

	private final com.sun.management.ThreadMXBean threads =
		(com.sun.management.ThreadMXBean) ManagementFactory.getThreadMXBean();
	private final Map<String, double[]> samples = new TreeMap<String, double[]>();
	private final Map<String, String> units = new TreeMap<String, String>();

	private void add(String name, String unit, double value) {
		double[] old = samples.get(name),
			all = old == null ? new double[1] : Arrays.copyOf(old, old.length + 1);
		all[all.length - 1] = value;
		samples.put(name, all);
		units.put(name, unit);
	}

	/** The field of an application; each question to it crosses to its process on a phone. */
	static final class Field extends BaseInputConnection {

		private final Editable text = Editable.Factory.getInstance().newEditable("");
		int asked;
		long written;

		Field(View v) {
			super(v, true);
			Selection.setSelection(text, 0);
		}

		@Override
		public Editable getEditable() {
			return text;
		}

		@Override
		public CharSequence getTextBeforeCursor(int n, int flags) {
			asked++;
			return super.getTextBeforeCursor(n, flags);
		}

		@Override
		public CharSequence getTextAfterCursor(int n, int flags) {
			asked++;
			return super.getTextAfterCursor(n, flags);
		}

		@Override
		public android.view.inputmethod.SurroundingText getSurroundingText(int before, int after, int flags) {
			int once = asked + 1;
			android.view.inputmethod.SurroundingText t = super.getSurroundingText(before, after, flags);
			// What the application asks itself crosses to nobody.
			asked = once;
			return t;
		}

		@Override
		public CharSequence getSelectedText(int flags) {
			asked++;
			return super.getSelectedText(flags);
		}

		@Override
		public android.view.inputmethod.ExtractedText getExtractedText(
			android.view.inputmethod.ExtractedTextRequest q,
			int flags
		) {
			asked++;
			android.view.inputmethod.ExtractedText t = new android.view.inputmethod.ExtractedText();
			t.text = text.toString();
			t.partialStartOffset = t.partialEndOffset = -1;
			t.selectionStart = Selection.getSelectionStart(text);
			t.selectionEnd = Selection.getSelectionEnd(text);
			return t;
		}

		@Override
		public int getCursorCapsMode(int modes) {
			asked++;
			return TextUtils.getCapsMode(text, Selection.getSelectionEnd(text), modes);
		}

		@Override
		public boolean commitText(CharSequence t, int at) {
			boolean done = super.commitText(t, at);
			written = System.nanoTime();
			return done;
		}

		@Override
		public boolean sendKeyEvent(KeyEvent k) {
			return true;
		}
	}

	static final class Service extends Clavier {

		Field text;
		final EditorInfo info = new EditorInfo();

		{
			info.inputType =
				InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_CAP_SENTENCES | InputType.TYPE_TEXT_FLAG_MULTI_LINE;
			info.imeOptions = EditorInfo.IME_ACTION_NONE;
			info.packageName = "bench";
		}

		@Override
		InputConnection field() {
			return text;
		}

		@Override
		public EditorInfo getCurrentInputEditorInfo() {
			return info;
		}

		/** Whether the keys are on the screen. */
		boolean shown = true;

		@Override
		public boolean isInputViewShown() {
			return shown;
		}
	}

	private Service service;
	private FrameLayout frame;
	private KeyboardView view;
	private int width;

	private long bytes() {
		return threads.getThreadAllocatedBytes(Thread.currentThread().getId());
	}

	/** Times a step on the main thread, with what it allocates. */
	private void step(String name, Runnable work) {
		long bytes = bytes(),
			t = System.nanoTime();
		work.run();
		long spent = System.nanoTime() - t,
			made = bytes() - bytes;
		add(name, "ms", spent / MILLION);
		add(name + ".bytes", "B", made);
	}

	private void lay() {
		frame.measure(
			View.MeasureSpec.makeMeasureSpec(width, View.MeasureSpec.EXACTLY),
			View.MeasureSpec.makeMeasureSpec(3000, View.MeasureSpec.AT_MOST)
		);
		frame.layout(0, 0, frame.getMeasuredWidth(), frame.getMeasuredHeight());
	}

	/** What the main thread does for a frame: the drawing orders, which the graphics processor then follows. */
	private final Runnable draw = new Runnable() {
		public void run() {
			Picture p = new Picture();
			Canvas c = p.beginRecording(frame.getWidth(), frame.getHeight());
			frame.draw(c);
			p.endRecording();
		}
	};

	private static final int KNOWN_WORDS = 3000,
		KNOWN_PAIRS = 6000;

	/** A user of long standing: as many learned words and pairs as the keyboard keeps. */
	private void experienced() throws Exception {
		android.content.Context app = org.robolectric.RuntimeEnvironment.getApplication();
		for (java.io.File f : new java.io.File(System.getProperty("ergopti.words")).listFiles()) {
			java.util.regex.Matcher m = java.util.regex.Pattern.compile(".*-words-(fr|en)\\.gz").matcher(f.getName());
			if (m.matches()) java.nio.file.Files.copy(
				f.toPath(),
				new java.io.File(app.getFilesDir(), "words-" + m.group(1) + "-bench.gz").toPath()
			);
		}
		String all = new String(Languages.read(Languages.stored(app, "fr"))[1], "UTF-8");
		String[] listed = all.substring(all.indexOf("\n@words\n") + 8, all.indexOf("\n@pairs\n")).split("[\\n: ]");
		org.json.JSONObject words = new org.json.JSONObject(),
			pairs = new org.json.JSONObject();
		String before = "bonjour";
		for (int i = 0; words.length() < KNOWN_WORDS || pairs.length() < KNOWN_PAIRS; i++) {
			String w = listed[i];
			if (w.length() < 3 || !Character.isLowerCase(w.charAt(0))) continue;
			org.json.JSONArray use = new org.json.JSONArray().put(1 + (i % 7)).put(20000 + (i % 100));
			if (words.length() < KNOWN_WORDS) words.put(w, use);
			if (pairs.length() < KNOWN_PAIRS) pairs.put(before + " " + w, use);
			before = w;
		}
		Store.write(Learned.file(app), new org.json.JSONObject().put("words", words).put("pairs", pairs).toString());
	}

	private void create() {
		step("1 service created", () -> service = Robolectric.buildService(Service.class).create().get());
		service.text = new Field(new View(service));
		width = service.getResources().getDisplayMetrics().widthPixels;
		step("2 onCreateInputView", () -> {
			frame = (FrameLayout) service.onCreateInputView();
		});
	}

	private void show(String when) {
		step("3 onStartInputView" + when, () -> {
			service.onStartInput(service.info, false);
			service.onStartInputView(service.info, false);
			lay();
		});
		step("4 first draw" + when, draw);
	}

	/** Waits for the dictionaries, read on a thread of their own. */
	private void words() throws Exception {
		long end = System.currentTimeMillis() + LOAD_MS,
			t = System.nanoTime();
		java.lang.reflect.Field f = Clavier.class.getDeclaredField("words");
		f.setAccessible(true);
		Predictor p = (Predictor) f.get(service);
		while (!p.ready()) {
			if (System.currentTimeMillis() > end) throw new IllegalStateException("no dictionary");
			Thread.sleep(1);
		}
		add("5 dictionaries ready after", "ms", (System.nanoTime() - t) / MILLION);
		Thread.sleep(20);
		Shadows.shadowOf(Looper.getMainLooper()).idle();
	}

	private void touch(int action, float x, float y) {
		long t = android.os.SystemClock.uptimeMillis();
		MotionEvent e = MotionEvent.obtain(t, t, action, x, y, 0);
		view.onTouchEvent(e);
		e.recycle();
	}

	/** The middle of the key a screen reader names so. */
	private float[] key(String name) {
		android.view.accessibility.AccessibilityNodeProvider all = view.getAccessibilityNodeProvider();
		android.graphics.Rect r = new android.graphics.Rect();
		for (int i = 0; ; i++) {
			android.view.accessibility.AccessibilityNodeInfo n = all.createAccessibilityNodeInfo(i);
			if (n == null) throw new IllegalStateException("no key « " + name + " »");
			if (!name.contentEquals(String.valueOf(n.getContentDescription()))) continue;
			n.getBoundsInParent(r);
			return new float[] { r.exactCenterX(), r.exactCenterY() };
		}
	}

	/** The application says where its cursor is after each change. */
	private void told() {
		int at = Selection.getSelectionEnd(service.text.text);
		service.onUpdateSelection(at, at, at, at, -1, -1);
	}

	private void type(final Map<String, float[]> keys, String text, final boolean kept) {
		for (final String letter : text.split("")) {
			final float[] at = keys.get(letter);
			int asked = service.text.asked;
			long bytes = bytes(),
				t = System.nanoTime();
			touch(MotionEvent.ACTION_DOWN, at[0], at[1]);
			long down = System.nanoTime();
			touch(MotionEvent.ACTION_UP, at[0], at[1]);
			long up = System.nanoTime(),
				written = service.text.written;
			told();
			long end = System.nanoTime(),
				made = bytes() - bytes;
			if (!kept) continue;
			add("6 key: finger up to text", "ms", (written - down) / MILLION);
			// The end of a word looks for a hotstring, corrects and learns before it writes.
			if (letter.equals(" ")) add("6 key: finger up to text, for a space", "ms", (written - down) / MILLION);
			add("6 key: all the main thread does", "ms", (end - t) / MILLION);
			add("6 key: after its text (suggestions)", "ms", (end - written) / MILLION);
			add("6 key.bytes", "B", made);
			add("6 key: questions to the application", "", service.text.asked - asked);
			step("7 draw", draw);
			// The star glows, or a finger moves: nothing else changed.
			step("7 draw, the same again", draw);
		}
	}

	private static long used() throws Exception {
		Runtime r = Runtime.getRuntime();
		for (int i = 0; i < 4; i++) {
			System.gc();
			Thread.sleep(30);
		}
		return r.totalMemory() - r.freeMemory();
	}

	@Test
	public void measure() throws Exception {
		experienced();
		for (int i = 0; i < COLD; i++) {
			create();
			show(i == 0 ? " (process just started)" : " (new view)");
			words();
		}
		view = (KeyboardView) frame.getChildAt(1);
		Map<String, float[]> keys = new TreeMap<String, float[]>();
		view.shift = 0;
		for (String s : TEXT.split("")) if (!keys.containsKey(s)) keys.put(s, key(s.equals(" ") ? "Espace" : s));
		for (int i = 0; i < WARM + ROUNDS; i++) type(keys, TEXT, i >= WARM);
		final float[] shift = key("Majuscule");
		for (int i = 0; i < SHOWS; i++) {
			final boolean kept = i >= SHOWS / 3;
			Runnable layer = () -> {
				touch(MotionEvent.ACTION_DOWN, shift[0], shift[1]);
				touch(MotionEvent.ACTION_UP, shift[0], shift[1]);
				draw.run();
			};
			if (kept) step("8 layer change with its draw", layer);
			else layer.run();
		}
		for (int i = 0; i < SHOWS; i++) {
			Runnable hide = () -> {
				service.onFinishInputView(true);
				service.onFinishInput();
			};
			if (i < SHOWS / 3) {
				hide.run();
				service.onStartInput(service.info, false);
				service.onStartInputView(service.info, false);
				continue;
			}
			step("9 onFinishInputView", hide);
			show(" (again)");
		}
		memory();
		traced(keys);
		carried();
		counted(keys);
		print();
		followsTheApplication();
		preparesAgain();
		showsWithoutWaiting();
	}

	/** The bar answers the text of the application, even when the application changed it by itself. */
	private void followsTheApplication() throws Exception {
		Learned.clear(service);
		create();
		show(" (new view)");
		words();
		view = (KeyboardView) frame.getChildAt(1);
		service.value("b");
		service.value("o");
		told();
		String own = labels();
		if (own.isEmpty()) throw new AssertionError("nothing is offered for « bo »");
		service.text.text.replace(0, service.text.text.length(), "merc");
		told();
		if (!labels().contains("merci")) throw new AssertionError("still offered after « merc »: " + labels());
		// The same line before the cursor, but inside a word now: what the word could be, no longer its ends.
		service.text.text.replace(0, service.text.text.length(), "Une mais");
		told();
		String ends = labels();
		service.text.text.append("on");
		Selection.setSelection(service.text.text, "Une mais".length());
		told();
		if (labels().equals(ends)) throw new AssertionError("the end of the word changed nothing: " + ends);
		service.text.text.replace(0, service.text.text.length(), "bo");
		Selection.setSelection(service.text.text, service.text.text.length());
		service.value("n");
		if (!labels().contains("bon")) throw new AssertionError("offered after « bon »: " + labels());
	}

	/** A prepared file of another version, or cut short, is made again instead of stopping the words. */
	private void preparesAgain() throws Exception {
		for (String wrong : new String[] { "", "not the words" }) {
			java.io.File f = Languages.prepared(service, Languages.stored(service, "fr"));
			long whole = f.length();
			// Another file: cutting short one that is mapped would stop the process.
			if (!f.delete()) throw new AssertionError(f + " stayed");
			Store.write(f, wrong);
			create();
			words();
			if (f.length() != whole) throw new AssertionError("« " + wrong + " » stayed: " + f.length() + " bytes");
		}
	}

	/** The keyboard shows while the learned words are still being read, and offers them once they are. */
	private void showsWithoutWaiting() throws Exception {
		create();
		words();
		final java.util.concurrent.CountDownLatch read = new java.util.concurrent.CountDownLatch(1);
		java.lang.reflect.Field f = Clavier.class.getDeclaredField("learnedWords");
		f.setAccessible(true);
		final Learned known = new Learned(service);
		for (int i = 0; i < 3; i++) known.typed("un zorblax");
		java.util.concurrent.FutureTask<Learned> slow = new java.util.concurrent.FutureTask<Learned>(() -> {
			read.await();
			return known;
		});
		f.set(service, slow);
		new Thread(slow).start();
		service.text.text.append("zorb");
		show(" (new view)"); // Would never end if it waited.
		view = (KeyboardView) frame.getChildAt(1);
		if (labels().contains("zorblax")) throw new AssertionError("offered before it was read");
		read.countDown();
		slow.get();
		Shadows.shadowOf(Looper.getMainLooper()).idleFor(1, java.util.concurrent.TimeUnit.SECONDS);
		if (!labels().contains("zorblax")) throw new AssertionError("never offered: " + labels());
	}

	private String labels() {
		StringBuilder all = new StringBuilder();
		for (Tip t : view.tips) all.append(t.label).append(' ');
		return all.toString();
	}

	/** What the typing statistics add to a key: the same text without them, then with them and their speed in the bar. */
	private void counted(Map<String, float[]> keys) throws Exception {
		create();
		show(" (new view)");
		words();
		view = (KeyboardView) frame.getChildAt(1);
		view.shift = 0;
		// In turns: the processor and the memory change while the bench runs.
		for (int i = 0; i < WARM + 2 * ROUNDS; i++) {
			boolean on = i % 2 > 0;
			Store.prefs(service).edit().putBoolean(Stats.ON, on).putBoolean(Stats.BAR, on).commit();
			Shadows.shadowOf(Looper.getMainLooper()).idle();
			String name = on ? "20 key, counted" : "20 key, not counted";
			for (String letter : TEXT.split("")) {
				float[] at = keys.get(letter);
				long bytes = bytes(),
					t = System.nanoTime();
				touch(MotionEvent.ACTION_DOWN, at[0], at[1]);
				touch(MotionEvent.ACTION_UP, at[0], at[1]);
				told();
				long end = System.nanoTime(),
					made = bytes() - bytes;
				draw.run();
				if (i < WARM) continue;
				add(name, "ms", (end - t) / MILLION);
				add(name + ".bytes", "B", made);
			}
		}
		if (Stats.sum(service, 1, System.currentTimeMillis()).keys == 0) throw new AssertionError("no key was counted");
	}

	/** The same keys without the detailed logs and with them, in turns. */
	private void traced(Map<String, float[]> keys) throws Exception {
		create();
		show(" (new view)");
		words();
		view = (KeyboardView) frame.getChildAt(1);
		for (int i = 0; i < WARM + 2 * ROUNDS; i++) {
			boolean on = i % 2 > 0;
			Store.prefs(service).edit().putBoolean(Logger.DETAILED, on).commit();
			Shadows.shadowOf(Looper.getMainLooper()).idle();
			service.onStartInput(service.info, false);
			service.onStartInputView(service.info, false);
			view.shift = 0;
			if (on != (Trace.now != null && Trace.now.open())) throw new AssertionError("the detailed logs did not follow");
			String name = on ? "21 key, with the detailed logs" : "21 key, without the detailed logs";
			for (String letter : TEXT.split("")) {
				float[] at = keys.get(letter);
				service.text.written = 0;
				long bytes = bytes(),
					t = System.nanoTime();
				touch(MotionEvent.ACTION_DOWN, at[0], at[1]);
				touch(MotionEvent.ACTION_UP, at[0], at[1]);
				told();
				long end = System.nanoTime(),
					made = bytes() - bytes;
				if (service.text.written == 0) throw new AssertionError("nothing was written");
				draw.run();
				if (i < WARM) continue;
				add(name, "ms", (end - t) / MILLION);
				add(name + ".bytes", "B", made);
			}
		}
		Store.prefs(service).edit().putBoolean(Logger.DETAILED, false).commit();
		Shadows.shadowOf(Looper.getMainLooper()).idle();
	}

	/** One move of the finger that carries a floating keyboard: a phone has 8 ms for its frame, most of it not ours. */
	private void carried() throws Exception {
		Store.prefs(service)
			.edit()
			.putString(Stand.WHERE + Stand.NARROW, Stand.FLOAT)
			.putString(Stand.WHERE + Stand.WIDE, Stand.FLOAT)
			.commit();
		create();
		Stage stage = new Stage(service, frame, (KeyboardView) frame.getChildAt(1), service);
		int high = service.getResources().getDisplayMetrics().heightPixels;
		Runnable place = () -> {
			stage.measure(
				View.MeasureSpec.makeMeasureSpec(width, View.MeasureSpec.EXACTLY),
				View.MeasureSpec.makeMeasureSpec(high, View.MeasureSpec.AT_MOST)
			);
			stage.layout(0, 0, width, stage.getMeasuredHeight());
		};
		place.run();
		for (String name : new String[] { "Déplacer le clavier", "Changer la taille du clavier" }) {
			java.util.ArrayList<View> found = new java.util.ArrayList<View>();
			stage.findViewsWithText(found, name, View.FIND_VIEWS_WITH_CONTENT_DESCRIPTION);
			View handle = found.get(0);
			handle.dispatchTouchEvent(MotionEvent.obtain(0, 0, MotionEvent.ACTION_DOWN, 0, 0, 0));
			String row = name.startsWith("D") ? "10 floating keyboard, one move" : "11 floating keyboard, one stretch";
			for (int i = 0; i < WARM + ROUNDS; i++) {
				MotionEvent e = MotionEvent.obtain(0, 0, MotionEvent.ACTION_MOVE, i % 20, i % 30, 0);
				long bytes = bytes(),
					t = System.nanoTime();
				handle.dispatchTouchEvent(e);
				boolean laid = stage.isLayoutRequested();
				// What it asks of the same frame is part of its cost.
				if (laid) place.run();
				long end = System.nanoTime(),
					made = bytes() - bytes;
				if (i < WARM) continue;
				add(row, "ms", (end - t) / MILLION);
				add(row + ".bytes", "B", made);
				add(row + ": layouts", "", laid ? 1 : 0);
			}
			handle.dispatchTouchEvent(MotionEvent.obtain(0, 0, MotionEvent.ACTION_UP, 0, 0, 0));
			place.run();
		}
	}

	/** Something the keyboard holds, made anew at each turn. */
	private interface Held {
		Object make() throws Exception;
	}

	/**
	 * What something keeps in memory: what Java takes back once it is dropped. What was there before says less: remains of
	 * the keyboards made earlier leave in the meantime, and the same code cost 20 KB more or less.
	 */
	private void kept(String name, Held held) throws Exception {
		long least = Long.MAX_VALUE,
			most = 0;
		for (int i = 0; i < TURNS; i++) {
			Object[] one = { held.make() };
			long with = used();
			if (one[0] == null) throw new IllegalStateException(name + ": nothing was made");
			one[0] = null;
			long bytes = with - used();
			least = Math.min(least, bytes);
			most = Math.max(most, bytes);
			add(name, "B", bytes);
		}
		// A budget held by such a measure would pass or fail by chance.
		if (most - least > most * UNSTEADY) throw new IllegalStateException(
			name + ": the measure is not steady, from " + least + " to " + most + " bytes"
		);
	}

	/** Waits for a thread to end: what it holds until then would count in what is measured. */
	private static void ended(String name) throws InterruptedException {
		for (Thread t : Thread.getAllStackTraces().keySet()) if (t.getName().equals(name)) t.join();
	}

	/** What stays in memory for the learned words, for the dictionaries and for the hotstrings. */
	private void memory() throws Exception {
		ended("logs");
		kept("memory: learned words", () -> {
			Learned l = Store.waited(Learned.reading(service));
			// The dictionaries ask for them, and some of what answers stays.
			l.memory();
			return l;
		});
		final java.util.concurrent.Future<Learned> learned = Learned.reading(service);
		Store.waited(learned).memory();
		kept("memory: dictionaries", () -> {
			Predictor p = new Predictor(service);
			p.load(learned, () -> {});
			while (!p.ready()) Thread.sleep(5);
			ended("words");
			return p;
		});
		kept("memory: hotstrings", () -> Store.hotstrings(service));
	}

	private void print() throws Exception {
		try (PrintWriter out = new PrintWriter(System.getProperty("bench.out"), "UTF-8")) {
			for (Map.Entry<String, double[]> e : samples.entrySet()) {
				double[] v = e.getValue().clone();
				Arrays.sort(v);
				out.printf(
					Locale.ROOT,
					"%s\t%s\t%.3f\t%.3f\t%.3f\t%d%n",
					e.getKey(),
					units.get(e.getKey()),
					v[v.length / 2],
					v[(int) ((v.length - 1) * .95)],
					v[v.length - 1],
					v.length
				);
			}
		}
	}
}
