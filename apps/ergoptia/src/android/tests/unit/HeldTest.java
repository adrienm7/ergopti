package keyboard;

import android.app.AlertDialog;
import android.content.DialogInterface;
import android.os.SystemClock;
import android.view.*;
import android.view.accessibility.AccessibilityNodeInfo;
import android.widget.*;
import java.util.*;
import org.junit.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.*;

/** What a long press gives, key by key, and the order of the buttons of the bar. */
@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
public class HeldTest extends Options {

	private Layout layout() throws Exception {
		return (Layout) g("layout");
	}

	/** Holds a key, moves `cells` signs to the right and lets it go. */
	private void hold(String code, int cells) throws Exception {
		float[] xy = at(0, code);
		ev(MotionEvent.ACTION_DOWN, xy[0], xy[1]);
		ShadowLooper.idleMainLooper(KeyboardView.HOLD_MS + 50, java.util.concurrent.TimeUnit.MILLISECONDS);
		if (cells != 0) ev(MotionEvent.ACTION_MOVE, xy[0] + cells * 46 * 3, xy[1]);
		ev(MotionEvent.ACTION_UP, xy[0] + cells * 46 * 3, xy[1]);
	}

	private String key(String letter) throws Exception {
		for (String c : layout().rows.keySet()) if (letter.equals(layout().at(c, 0))) return c;
		throw new AssertionError(letter);
	}

	private String held(String letter, int cells) throws Exception {
		k.f.e.clear();
		v.shift = 0;
		hold(key(letter), cells);
		return k.f.e.toString();
	}

	@Test
	public void chosenSigns() throws Exception {
		open(1170);
		p.edit().putBoolean("caps", false).commit();
		settle(a);
		String usual = held("n", 0);
		Held.choose(p, layout().id, key("n"), "  ñ  .com ñ № ");
		settle(a);
		Assert.assertEquals("ñ .com №", Held.own(p, layout().id, key("n")));
		Assert.assertEquals("ñ", held("n", 0));
		Assert.assertEquals(".com", held("n", 1));
		Assert.assertEquals("№", held("n", 2));
		Assert.assertEquals(
			"[N, Ñ, .com, №]",
			Held.signs(p, layout(), key("n"), "N", java.util.Collections.<String>emptyList()).toString()
		);
		ev(MotionEvent.ACTION_DOWN, at(0, key("n"))[0], at(0, key("n"))[1]);
		ShadowLooper.idleMainLooper(400, java.util.concurrent.TimeUnit.MILLISECONDS);
		v.invalidate();
		shot(fr, "held");
		ev(MotionEvent.ACTION_UP, at(0, key("n"))[0], at(0, key("n"))[1]);
		Held.choose(p, layout().id, key("n"), "");
		Assert.assertEquals("nothing but the letter: a long press writes it", "n", held("n", 0));
		Held.choose(p, layout().id, key("n"), null);
		Assert.assertFalse(p.contains(Held.KEYS + layout().id));
		Assert.assertEquals(usual, held("n", 0));
	}

	/** Off, the places never move; on, what is picked comes first. */
	@Test
	public void byUse() throws Exception {
		open(1170);
		p.edit().putBoolean("caps", false).commit();
		settle(a);
		Assert.assertFalse(p.getBoolean(HeldUses.ON, false));
		String third = held("o", 2);
		Assert.assertFalse(p.contains(HeldUses.COUNTS));
		Assert.assertEquals(third, held("o", 2));
		p.edit().putBoolean(HeldUses.ON, true).commit();
		settle(a);
		Assert.assertEquals(third, held("o", 2));
		Assert.assertEquals("picked once, it comes first", third, held("o", 0));
		Assert.assertFalse("it stays on the phone", Backup.write(k).contains(HeldUses.COUNTS));
		// The signs chosen for a key follow their use as well, and a capital follows its letter.
		Held.choose(p, layout().id, key("n"), "ñ ń ņ");
		settle(a);
		Assert.assertEquals("ņ", held("n", 2));
		Assert.assertEquals("ņ", held("n", 0));
		Assert.assertEquals(
			"[N, Ņ, Ñ, Ń]",
			HeldUses.sorted(p, Held.signs(p, layout(), key("n"), "N", java.util.Collections.<String>emptyList())).toString()
		);
	}

	@Test
	public void lines() throws Exception {
		open(1170);
		a.show(Reglages.HELD);
		settle(a);
		View root = a.getWindow().getDecorView();
		shot(root, "held_page");
		a.edit(key("e"));
		AlertDialog d = dialog();
		EditText t = (EditText) named(d.getWindow().getDecorView(), "Signes de l’appui long");
		Assert.assertTrue("" + t.getText(), ("" + t.getText()).contains("é"));
		t.setText("ē ę");
		d.getButton(DialogInterface.BUTTON_POSITIVE).performClick();
		settle(a);
		Assert.assertNotNull(says(root, "ē ę"));
		press(root, "Remettre toutes les touches d’origine");
		Assert.assertEquals(0, Held.changed(p, layout().id));
	}

	// ----- The buttons of the bar -----

