package keyboard;

import android.content.SharedPreferences;
import android.graphics.RectF;
import android.os.SystemClock;
import android.view.MotionEvent;
import android.view.View;
import java.nio.file.Files;
import java.nio.file.Paths;
import java.util.ArrayList;
import java.util.Iterator;
import java.util.List;
import org.json.JSONArray;
import org.json.JSONObject;
import org.junit.Assert;
import org.junit.Before;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.RuntimeEnvironment;
import org.robolectric.annotation.Config;
import org.robolectric.annotation.GraphicsMode;
import org.robolectric.shadows.ShadowLooper;

/** The block that edits a text: its places by the cases iOS replays too (EditBlockTests.swift), and what its keys do. */
@RunWith(RobolectricTestRunner.class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = 34, qualifiers = "w390dp-h860dp-night-480dpi")
public class EditBlockTest {

	private static final int WIDTH = 390,
		HEIGHT = 220;
	private final List<String> done = new ArrayList<String>();
	private SharedPreferences p;
	private EditBlockView v;
	private float dp;

	@Before
	public void begin() {
		p = Store.prefs(RuntimeEnvironment.getApplication());
	}

	private static JSONObject cases() throws Exception {
		return new JSONObject(
			new String(
				Files.readAllBytes(
					Paths.get(
						System.getProperty("ergopti.packages") +
							"/features/touch-keyboard/tests/common/unit/edit_block_vectors.json"
					)
				),
				"UTF-8"
			)
		);
	}

	@Test
	public void theSharedPlaces() throws Exception {
		JSONArray cases = cases().getJSONArray("cases");
		Assert.assertTrue(cases.length() >= 15);
		for (int i = 0; i < cases.length(); i++) {
			JSONObject x = cases.getJSONObject(i),
				own = x.getJSONObject("settings"),
				keys = x.getJSONObject("keys");
			SharedPreferences.Editor e = p.edit().clear();
			for (Iterator<String> it = own.keys(); it.hasNext(); ) {
				String k = it.next();
				if (k.equals("mirror")) e.putBoolean(EditBlock.MIRROR, true);
				else e.putString(
					k.equals("style") ? EditBlock.STYLE : k.equals("look") ? k : EditBlock.KEY + k,
					own.getString(k)
				);
			}
			e.commit();
			EditBlock b = new EditBlock(p, x.getInt("width"), x.getInt("height"));
			Assert.assertEquals(x.getString("name"), keys.length(), b.places.size());
			for (EditBlock.Place k : b.places) {
				String where = x.getString("name") + ", " + k.id;
				JSONArray said = keys.getJSONArray(k.id);
				Assert.assertEquals(where, said.getString(0), k.does);
				Assert.assertEquals(where, said.getString(1), b.ground(k));
				float[] box = { k.box.left, k.box.top, k.box.width(), k.box.height() };
				for (int n = 0; n < box.length; n++) Assert.assertEquals(where, said.getDouble(n + 2), box[n], .02);
			}
			JSONArray taps = x.getJSONArray("taps");
			for (int n = 0; n < taps.length(); n++) {
				JSONArray t = taps.getJSONArray(n);
				EditBlock.Place k = b.at((float) t.getDouble(0), (float) t.getDouble(1));
				Assert.assertEquals(x.getString("name") + " " + t, t.getString(2), k == null ? "" : k.id);
			}
		}
	}

	@Test
	public void theSharedSlides() throws Exception {
		JSONArray slides = cases().getJSONArray("slides");
		Assert.assertTrue(slides.length() >= 7);
		for (int i = 0; i < slides.length(); i++) {
			JSONObject x = slides.getJSONObject(i);
			JSONArray moves = x.getJSONArray("moves"),
				does = x.getJSONArray("does");
			Trackpad t = new Trackpad(0, 0, 0, 1, x.getBoolean("far"));
			for (int n = 0; n < moves.length(); n++) {
				JSONArray m = moves.getJSONArray(n);
				float to = m.getInt(0),
					down = m.getInt(1);
				String said = "";
				if (t.goes(to, down)) {
					t.to(to, down, m.getInt(2));
					said = t.lines != 0 ? "lines " + t.lines : "letters " + t.letters;
				}
				Assert.assertEquals(x.getString("name") + " " + n, does.getString(n), said);
			}
		}
	}

