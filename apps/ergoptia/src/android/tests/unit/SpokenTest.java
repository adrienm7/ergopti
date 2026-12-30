package keyboard;

import android.content.*;
import android.graphics.*;
import android.os.*;
import android.text.*;
import android.view.*;
import android.view.accessibility.*;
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
		Store.prefs(k)
			.edit()
			.putBoolean("caps", false)
			.putBoolean("words_fr", false)
			.putBoolean("words_en", false)
			.commit();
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

	int numbered(String name) {
		AccessibilityNodeProvider n = v.getAccessibilityNodeProvider();
		int all = n.createAccessibilityNodeInfo(View.NO_ID).getChildCount();
		for (int i = 0; i < all; i++) if (
			name.equals("" + n.createAccessibilityNodeInfo(i).getContentDescription())
		) return i;
		throw new AssertionError("no " + name);
	}

	/** After a space the buttons of the bar are a press away, for a finger that cannot slide and for a screen reader. */
	@Test
	@Config(qualifiers = "w840dp-h900dp-xhdpi")
	public void theButtonsBesideTheWordsAreSaidAndPressed() throws Exception {
		start(1680);
		ready();
		final java.util.List<Object> called = new java.util.ArrayList<Object>();
		final KeyboardView.Host real = v.host;
		v.host = (KeyboardView.Host) java.lang.reflect.Proxy.newProxyInstance(
			getClass().getClassLoader(),
			new Class<?>[] { KeyboardView.Host.class },
			(self, m, with) -> {
				boolean button = m.getName().equals("tool") || m.getName().equals("settings");
				if (button) called.add(with == null ? m.getName() : with[0]);
				return button ? null : m.invoke(real, with);
			}
		);
		Store.prefs(k)
			.edit()
			.putBoolean(Web.ON, true)
			.putString(Web.KEY + "giphy", "key")
			.commit();
		v.signs = true;
		after("je veux ");
		lay();
		drawn();
		AccessibilityNodeProvider n = v.getAccessibilityNodeProvider();
		for (String name : new String[] { "GIF et mèmes" })
			n.performAction(numbered(name), AccessibilityNodeInfo.ACTION_CLICK, null);
		android.graphics.RectF gif = (android.graphics.RectF) g("gifBox");
		ev(0, gif.centerX(), gif.centerY());
		ev(1, gif.centerX(), gif.centerY());
		n.performAction(numbered("Boutons de la barre"), AccessibilityNodeInfo.ACTION_CLICK, null);
		lay();
		drawn();
		numbered("Propositions");
		for (String name : new String[] { "Changer de clavier", "Presse-papiers" })
			n.performAction(numbered(name), AccessibilityNodeInfo.ACTION_CLICK, null);
		android.graphics.RectF world = (android.graphics.RectF) g("worldBox");
		ev(0, world.centerX(), world.centerY());
		ev(1, world.centerX(), world.centerY());
		Assert.assertEquals("[9, 9, 11, 4, 11]", called.toString());
	}

	/** What the screen reader holds stays the same key while the suggestions come and go before it. */
	@Test
	public void sameKey() throws Exception {
		start(1170);
		ready();
		Store.prefs(k).edit().putBoolean("caps", false).commit();
		settle();
		v.shift = 0;
		AccessibilityNodeProvider n = v.getAccessibilityNodeProvider();
		drawn();
		int before = v.tips.size(),
			key = numbered("n");
		n.performAction(key, AccessibilityNodeInfo.ACTION_ACCESSIBILITY_FOCUS, null);
		write("bjr");
		drawn();
		Assert.assertNotEquals("the bar changed", before, v.tips.size());
		Assert.assertEquals(key, numbered("n"));
		Assert.assertTrue(n.createAccessibilityNodeInfo(key).isAccessibilityFocused());
		n.performAction(key, AccessibilityNodeInfo.ACTION_CLICK, null);
		eq("bjrn");
	}

	/** Until the bar is drawn again, its places say and do what is seen there, not what comes next. */
	@Test
	public void saidAsDrawn() throws Exception {
		start(1170);
		ready();
		write("bjr");
		drawn();
		Tip seen = v.tips.get(0);
		v.tips = java.util.Collections.singletonList(
			new Tip("", "autre", null) {
				public void run() {
					throw new AssertionError("not on the screen yet");
				}
			}
		);
		int place = numbered("Hotstring : bonjour, touche ★");
		v.getAccessibilityNodeProvider().performAction(place, AccessibilityNodeInfo.ACTION_CLICK, null);
		Assert.assertTrue("" + k.f.e, k.f.e.toString().startsWith(seen.label));
	}

	/** The parts are read as they are seen: the bar, then each row from the left. */
	@Test
	public void readingOrder() throws Exception {
		start(1170);
		ready();
		write("bjr");
		for (String shape : Store.SHAPES) {
			Store.prefs(k).edit().putString("shape", shape).commit();
			settle();
			drawn();
			inOrder(shape);
		}
	}

	void inOrder(String shape) throws Exception {
		AccessibilityNodeProvider n = v.getAccessibilityNodeProvider();
		AccessibilityNodeInfo all = n.createAccessibilityNodeInfo(View.NO_ID);
		java.lang.reflect.Method child = AccessibilityNodeInfo.class.getMethod("getChildId", int.class);
		Rect was = null;
		String said = null;
		for (int i = 0; i < all.getChildCount(); i++) {
			AccessibilityNodeInfo x = n.createAccessibilityNodeInfo((int) ((long) child.invoke(all, i) >> 32));
			Rect r = new Rect();
			x.getBoundsInParent(r);
			String now = "" + x.getContentDescription();
			if (was != null) Assert.assertTrue(
				shape + ": " + said + " " + was + " before " + now + " " + r,
				r.centerY() > was.bottom || (r.left >= was.left && r.bottom > was.top)
			);
			was = r;
			said = now;
		}
	}

	/** A screen reader is told that the keys or the suggestions are others, once for each change. */
	@Test
	public void changesTold() throws Exception {
		start(1170);
		ready();
		new FrameLayout(k).addView(fr); // Android asks the parent of the parent.
		int[] told = { 0 };
		((View) v.getParent()).setAccessibilityDelegate(
			new View.AccessibilityDelegate() {
				@Override
				public boolean onRequestSendAccessibilityEvent(ViewGroup host, View child, AccessibilityEvent e) {
					if (e.getEventType() == AccessibilityEvent.TYPE_WINDOW_CONTENT_CHANGED) told[0]++;
					return false;
				}
			}
		);
		v.shift = 0;
		drawn();
		Assert.assertEquals("nobody listens", 0, told[0]);
		Shadows.shadowOf((AccessibilityManager) k.getSystemService(Context.ACCESSIBILITY_SERVICE)).setEnabled(true);
		drawn();
		int first = told[0];
		drawn();
		Assert.assertEquals("nothing changed", first, told[0]);
		v.shift = 1;
		drawn();
		Assert.assertEquals("capitals", first + 1, told[0]);
	}

	void drawn() {
		v.draw(new Canvas(Bitmap.createBitmap(v.getWidth(), v.getHeight(), Bitmap.Config.ARGB_8888)));
	}
}