	private Sorted list(View w) {
		if (w instanceof Sorted) return (Sorted) w;
		if (w instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) w).getChildCount(); i++) {
			Sorted s = list(((ViewGroup) w).getChildAt(i));
			if (s != null) return s;
		}
		return null;
	}

	private String order() {
		return Arrays.toString(Tools.order(p));
	}

	private View handle(int i) {
		a.show(Reglages.BAR);
		settle(a);
		return ((ViewGroup) list(a.getWindow().getDecorView()).getChildAt(i)).getChildAt(0);
	}

	private void drag(View h, float by, int end) {
		int[] xy = new int[2];
		h.getLocationOnScreen(xy);
		long t = SystemClock.uptimeMillis();
		float x = xy[0] + 10,
			y = xy[1] + 10;
		int[] what = { MotionEvent.ACTION_DOWN, MotionEvent.ACTION_MOVE, MotionEvent.ACTION_MOVE, end };
		for (int i = 0; i < what.length; i++) {
			MotionEvent e = MotionEvent.obtain(t, t + i * 20, what[i], x, y + (by * Math.min(i, 2)) / 2, 0);
			e.offsetLocation(-xy[0], -xy[1]);
			h.dispatchTouchEvent(e);
			e.recycle();
		}
	}

	@Test
	public void dragged() throws Exception {
		open(1170);
		String usual = order();
		View h = handle(0);
		int row = ((View) h.getParent()).getHeight();
		drag(h, row * 2.2f, MotionEvent.ACTION_CANCEL);
		Assert.assertEquals("let go by Android, nothing moves", usual, order());
		drag(handle(0), row * 2.2f, MotionEvent.ACTION_UP);
		settle(a);
		Assert.assertEquals("[9, 10, 8, 0, 1, 2, 3, 4, 5, 6, 7]", order());
		drag(handle(2), -row * 9f, MotionEvent.ACTION_UP);
		settle(a);
		Assert.assertEquals(usual, order());
		shot(a.getWindow().getDecorView(), "bar_order");
	}

	/** The same by pressing the handle, and for a screen reader; the bar follows. */
	@Test
	public void movedWithoutDrag() throws Exception {
		open(1170);
		drag(handle(0), 0, MotionEvent.ACTION_UP);
		settle(a);
		ListView l = dialog().getListView();
		l.performItemClick(l.getAdapter().getView(3, null, l), 3, 3);
		settle(a);
		Assert.assertEquals("[9, 10, 0, 1, 2, 3, 4, 5, 6, 7, 8]", order());
		AccessibilityNodeInfo n = handle(0).createAccessibilityNodeInfo();
		List<String> said = new ArrayList<>();
		int down = 0;
		for (AccessibilityNodeInfo.AccessibilityAction x : n.getActionList())
			if (x.getLabel() != null) {
				said.add("" + x.getLabel());
				down = x.getId();
			}
		Assert.assertEquals("the first one goes down only", "[Descendre]", said.toString());
		Assert.assertTrue(handle(0).performAccessibilityAction(down, null));
		Assert.assertEquals("[10, 9, 0, 1, 2, 3, 4, 5, 6, 7, 8]", order());
		// Without the button that leaves the text alone, the bar has room for all of them.
		p.edit().putBoolean(KeyboardView.QUIET, false).putString(Tools.ORDER, "6,4,4,99,x").commit();
		Assert.assertEquals("what is no button is skipped", "[6, 4, 8, 9, 10, 0, 1, 2, 3, 5, 7]", order());
		k.f.e.clear();
		k.onStartInputView(k.i, false);
		settle();
		v.draw(new android.graphics.Canvas(sheet()));
		Assert.assertEquals("[6, 4, 8, 10]", g("tools").toString());
		press(a.getWindow().getDecorView(), "Remettre l’ordre d’origine");
		Assert.assertFalse(p.contains(Tools.ORDER));
	}

	/** A row carried to the edge of the page makes it scroll, and still lands under the finger. */
	@Test
	public void scrolledWhileCarried() throws Exception {
		open(1170);
		View h = handle(0);
		View page = h;
		while (!(page instanceof ScrollView)) page = (View) page.getParent();
		int[] top = new int[2],
			xy = new int[2];
		page.scrollTo(0, 0);
		h.getLocationOnScreen(xy);
		page.getLocationOnScreen(top);
		// Taken in the middle of the page, wherever its settings put the row.
		page.scrollTo(0, xy[1] - top[1] - page.getHeight() / 2);
		h.getLocationOnScreen(xy);
		int start = page.getScrollY();
		long t = SystemClock.uptimeMillis();
		float far = top[1] + page.getHeight() - 5 - xy[1];
		for (int i = 0; i < 2; i++) {
			MotionEvent e = MotionEvent.obtain(
				t,
				t,
				i == 0 ? MotionEvent.ACTION_DOWN : MotionEvent.ACTION_MOVE,
				xy[0],
				xy[1] + i * far,
				0
			);
			e.offsetLocation(-xy[0], -xy[1]);
			h.dispatchTouchEvent(e);
			e.recycle();
		}
		ShadowLooper.idleMainLooper(200, java.util.concurrent.TimeUnit.MILLISECONDS);
		Assert.assertTrue("scrolled: " + page.getScrollY(), page.getScrollY() > start);
		MotionEvent e = MotionEvent.obtain(t, t, MotionEvent.ACTION_CANCEL, 0, 0, 0);
		h.dispatchTouchEvent(e);
		e.recycle();
		int at = page.getScrollY();
		ShadowLooper.idleMainLooper(200, java.util.concurrent.TimeUnit.MILLISECONDS);
		Assert.assertEquals("it stops with the finger", at, page.getScrollY());
	}

	/** One key goes back to its own signs from its window. */
	@Test
	public void oneKeyBack() throws Exception {
		open(1170);
		Held.choose(p, layout().id, key("e"), "ē");
		a.show(Reglages.HELD);
		a.edit(key("e"));
		AlertDialog d = dialog();
		Assert.assertEquals("ē", "" + ((EditText) named(d.getWindow().getDecorView(), "Signes de l’appui long")).getText());
		d.getButton(DialogInterface.BUTTON_NEUTRAL).performClick();
		settle(a);
		Assert.assertNull(Held.own(p, layout().id, key("e")));
	}
}
