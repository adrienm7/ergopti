package keyboard;

import android.content.ComponentCallbacks2;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Picture;
import android.os.SystemClock;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewGroup;
import java.io.FileOutputStream;
import java.lang.ref.WeakReference;
import java.text.Normalizer;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Random;
import org.junit.Assert;
import org.junit.Test;
import org.robolectric.Robolectric;
import org.robolectric.Shadows;
import org.robolectric.android.controller.ActivityController;
import org.robolectric.annotation.Config;
import org.robolectric.shadows.ShadowLooper;

/** The keyboard does no work twice, gives its memory back when Android asks, and loses no letter of fast fingers. */
public class FrugalTest extends Bench {

	private static final String LETTERS = "abcdefghijklmnopqrstuvwxyz";
	/** The seed of the fingers: a red says the same thing again. */
	private static final long SEED = 20261227;

	private void plain() throws Exception {
		start(1170);
		// A hotstring writes letters of its own: « q » gives « qu ».
		android.content.SharedPreferences.Editor off = Store.prefs(k).edit().putString("mine", "");
		for (Store.Family f : Store.FAMILIES) off.putBoolean("family_" + f.id, false);
		off
			.putBoolean("caps", false)
			.putInt("reach", 0)
			.putString(Clavier.CORRECT, "off")
			.putBoolean(Aims.ON, false)
			.commit();
		ShadowLooper.idleMainLooper();
		lay();
	}

	private WeakReference<View> closedList() throws Exception {
		k.list();
		lay();
		WeakReference<View> r = new WeakReference<View>(fr.getChildAt(fr.getChildCount() - 1));
		Assert.assertTrue(r.get() instanceof Chooser);
		k.close();
		lay();
		return r;
	}

	private static boolean collected(WeakReference<View> page) throws Exception {
		for (int i = 0; i < 20 && page.get() != null; i++) {
			System.gc();
			Thread.sleep(20);
		}
		return page.get() == null;
	}

	/** A page taken back while Android faded the thumb of its list left a fading without end: frames asked for ever. */
	@Test
	public void aClosedListLivesUntilItsThumbHasFaded() throws Exception {
		plain();
		WeakReference<View> page = closedList();
		Assert.assertFalse("taken back while it may still fade", collected(page));
		ShadowLooper.idleMainLooper(1, java.util.concurrent.TimeUnit.MINUTES);
		Assert.assertTrue("kept for ever", collected(page));
	}

	private boolean asksForDrawing(Runnable what) {
		Shadows.shadowOf(v).clearWasInvalidated();
		what.run();
		return Shadows.shadowOf(v).wasInvalidated();
	}