	// ----- The keys -----

	private void show(boolean some) {
		v = new EditBlockView(
			RuntimeEnvironment.getApplication(),
			Palette.of(RuntimeEnvironment.getApplication()),
			some,
			new EditBlockView.Host() {
				public void act(String action) {
					done.add(action);
				}

				public void chord(String keys) {
					done.add("keys:" + keys);
				}

				public void letters() {
					done.add("letters");
				}

				public void refused(String why) {
					done.add("refused:" + why);
				}

				public void buzz(int kind) {}
			}
		);
		dp = v.getResources().getDisplayMetrics().density;
		int w = Math.round(WIDTH * dp),
			h = Math.round(HEIGHT * dp);
		v.measure(
			View.MeasureSpec.makeMeasureSpec(w, View.MeasureSpec.EXACTLY),
			View.MeasureSpec.makeMeasureSpec(h, View.MeasureSpec.EXACTLY)
		);
		v.layout(0, 0, w, h);
	}

	private void touch(int what, float x, float y) {
		long now = SystemClock.uptimeMillis();
		MotionEvent e = MotionEvent.obtain(now, now, what, x * dp, y * dp, 0);
		Assert.assertTrue(v.onTouchEvent(e));
		e.recycle();
	}

	private RectF box(String id) {
		for (EditBlock.Place k : new EditBlock(p, WIDTH, HEIGHT).places) if (k.id.equals(id)) return k.box;
		throw new AssertionError(id);
	}

	private void press(String id) {
		touch(MotionEvent.ACTION_DOWN, box(id).centerX(), box(id).centerY());
	}

	private void tap(String id) {
		press(id);
		touch(MotionEvent.ACTION_UP, box(id).centerX(), box(id).centerY());
	}

	private String did() {
		String s = String.join(" ", done);
		done.clear();
		return s;
	}

	private void draw() {
		v.draw(
			new android.graphics.Canvas(
				android.graphics.Bitmap.createBitmap(v.getWidth(), v.getHeight(), android.graphics.Bitmap.Config.ARGB_8888)
			)
		);
	}

	@Test
	public void aTapDoesWhatItsKeySays() {
		show(true);
		for (String id : new String[] { "pad4", "undo", "left1", "top1", "letters" }) tap(id);
		Assert.assertEquals("left undo cut selectword letters", did());
	}

	@Test
	public void theMovesSelectUntilSomethingElseIsDone() {
		show(true);
		tap("select");
		Assert.assertTrue(v.isSelecting());
		draw();
		tap("pad4");
		tap("pad3");
		tap("top2");
		Assert.assertTrue(v.isSelecting());
		tap("left2");
		Assert.assertFalse(v.isSelecting());
		tap("pad4");
		Assert.assertEquals("selectleft selectwordright selectline copy left", did());
		tap("select");
		tap("select");
		Assert.assertFalse(v.isSelecting());
	}

	@Test
	public void aCopyWithoutASelectionSaysWhy() {
		show(false);
		draw();
		tap("left1");
		Assert.assertEquals("refused:" + Shared.EditBlock.TEXTS_EMPTY, did());
		press("left2");
		ShadowLooper.idleMainLooper(2000, java.util.concurrent.TimeUnit.MILLISECONDS);
		touch(MotionEvent.ACTION_CANCEL, 0, 0);
		Assert.assertEquals("", did());
		v.selected(false);
		v.selected(true);
		tap("left1");
		Assert.assertEquals("cut", did());
	}

