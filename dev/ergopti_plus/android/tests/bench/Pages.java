package keyboard;

import android.content.SharedPreferences;
import android.graphics.Picture;
import android.os.Looper;
import android.os.SystemClock;
import android.text.Selection;
import android.view.MotionEvent;
import android.view.View;
import android.widget.FrameLayout;
import java.io.PrintWriter;
import java.lang.management.ManagementFactory;
import java.time.Duration;
import java.util.Arrays;
import java.util.HashMap;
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
import org.robolectric.shadows.ShadowLooper;

/**
 * What the pages of the keyboard cost, what a word drawn over the keys costs, what an hour of typing leaves in memory and
 * what goes on while nobody looks. Printed as Bench does, beside which it runs: their counts are the same whatever the
 * load, and their times only compare two versions.
 */
@RunWith(RobolectricTestRunner.class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = 34, qualifiers = "+fr-w411dp-h891dp-xxhdpi")
public class Pages {

	private static final double MILLION = 1e6;
	private static final int OPENED = 12,
		WARM = 4,
		COPIED = 200,
		/** Letters of an hour at forty words a minute, spaces included. */
		HOUR = 40 * 60 * 6,
		/** The points a finger gives between two letters it draws through. */
		POINTS = 6;
	private static final long LOAD_MS = 30000;
	/** What an hour may leave: caches that fill once, but not one object for each letter, which would be more. */
	private static final long HOUR_MOST = 512 * 1024;
	private static final String TEXT =
		"bonjour je voulais savoir si la reunion de demain est toujours prevue car le meeting de lundi etait anule ";

	private final com.sun.management.ThreadMXBean threads =
		(com.sun.management.ThreadMXBean) ManagementFactory.getThreadMXBean();
	private final Map<String, double[]> samples = new TreeMap<String, double[]>();
	private final Map<String, String> units = new HashMap<String, String>();
	private Bench.Service service;
	private FrameLayout frame;
	private KeyboardView view;
	private int width;

	private void add(String name, String unit, double value) {
		double[] old = samples.get(name),
			all = old == null ? new double[1] : Arrays.copyOf(old, old.length + 1);
		all[all.length - 1] = value;
		samples.put(name, all);
		units.put(name, unit);
	}

	private long bytes() {
		return threads.getThreadAllocatedBytes(Thread.currentThread().getId());
	}

	private void step(String name, boolean kept, Runnable work) {
		long bytes = bytes(),
			t = System.nanoTime();
		work.run();
		long spent = System.nanoTime() - t,
			made = bytes() - bytes;
		if (!kept) return;
		add(name, "ms", spent / MILLION);
		add(name + ".bytes", "B", made);
	}

	private static long used() throws Exception {
		Runtime r = Runtime.getRuntime();
		for (int i = 0; i < 4; i++) {
			System.gc();
			Thread.sleep(30);
		}
		return r.totalMemory() - r.freeMemory();
	}

	private void lay() {
		frame.measure(
			View.MeasureSpec.makeMeasureSpec(width, View.MeasureSpec.EXACTLY),
			View.MeasureSpec.makeMeasureSpec(3000, View.MeasureSpec.AT_MOST)
		);
		frame.layout(0, 0, frame.getMeasuredWidth(), frame.getMeasuredHeight());
	}

	private void frame() {
		lay();
		Picture p = new Picture();
		frame.draw(p.beginRecording(frame.getWidth(), frame.getHeight()));
		p.endRecording();
	}

	private Object of(Class<?> type, Object from, String name) throws Exception {
		java.lang.reflect.Field f = type.getDeclaredField(name);
		f.setAccessible(true);
		return f.get(from);
	}

	private void settle() throws Exception {
		long end = System.currentTimeMillis() + LOAD_MS;
		while (!((Predictor) of(Clavier.class, service, "words")).ready()) {
			if (System.currentTimeMillis() > end) throw new IllegalStateException("no dictionary");
			Thread.sleep(5);
		}
		for (Thread t : Thread.getAllStackTraces().keySet())
			if (Arrays.asList("words", "emojis", "hotstrings", "drawn words").contains(t.getName())) t.join(LOAD_MS);
		ShadowLooper.idleMainLooper();
	}

	private void touch(int action, float x, float y) {
		long t = SystemClock.uptimeMillis();
		MotionEvent e = MotionEvent.obtain(t, t, action, x, y, 0);
		view.onTouchEvent(e);
		e.recycle();
	}

	/** The middle of the key that writes this. */
	private float[] key(String text) throws Exception {
		Layout layout = (Layout) of(KeyboardView.class, view, "layout");
		float side = (float) of(KeyboardView.class, view, "side"),
			unit = (float) of(KeyboardView.class, view, "unit"),
			top = (float) of(KeyboardView.class, view, "keysTop"),
			high = (float) of(KeyboardView.class, view, "rowH");
		for (Board.Key k : view.placed())
			if (
				text.equals(" ") ? k.kind == Board.SPACE : k.kind == Board.CHAR && text.equals(layout.at(k.code, 0))
			) return new float[] { side + (k.x + k.w / 2) * unit, top + (k.y + k.h / 2) * high };
		throw new IllegalStateException("no key « " + text + " »");
	}

	private void told() {
		int at = Selection.getSelectionEnd(service.text.getEditable());
		service.onUpdateSelection(at, at, at, at, -1, -1);
	}

	private void empty() {
		service.text.getEditable().clear();
		Selection.setSelection(service.text.getEditable(), 0);
		told();
	}