	/** A finger that rests on a key trembles: Android tells of it at each frame, and nothing changes on the screen. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void aFingerThatTremblesDrawsNothing() throws Exception {
		plain();
		float[] p = at(Board.CHAR, "KeyF");
		Assert.assertTrue("the key that is struck shows it", asksForDrawing(() -> ev(MotionEvent.ACTION_DOWN, p[0], p[1])));
		for (int i = 0; i < 20; i++) {
			float by = i % 3;
			Assert.assertFalse(asksForDrawing(() -> ev(MotionEvent.ACTION_MOVE, p[0] + by, p[1] - by)));
		}
		Assert.assertTrue(asksForDrawing(() -> ev(MotionEvent.ACTION_UP, p[0], p[1])));
	}

	/** The choice under the finger and the line it draws still follow it. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void whatFollowsTheFingerIsDrawn() throws Exception {
		plain();
		float[] p = at(Board.CHAR, "KeyD");
		ev(MotionEvent.ACTION_DOWN, p[0], p[1]);
		ShadowLooper.idleMainLooper(KeyboardView.HOLD_MS + 50, java.util.concurrent.TimeUnit.MILLISECONDS);
		float cell = 46 * k.getResources().getDisplayMetrics().density;
		Assert.assertTrue(asksForDrawing(() -> ev(MotionEvent.ACTION_MOVE, p[0] - cell, p[1])));
		ev(MotionEvent.ACTION_CANCEL, p[0], p[1]);
		Store.prefs(k).edit().putBoolean(Drawn.ON, true).commit();
		ShadowLooper.idleMainLooper();
		lay();
		ev(MotionEvent.ACTION_DOWN, p[0], p[1]);
		ev(MotionEvent.ACTION_MOVE, p[0] + 2 * cell, p[1]);
		Assert.assertTrue(asksForDrawing(() -> ev(MotionEvent.ACTION_MOVE, p[0] + 3 * cell, p[1])));
	}

	/** Only the keys whose look changed are made again, and the star rests while it does not glow. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void aFrameReplaysTheOneBefore() throws Exception {
		plain();
		Bitmap all = Bitmap.createBitmap(fr.getWidth(), fr.getHeight(), Bitmap.Config.ARGB_8888);
		fr.draw(new Canvas(all));
		Picture[] before = ((Map<?, Picture[]>) g("recorded")).values().iterator().next().clone();
		for (Picture one : before) Assert.assertNotNull("a key was left out of the drawings kept", one);
		float[] p = at(Board.CHAR, "KeyF");
		ev(MotionEvent.ACTION_DOWN, p[0], p[1]);
		fr.draw(new Canvas(all));
		ev(MotionEvent.ACTION_CANCEL, p[0], p[1]);
		fr.draw(new Canvas(all));
		Assert.assertArrayEquals(before, ((Map<?, Picture[]>) g("recorded")).values().iterator().next());
		// The words that are still on their way would ask again whether the star has something to write.
		idle();
		v.ready(true);
		Bitmap glows = Bitmap.createBitmap(all);
		ShadowLooper.idleMainLooper(2, java.util.concurrent.TimeUnit.SECONDS);
		fr.draw(new Canvas(all));
		Assert.assertFalse("the star that is ready must glow", glows.sameAs(all));
	}

	/** What changes without another key nor another suggestion shows at once, exactly as if nothing had been kept. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void whatIsKeptFollowsEveryChange() throws Exception {
		plain();
		idle();
		lay();
		android.view.inputmethod.EditorInfo search = new android.view.inputmethod.EditorInfo();
		search.imeOptions = android.view.inputmethod.EditorInfo.IME_ACTION_SEARCH;
		Runnable[] changes = {
			() -> v.quiet = true,
			() -> v.signs = !v.signs,
			() -> v.discreet = true,
			() -> v.enters(Enter.of(search)),
			() -> v.speaks("en"),
			() -> Store.prefs(k).edit().putInt(Memes.COUNT, 1).commit(),
		};
		Bitmap before = seen();
		for (int i = 0; i < changes.length; i++) {
			changes[i].run();
			Bitmap after = seen();
			v.forgetDrawings();
			Assert.assertTrue("change " + i + " is late", after.sameAs(seen()));
			Assert.assertFalse("change " + i + " shows nothing", after.sameAs(before));
			before = after;
		}
	}

	/** The keys and their bar, as they are drawn now. */
	private Bitmap seen() {
		Bitmap b = Bitmap.createBitmap(fr.getWidth(), fr.getHeight(), Bitmap.Config.ARGB_8888);
		fr.draw(new Canvas(b));
		return b;
	}

	/** The places of the keys are measured once for all the fields where they stay the same. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void theNeighborsAreMeasuredOnce() throws Exception {
		plain();
		Object once = v.neighbours();
		k.onStartInputView(k.i, false);
		Assert.assertSame(once, v.neighbours());
		Store.prefs(k).edit().putString("shape_fold", "iso").putInt("height_fold", 60).commit();
		v.rebuild();
		Assert.assertNotSame(once, v.neighbours());
	}

	/** The settings make their first page once, not again as soon as they show. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void theSettingsOpenOnce() throws Exception {
		ActivityController<Reglages> c = Robolectric.buildActivity(Reglages.class).create();
		java.lang.reflect.Field f = Reglages.class.getDeclaredField("menu");
		f.setAccessible(true);
		ViewGroup menu = (ViewGroup) f.get(c.get());
		Object first = menu.getChildAt(0);
		c.start().resume();
		Assert.assertSame(first, menu.getChildAt(0));
		c.pause().resume();
		Assert.assertNotSame("back from elsewhere, what it tells may have changed", first, menu.getChildAt(0));
	}

	private Object of(Object from, String name) throws Exception {
		java.lang.reflect.Field f = from.getClass().getDeclaredField(name);
		f.setAccessible(true);
		return f.get(from);
	}

	/** Types a word that has an emoji, which reads them all. */
	private void pictured() throws Exception {
		k.f.e.clear();
		for (String x : "soleil".split("")) k.value(x);
		for (int i = 0; i < 200 && f(k, "emojis") == null; i++) Thread.sleep(20);
		ShadowLooper.idleMainLooper();
	}

