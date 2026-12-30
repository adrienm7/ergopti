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