	@Test
	public void aHeldArrowRepeatsFasterAndFaster() {
		show(false);
		press("pad4");
		ShadowLooper.idleMainLooper(Shared.Defaults.HOLD - 10, java.util.concurrent.TimeUnit.MILLISECONDS);
		Assert.assertEquals("", did());
		ShadowLooper.idleMainLooper(1000, java.util.concurrent.TimeUnit.MILLISECONDS);
		int first = did().split(" ").length;
		ShadowLooper.idleMainLooper(1000, java.util.concurrent.TimeUnit.MILLISECONDS);
		int then = did().split(" ").length;
		Assert.assertTrue(first + " " + then, first > 3 && then > first);
		// Its slide no longer moves the cursor, and its lift does nothing more.
		touch(MotionEvent.ACTION_MOVE, 300, 110);
		touch(MotionEvent.ACTION_UP, 300, 110);
		ShadowLooper.idleMainLooper(1000, java.util.concurrent.TimeUnit.MILLISECONDS);
		Assert.assertEquals("", did());
		// A key that does its work once does not repeat.
		press("top1");
		ShadowLooper.idleMainLooper(2000, java.util.concurrent.TimeUnit.MILLISECONDS);
		touch(MotionEvent.ACTION_UP, box("top1").centerX(), box("top1").centerY());
		Assert.assertEquals("selectword", did());
	}

	@Test
	public void aSlideOnThePadMovesTheCursor() {
		show(false);
		press("select");
		float x = box("select").centerX(),
			y = box("select").centerY();
		touch(MotionEvent.ACTION_MOVE, x + 5, y);
		ShadowLooper.idleMainLooper(2000, java.util.concurrent.TimeUnit.MILLISECONDS);
		Assert.assertEquals("", did());
		touch(MotionEvent.ACTION_MOVE, x - 25, y);
		touch(MotionEvent.ACTION_MOVE, x - 25, y + 30);
		touch(MotionEvent.ACTION_MOVE, x - 25, y - 30);
		touch(MotionEvent.ACTION_MOVE, x + 5, y - 30);
		touch(MotionEvent.ACTION_UP, x, y);
		String all = did();
		Assert.assertTrue(all, all.startsWith("left left linedown lineup") && all.endsWith("right"));
		Assert.assertFalse(v.isSelecting());
		tap("select");
		press("pad4");
		touch(MotionEvent.ACTION_MOVE, box("pad4").centerX(), box("pad4").centerY() - 30);
		touch(MotionEvent.ACTION_UP, 0, 0);
		Assert.assertEquals("selectup", did());
	}

	@Test
	public void aFingerThatLeavesItsKeyDoesNothing() {
		show(true);
		press("left1");
		touch(MotionEvent.ACTION_MOVE, box("left1").centerX() + 1, box("left1").centerY());
		touch(MotionEvent.ACTION_MOVE, box("left3").centerX(), box("left3").centerY());
		touch(MotionEvent.ACTION_MOVE, box("left1").centerX(), box("left1").centerY());
		touch(MotionEvent.ACTION_UP, box("left1").centerX(), box("left1").centerY());
		Assert.assertEquals("", did());
		p.edit()
			.putString(EditBlock.KEY + "top1", Gestes.NONE)
			.commit();
		show(true);
		touch(MotionEvent.ACTION_DOWN, 100, 20);
		touch(MotionEvent.ACTION_MOVE, 101, 20);
		touch(MotionEvent.ACTION_UP, 101, 20);
		Assert.assertEquals("", did());
	}