	/** The emojis are read at the first word, and that very word gets its own without another key. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void theEmojisWaitForAWord() throws Exception {
		plain();
		idle();
		k.value("s");
		k.value("o");
		idle();
		Assert.assertNull("two letters name no emoji", f(k, "emojis"));
		pictured();
		Assert.assertTrue(bar(), bar().contains("☀"));
		Store.prefs(k).edit().putBoolean(Clavier.EMOJI_TIPS, false).commit();
		start(1170);
		pictured();
		Assert.assertNull("nor are they read for who wants none", f(k, "emojis"));
	}

	/** Hidden, the keyboard gives back what it can read again; only hidden, it keeps all that opens it at once. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void memoryIsGivenBack() throws Exception {
		plain();
		try (FileOutputStream o = new FileOutputStream(Fond.file(k))) {
			Bitmap.createBitmap(200, 100, Bitmap.Config.ARGB_8888).compress(Bitmap.CompressFormat.PNG, 100, o);
		}
		Store.prefs(k).edit().putString("back", "image").putLong("backAt", 5).putBoolean(Drawn.ON, true).commit();
		idle();
		lay();
		fr.draw(new Canvas(Bitmap.createBitmap(fr.getWidth(), fr.getHeight(), Bitmap.Config.ARGB_8888)));
		Assert.assertNull("nobody typed a word yet", f(k, "emojis"));
		pictured();
		Object fond = f(k, "fond"),
			drawing = f(k, "drawing");
		k.onTrimMemory(ComponentCallbacks2.TRIM_MEMORY_RUNNING_CRITICAL);
		Assert.assertTrue("what is on the screen can be drawn again", ((Map<?, ?>) g("recorded")).isEmpty());
		Assert.assertNotNull("and what it needs stays", of(fond, "still"));
		fr.draw(new Canvas(Bitmap.createBitmap(fr.getWidth(), fr.getHeight(), Bitmap.Config.ARGB_8888)));

		k.onFinishInputView(true);
		k.shown = false;
		k.onTrimMemory(ComponentCallbacks2.TRIM_MEMORY_UI_HIDDEN);
		Assert.assertFalse(((Map<?, ?>) g("recorded")).isEmpty());
		Assert.assertNotNull(of(fond, "still"));
		Assert.assertNotNull(f(k, "emojis"));

		k.onTrimMemory(ComponentCallbacks2.TRIM_MEMORY_BACKGROUND);
		Assert.assertTrue(((Map<?, ?>) g("recorded")).isEmpty());
		Assert.assertNull(of(fond, "still"));
		Assert.assertNull(of(drawing, "trees"));
		Assert.assertNull(f(k, "emojis"));

		k.shown = true;
		k.onStartInputView(k.i, false);
		idle();
		pictured();
		Assert.assertNotNull(of(fond, "still"));
		Assert.assertNotNull(of(drawing, "trees"));
		Assert.assertNotNull(f(k, "emojis"));
	}

	/** With a physical keyboard alone, Android may ask before any key was ever drawn; and a mild request takes nothing. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void memoryIsAskedForAtAnyMoment() throws Exception {
		K unseen = Robolectric.buildService(K.class).create().get();
		unseen.shown = false;
		unseen.onTrimMemory(ComponentCallbacks2.TRIM_MEMORY_COMPLETE);
		Assert.assertNull(f(unseen, "view"));
		Assert.assertNull(f(unseen, "emojis"));

		plain();
		idle();
		pictured();
		k.onFinishInputView(true);
		k.shown = false;
		k.onTrimMemory(ComponentCallbacks2.TRIM_MEMORY_RUNNING_MODERATE);
		Assert.assertNotNull(f(k, "emojis"));
	}

	/** Two to four fingers that land before the ones before them have left: each letter is there, in its order. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void noLetterIsLostUnderFastFingers() throws Exception {
		plain();
		Random r = new Random(SEED);
		Layout l = (Layout) g("layout");
		Map<String, float[]> places = new java.util.HashMap<String, float[]>();
		for (Board.Key q : v.placed()) {
			String x = q.kind == Board.CHAR ? l.at(q.code, 0) : null;
			if (x != null && x.length() == 1 && LETTERS.contains(x)) places.put(x, at(q.kind, q.code));
		}
		List<String> known = new ArrayList<String>(places.keySet());
		Assert.assertEquals(LETTERS.length(), known.size());
		for (int turn = 0; turn < 60; turn++) {
			k.f.e.clear();
			android.text.Selection.setSelection(k.f.e, 0);
			k.onUpdateSelection(0, 0, 0, 0, -1, -1);
			StringBuilder typed = new StringBuilder();
			List<Integer> down = new ArrayList<Integer>();
			Map<Integer, float[]> where = new java.util.TreeMap<Integer, float[]>();
			int most = 2 + r.nextInt(3);
			for (int n = 0; n < 30 || !down.isEmpty(); ) {
				boolean lands = n < 30 && (down.isEmpty() || (down.size() < most && r.nextBoolean()));
				if (lands) {
					String x = known.get(r.nextInt(known.size()));
					int id = 0;
					while (where.containsKey(id)) id++;
					where.put(id, places.get(x));
					fingers(down.isEmpty() ? MotionEvent.ACTION_DOWN : MotionEvent.ACTION_POINTER_DOWN, id, where);
					down.add(id);
					typed.append(x);
					n++;
				} else {
					Integer id = down.remove(r.nextInt(down.size()));
					fingers(down.isEmpty() ? MotionEvent.ACTION_UP : MotionEvent.ACTION_POINTER_UP, id, where);
					where.remove(id);
				}
				SystemClock.sleep(5 + r.nextInt(60));
			}
			Assert.assertEquals("turn " + turn, typed.toString(), k.f.e.toString());
		}
	}

	/** An event of every finger that is down, for the one that lands or leaves. */
	private void fingers(int action, int id, Map<Integer, float[]> where) {
		int n = where.size(),
			at = 0,
			i = 0;
		MotionEvent.PointerProperties[] who = new MotionEvent.PointerProperties[n];
		MotionEvent.PointerCoords[] places = new MotionEvent.PointerCoords[n];
		for (Map.Entry<Integer, float[]> e : where.entrySet()) {
			who[i] = new MotionEvent.PointerProperties();
			who[i].id = e.getKey();
			places[i] = new MotionEvent.PointerCoords();
			places[i].x = e.getValue()[0];
			places[i].y = e.getValue()[1];
			if (e.getKey() == id) at = i;
			i++;
		}
		long t = SystemClock.uptimeMillis();
		boolean several = action == MotionEvent.ACTION_POINTER_DOWN || action == MotionEvent.ACTION_POINTER_UP;
		MotionEvent e = MotionEvent.obtain(
			t,
			t,
			several ? action | (at << MotionEvent.ACTION_POINTER_INDEX_SHIFT) : action,
			n,
			who,
			places,
			0,
			0,
			1,
			1,
			0,
			0,
			0,
			0
		);
		v.dispatchTouchEvent(e);
		e.recycle();
	}

	/** What was made quicker still answers as it did. */
	@Test
	public void theQuickAnswersAreTheSame() {
		for (int c = 1; c < 0x3000; c++) {
			String s = "a" + (char) c + "b";
			String slow = Normalizer.normalize(s.toLowerCase(Locale.ROOT), Normalizer.Form.NFD)
				.replaceAll("\\p{M}", "")
				.replace("œ", "oe")
				.replace("æ", "ae");
			Assert.assertEquals(Integer.toHexString(c), slow, Words.fold(s));
		}
		for (int c : new int[] { 0xff000000, 0xffffffff, 0xff14171a, 0xff6cb6ff, 0xff0a0b0c }) {
			double l = 0;
			double[] w = { .0722, .7152, .2126 };
			for (int i = 0; i < 3; i++) {
				double v = ((c >> (i * 8)) & 255) / 255.0;
				l += w[i] * (v <= .04045 ? v / 12.92 : Math.pow((v + .055) / 1.055, 2.4));
			}
			Assert.assertEquals(l, Palette.luminance(c), 1e-12);
		}
	}
}