	@Test
	public void measure() throws Exception {
		android.content.Context app = org.robolectric.RuntimeEnvironment.getApplication();
		for (java.io.File f : new java.io.File(System.getProperty("ergopti.words")).listFiles()) {
			java.util.regex.Matcher m = java.util.regex.Pattern.compile(".*-words-(fr|en)\\.gz").matcher(f.getName());
			if (m.matches()) java.nio.file.Files.copy(
				f.toPath(),
				new java.io.File(app.getFilesDir(), "words-" + m.group(1) + "-bench.gz").toPath()
			);
		}
		SharedPreferences p = Store.prefs(app);
		p.edit().putBoolean(Drawn.ON, true).commit();
		service = Robolectric.buildService(Bench.Service.class).create().get();
		service.text = new Bench.Field(new View(service));
		width = service.getResources().getDisplayMetrics().widthPixels;
		frame = (FrameLayout) service.onCreateInputView();
		view = (KeyboardView) frame.getChildAt(1);
		service.onStartInput(service.info, false);
		service.onStartInputView(service.info, false);
		lay();
		settle();
		pages();
		drawnWords();
		hour();
		hidden();
		settings();
		print();
	}

	private void pages() throws Exception {
		Clips clips = (Clips) of(Clavier.class, service, "clips");
		for (int i = 0; i < COPIED; i++) clips.add("Une adresse copiée, https://example.org/" + i);
		Object[][] each = {
			{ "12 page of emojis, opened and drawn", (Runnable) service::emojis },
			{ "13 page of copied texts, opened and drawn", (Runnable) service::clips },
			{ "14 list of layouts, opened and drawn", (Runnable) service::list },
		};
		for (Object[] one : each)
			for (int i = 0; i < OPENED; i++) {
				step(one[0] + (i == 0 ? " (first time)" : ""), i == 0 || i >= WARM, () -> {
					((Runnable) one[1]).run();
					frame();
				});
				service.close();
				ShadowLooper.idleMainLooper();
				lay();
			}
	}

	/** « bonjour » drawn over the keys. */
	private void drawnWords() throws Exception {
		if (!view.drawable) throw new IllegalStateException("no word can be drawn");
		String word = "bonjour";
		for (int turn = 0; turn < OPENED; turn++) {
			boolean kept = turn >= WARM;
			empty();
			view.shift = 0;
			float[] from = key(word.substring(0, 1));
			touch(MotionEvent.ACTION_DOWN, from[0], from[1]);
			for (int i = 1; i < word.length(); i++) {
				float[] to = key(word.substring(i, i + 1));
				for (int n = 1; n <= POINTS; n++) {
					float x = from[0] + ((to[0] - from[0]) * n) / POINTS,
						y = from[1] + ((to[1] - from[1]) * n) / POINTS;
					step("15 word drawn, one move with its draw", kept, () -> {
						touch(MotionEvent.ACTION_MOVE, x, y);
						frame();
					});
				}
				from = to;
			}
			float[] last = from;
			step("16 word drawn, finger up to text", kept, () -> touch(MotionEvent.ACTION_UP, last[0], last[1]));
			if (service.text.getEditable().length() == 0) throw new IllegalStateException("nothing was drawn");
		}
	}

	/** An hour of typing, a field left every sentence as people do: what stays in memory must not follow the letters. */
	private void hour() throws Exception {
		Map<String, float[]> keys = new HashMap<String, float[]>();
		for (String s : TEXT.split("")) if (!keys.containsKey(s)) keys.put(s, key(s));
		// What a first minute fills once and for all is no leak.
		typed(keys, HOUR / 10);
		long before = used();
		add("memory: at rest, after a few minutes (with Android)", "B", before);
		typed(keys, HOUR);
		long kept = Math.max(0, used() - before);
		add("memory: kept by an hour of typing", "B", kept);
		if (kept > HOUR_MOST) throw new AssertionError("an hour of typing leaves " + kept + " bytes");
	}

	private void typed(Map<String, float[]> keys, int letters) {
		for (int i = 0; i < letters; i++) {
			int at = i % TEXT.length();
			if (at == 0) {
				service.onFinishInputView(true);
				service.onFinishInput();
				empty();
				service.onStartInput(service.info, false);
				service.onStartInputView(service.info, false);
				lay();
			}
			float[] k = keys.get(TEXT.substring(at, at + 1));
			touch(MotionEvent.ACTION_DOWN, k[0], k[1]);
			touch(MotionEvent.ACTION_UP, k[0], k[1]);
			told();
			SystemClock.setCurrentTimeMillis(SystemClock.uptimeMillis() + 250);
		}
	}

	/** What wakes the phone once the keyboard is hidden, and what it gives back when Android asks for memory. */
	private void hidden() throws Exception {
		frame();
		service.onFinishInputView(true);
		service.onFinishInput();
		service.shown = false;
		ShadowLooper.idleMainLooper();
		int woken = 0;
		ShadowLooper main = Shadows.shadowOf(Looper.getMainLooper());
		for (; !Duration.ZERO.equals(main.getNextScheduledTaskTime()) && woken < HOUR; woken++) main.runOneTask();
		add("17 hidden: how many times it wakes", "", woken);
		long before = used();
		service.onTrimMemory(android.content.ComponentCallbacks2.TRIM_MEMORY_COMPLETE);
		add("memory: given back when Android asks", "B", Math.max(0, before - used()));
	}

	private void settings() {
		for (int i = 0; i < OPENED; i++) {
			Reglages[] page = new Reglages[1];
			step("18 settings, opened and drawn" + (i == 0 ? " (first time)" : ""), i == 0 || i >= WARM, () -> {
				page[0] = Robolectric.buildActivity(Reglages.class).setup().get();
				View all = page[0].getWindow().getDecorView();
				Picture p = new Picture();
				all.draw(p.beginRecording(all.getWidth(), all.getHeight()));
				p.endRecording();
			});
			step("19 page of the themes, opened", i >= WARM, () -> page[0].show(Reglages.THEME));
			page[0].finish();
		}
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