	@Test
	public void twoThumbsInAHurryLoseNoKey() {
		show(true);
		long now = SystemClock.uptimeMillis();
		MotionEvent.PointerProperties[] who = { new MotionEvent.PointerProperties(), new MotionEvent.PointerProperties() };
		MotionEvent.PointerCoords[] at = { new MotionEvent.PointerCoords(), new MotionEvent.PointerCoords() };
		String[] keys = { "pad4", "right1" };
		for (int i = 0; i < 2; i++) {
			who[i].id = i;
			at[i].x = box(keys[i]).centerX() * dp;
			at[i].y = box(keys[i]).centerY() * dp;
		}
		int second = 1 << MotionEvent.ACTION_POINTER_INDEX_SHIFT;
		int[] steps = {
			MotionEvent.ACTION_DOWN,
			MotionEvent.ACTION_POINTER_DOWN | second,
			MotionEvent.ACTION_POINTER_UP,
			MotionEvent.ACTION_MOVE,
			MotionEvent.ACTION_UP,
		};
		for (int step : steps) {
			boolean both =
				step != MotionEvent.ACTION_DOWN && step != MotionEvent.ACTION_UP && step != MotionEvent.ACTION_MOVE;
			boolean last = step == MotionEvent.ACTION_UP;
			MotionEvent e = MotionEvent.obtain(
				now,
				now,
				step,
				both ? 2 : 1,
				last ? new MotionEvent.PointerProperties[] { who[1] } : who,
				last ? new MotionEvent.PointerCoords[] { at[1] } : at,
				0,
				0,
				1,
				1,
				0,
				0,
				0,
				0
			);
			v.onTouchEvent(e);
			e.recycle();
		}
		Assert.assertEquals("left back", did());
		// Another kind of event is not the block's.
		MotionEvent e = MotionEvent.obtain(now, now, MotionEvent.ACTION_OUTSIDE, 0, 0, 0);
		v.onTouchEvent(e);
		e.recycle();
		Assert.assertEquals("", did());
	}

	@Test
	public void everyStyleDrawsAndSpeaks() {
		String[] styles = new String[Shared.EditBlock.STYLES_ID.length + 1];
		System.arraycopy(Shared.EditBlock.STYLES_ID, 0, styles, 1, styles.length - 1);
		styles[0] = "";
		for (String s : styles) {
			p.edit().putString(EditBlock.STYLE, s).commit();
			show(false);
			draw();
			tap("select");
			press("pad4");
			draw();
			touch(MotionEvent.ACTION_CANCEL, 0, 0);
			android.view.accessibility.AccessibilityNodeProvider all = v.getAccessibilityNodeProvider();
			int n = new EditBlock(p, WIDTH, HEIGHT).places.size();
			List<String> names = new ArrayList<String>();
			for (int i = 0; i < n; i++) names.add("" + all.createAccessibilityNodeInfo(i).getContentDescription());
			Assert.assertNull(all.createAccessibilityNodeInfo(n));
			Assert.assertTrue("" + names, names.contains(Shared.EditBlock.TEXTS_SELECTING));
			Assert.assertTrue("" + names, names.contains(Shared.EditBlock.TEXTS_LETTERS_SAID));
			Assert.assertTrue("" + names, names.contains("Couper. " + Shared.EditBlock.TEXTS_EMPTY));
		}
	}

	@Test
	public void aScreenReaderPressesTheKeys() {
		show(true);
		android.view.accessibility.AccessibilityNodeProvider all = v.getAccessibilityNodeProvider();
		List<EditBlock.Place> places = new EditBlock(p, WIDTH, HEIGHT).places;
		for (int i = 0; i < places.size(); i++) if (places.get(i).id.equals("select") || places.get(i).id.equals("pad4")) {
			String name = "" + all.createAccessibilityNodeInfo(i).getContentDescription();
			Assert.assertFalse(name.isEmpty());
			all.performAction(i, android.view.accessibility.AccessibilityNodeInfo.ACTION_CLICK, null);
		}
		Assert.assertTrue(did().contains("left"));
		long now = SystemClock.uptimeMillis();
		for (int what : new int[] { MotionEvent.ACTION_HOVER_ENTER, MotionEvent.ACTION_HOVER_EXIT }) {
			MotionEvent e = MotionEvent.obtain(now, now, what, 0, 0, 0);
			Assert.assertTrue(v.dispatchHoverEvent(e));
			e.recycle();
		}
		// Before Android has given it a size, there is nothing to say nor to draw.
		EditBlockView empty = new EditBlockView(v.getContext(), Palette.of(v.getContext()), true, null);
		Assert.assertNull(empty.getAccessibilityNodeProvider().createAccessibilityNodeInfo(0));
		empty.draw(new android.graphics.Canvas());
		empty.onDetachedFromWindow();
	}
}
