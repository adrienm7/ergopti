package keyboard;

import android.content.*;
import android.graphics.*;
import android.os.*;
import android.text.*;
import android.view.*;
import android.view.inputmethod.*;
import android.widget.*;
import java.io.*;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.*;

/** What TalkBack reads and does. */
public class SpokenTest extends Bench {

	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void spoken() throws Exception {
		start(1170);
		Store.prefs(k).edit().putBoolean("caps", false).putBoolean("words_fr", false).commit();
		ShadowLooper.idleMainLooper();
		v.shift = 0;
		lay();
		shot(fr, "x");
		android.view.accessibility.AccessibilityNodeProvider n = v.getAccessibilityNodeProvider();
		int all = n.createAccessibilityNodeInfo(-1).getChildCount(),
			letter = -1,
			up = -1;
		Assert.assertTrue(all > 45);
		for (int i = 0; i < all; i++) {
			android.view.accessibility.AccessibilityNodeInfo x = n.createAccessibilityNodeInfo(i);
			String s = x.getContentDescription().toString();
			Assert.assertFalse("" + i, s.isEmpty());
			if (s.equals("n")) letter = i;
			if (s.equals("Majuscule")) up = i;
		}
		n.performAction(letter, 16, null);
		eq("n");
		n.performAction(up, 16, null);
		Assert.assertEquals("Majuscule, active", n.createAccessibilityNodeInfo(up).getContentDescription());
		Assert.assertEquals("N majuscule", n.createAccessibilityNodeInfo(letter).getContentDescription());
		Rect r = new Rect();
		n.createAccessibilityNodeInfo(letter).getBoundsInParent(r);
		long t = SystemClock.uptimeMillis();
		for (int a : new int[] { 9, 7, 10 }) v.dispatchHoverEvent(MotionEvent.obtain(t, t, a, r.centerX(), r.centerY(), 0));
		eq("nN");
	}
}
