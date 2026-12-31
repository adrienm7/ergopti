package keyboard;

import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Rect;
import android.graphics.RectF;
import android.view.View;
import android.view.accessibility.AccessibilityNodeInfo;
import android.view.accessibility.AccessibilityNodeProvider;
import java.util.ArrayList;
import java.util.List;
import org.junit.Assert;
import org.junit.Test;

/**
 * The two ends of the bar: the button that hides the keyboard begins it, the name of the layout ends it, and the buttons
 * between give way when the bar is short of room. A screen reader meets them in that order.
 */
public class BarEndsTest extends Bench {

	private static final Object[][] SCREENS = {
		{ "w320dp-h640dp-port-xhdpi", 640, "narrow" },
		{ "w411dp-h914dp-port-420dpi", 1080, "phone" },
		{ "w914dp-h411dp-land-420dpi", 2400, "side" },
		{ "w840dp-h900dp-xhdpi", 1680, "unfolded" },
	};

	private RectF box(String name) throws Exception {
		return new RectF((RectF) g(name));
	}

	private void open(Object[] screen) throws Exception {
		org.robolectric.RuntimeEnvironment.setQualifiers((String) screen[0]);
		start((Integer) screen[1]);
		v.tips = new ArrayList<Tip>();
		settle();
		v.draw(new Canvas(Bitmap.createBitmap(v.getWidth(), v.getHeight(), Bitmap.Config.ARGB_8888)));
	}

	/** A finger on the very edge of the bar presses the button there, and a screen reader is told that whole height. */
	@Test
	public void theWholeHeightOfTheBarAnswers() throws Exception {
		for (Object[] screen : SCREENS)
			for (boolean top : new boolean[] { true, false }) {
				open(screen);
				String said = screen[2] + (top ? ", top" : ", bottom");
				float dp = k.getResources().getDisplayMetrics().density,
					from = (float) g("barTop"),
					high = (float) g("bar");
				AccessibilityNodeProvider parts = v.getAccessibilityNodeProvider();
				Rect r = new Rect();
				boolean met = false;
				for (int i = 0; parts.createAccessibilityNodeInfo(i) != null; i++) {
					AccessibilityNodeInfo n = parts.createAccessibilityNodeInfo(i);
					if (!"Masquer le clavier".contentEquals(n.getContentDescription())) continue;
					n.getBoundsInParent(r);
					met = true;
					Assert.assertTrue(said + " " + r, r.height() >= 48 * dp - 1);
				}
				Assert.assertTrue(said, met);
				RectF name = box("nameBox");
				float y = top ? from + 1 : from + high - 1;
				ev(android.view.MotionEvent.ACTION_DOWN, name.centerX(), y);
				ev(android.view.MotionEvent.ACTION_UP, name.centerX(), y);
				settle();
				Assert.assertTrue(said + ": the list of layouts opens", fr.getChildCount() > 2 && fr.getChildAt(2) != null);
			}
	}

	/** On a phone on its side, the two arrows of one key would be 17 dp high: they stand side by side. */
	@Test
	public void theArrowsStayLargeEnoughForAFinger() throws Exception {
		org.robolectric.RuntimeEnvironment.setQualifiers("w860dp-h390dp-land-xxhdpi");
		start(2580);
		settle();
		int seen = 0;
		RectF[] two = new RectF[2];
		for (Board.Key q : ((Board) g("board")).keys)
			if (q.kind == Board.ARROW_UP || q.kind == Board.ARROW_DOWN) {
				RectF r = new RectF(q.x, q.y, q.x + q.w, q.y + q.h);
				Assert.assertTrue("" + r, r.height() * (float) g("rowH") >= 24 * 3 && r.width() * (float) g("unit") >= 24 * 3);
				two[q.kind == Board.ARROW_UP ? 0 : 1] = r;
				seen++;
			}
		Assert.assertEquals(2, seen);
		Assert.assertEquals("side by side", two[0].right, two[1].left, .001f);
	}

	/** On a narrow phone, an everyday one, on its side and unfolded: hide at the left end, the layout at the right one. */
	@Test
	public void hideBeginsTheBarAndTheLayoutEndsIt() throws Exception {
		for (Object[] screen : SCREENS) {
			open(screen);
			String said = (String) screen[2];
			float dp = k.getResources().getDisplayMetrics().density;
			shot(fr, "bar_ends_" + said);
			RectF hide = box("hideBox"),
				name = box("nameBox");
			Assert.assertEquals(said, (float) g("barFrom"), hide.left, 1);
			Assert.assertEquals(said, (float) g("barTo"), name.right, 1);
			Assert.assertTrue(said, hide.width() >= 48 * dp && hide.height() >= 38 * dp);
			List<RectF> between = new ArrayList<RectF>();
			for (Object t : (List<?>) g("toolBoxes")) between.add((RectF) t);
			for (String other : new String[] { "gearBox", "worldBox", "quietBox" })
				if (!box(other).isEmpty()) between.add(box(other));
			Assert.assertFalse(said, between.isEmpty());
			for (RectF r : between) {
				Assert.assertTrue(said + ": after hide " + r, r.left >= hide.right);
				Assert.assertTrue(said + ": before the layout " + r, r.right <= name.left);
			}
			// The buttons give way when the bar is short of room, and each keeps the width of a finger.
			for (Object t : (List<?>) g("toolBoxes")) Assert.assertTrue(said, ((RectF) t).width() >= 40 * dp - 1);
			readInOrder(said);
		}
	}

	/** The parts of the bar, as a screen reader goes through them: hide first, the layout last. */
	private void readInOrder(String said) throws Exception {
		AccessibilityNodeProvider n = v.getAccessibilityNodeProvider();
		AccessibilityNodeInfo all = n.createAccessibilityNodeInfo(View.NO_ID);
		java.lang.reflect.Method child = AccessibilityNodeInfo.class.getMethod("getChildId", int.class);
		float keys = (float) g("keysTop");
		List<String> bar = new ArrayList<String>();
		for (int i = 0; i < all.getChildCount(); i++) {
			AccessibilityNodeInfo x = n.createAccessibilityNodeInfo((int) ((long) child.invoke(all, i) >> 32));
			Rect r = new Rect();
			x.getBoundsInParent(r);
			if (r.centerY() < keys) bar.add("" + x.getContentDescription());
		}
		Assert.assertTrue(said + " " + bar, bar.size() > 2);
		Assert.assertEquals(said + " " + bar, KeyboardView.TOOL_NAMES[KeyboardView.HIDE_TOOL], bar.get(0));
		Assert.assertTrue(said + " " + bar, bar.get(bar.size() - 1).startsWith("Disposition : "));
	}
}
