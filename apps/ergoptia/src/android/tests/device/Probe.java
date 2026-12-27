package probe;

import android.app.Instrumentation;
import android.content.Context;
import android.graphics.Insets;
import android.graphics.Point;
import android.graphics.Rect;
import android.os.Build;
import android.os.Bundle;
import android.view.Display;
import android.view.View;
import android.view.ViewGroup;
import android.view.WindowInsets;
import android.view.WindowManager;
import android.view.accessibility.AccessibilityNodeInfo;
import android.view.accessibility.AccessibilityNodeProvider;
import java.lang.reflect.Field;
import java.util.List;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/**
 * Runs inside the process of the keyboard, on a real Android, and tells what the system put in the keyboard's own
 * window: its insets, its views and the places of the keys. It can also hide what Android draws there, to learn what
 * works before the keyboard does it.
 */
public final class Probe extends Instrumentation {

	/** The frame Android adds to the window of a keyboard to draw its arrow and its globe. */
	private static final String BAR = "android.inputmethodservice.navigationbar.NavigationBarFrame";

	@Override
	public void onCreate(Bundle b) {
		super.onCreate(b);
		Answers.on(
			getTargetContext(),
			"probe.KEYBOARD",
			new Answers.Source() {
				public String answer(String what) throws Exception {
					return Probe.this.answer(what);
				}
			}
		);
	}

	private String answer(String what) throws Exception {
		View window = keyboard();
		if (window == null) return "null";
		if (what.equals("state")) return state(window).toString();
		if (what.equals("hide-caption")) window.getWindowInsetsController().hide(WindowInsets.Type.captionBar());
		else if (what.equals("show-caption")) window.getWindowInsetsController().show(WindowInsets.Type.captionBar());
		else if (what.equals("hide-bar") || what.equals("show-bar")) {
			View bar = find(window, BAR);
			if (bar == null) return "no " + BAR;
			bar.setVisibility(what.equals("hide-bar") ? View.GONE : View.VISIBLE);
		} else throw new IllegalArgumentException(what);
		return "done";
	}

	/** The window of the keyboard, or null while Android has made none. */
	private static View keyboard() throws Exception {
		for (View v : windows()) {
			ViewGroup.LayoutParams p = v.getLayoutParams();
			if (
				p instanceof WindowManager.LayoutParams &&
				((WindowManager.LayoutParams) p).type == WindowManager.LayoutParams.TYPE_INPUT_METHOD
			) return v;
		}
		return null;
	}

	@SuppressWarnings("unchecked")
	private static List<View> windows() throws Exception {
		if (Build.VERSION.SDK_INT >= 29) return android.view.inspector.WindowInspector.getGlobalWindowViews();
		Class<?> all = Class.forName("android.view.WindowManagerGlobal");
		Field views = all.getDeclaredField("mViews");
		views.setAccessible(true);
		return (List<View>) views.get(all.getMethod("getInstance").invoke(null));
	}

	private static View find(View v, String name) {
		if (v.getClass().getName().equals(name)) return v;
		if (v instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) v).getChildCount(); i++) {
			View found = find(((ViewGroup) v).getChildAt(i), name);
			if (found != null) return found;
		}
		return null;
	}

	private JSONObject state(View window) throws JSONException {
		Display d = ((WindowManager) getTargetContext().getSystemService(Context.WINDOW_SERVICE)).getDefaultDisplay();
		Point whole = new Point(),
			usable = new Point();
		d.getRealSize(whole);
		d.getSize(usable);
		JSONArray keys = new JSONArray();
		JSONObject tree = tree(window, keys);
		View bar = find(window, BAR);
		return new JSONObject()
			.put("api", Build.VERSION.SDK_INT)
			.put("density", window.getResources().getDisplayMetrics().density)
			.put("screen", new JSONArray().put(whole.x).put(whole.y))
			.put("usable", new JSONArray().put(usable.x).put(usable.y))
			.put("shown", window.getWindowVisibility() == View.VISIBLE && window.isShown())
			.put("window", place(window))
			.put("insets", insets(window.getRootWindowInsets()))
			.put("barFrame", bar == null ? "absent" : bar.isShown() ? "shown" : "hidden")
			.put("keys", keys)
			.put("tree", tree);
	}

	private static JSONObject insets(WindowInsets w) throws JSONException {
		JSONObject o = new JSONObject();
		if (w == null) return o;
		if (Build.VERSION.SDK_INT < 30) return o.put(
			"systemWindow",
			sides(
				w.getSystemWindowInsetLeft(),
				w.getSystemWindowInsetTop(),
				w.getSystemWindowInsetRight(),
				w.getSystemWindowInsetBottom()
			)
		);
		put(o, w, "navigationBars", WindowInsets.Type.navigationBars());
		put(o, w, "captionBar", WindowInsets.Type.captionBar());
		put(o, w, "statusBars", WindowInsets.Type.statusBars());
		put(o, w, "displayCutout", WindowInsets.Type.displayCutout());
		put(o, w, "systemGestures", WindowInsets.Type.systemGestures());
		put(o, w, "mandatorySystemGestures", WindowInsets.Type.mandatorySystemGestures());
		put(o, w, "tappableElement", WindowInsets.Type.tappableElement());
		return o;
	}

	private static void put(JSONObject o, WindowInsets w, String name, int type) throws JSONException {
		Insets i = w.getInsets(type);
		o.put(name, sides(i.left, i.top, i.right, i.bottom).put("visible", w.isVisible(type)));
	}

	private static JSONObject sides(int left, int top, int right, int bottom) throws JSONException {
		return new JSONObject().put("left", left).put("top", top).put("right", right).put("bottom", bottom);
	}

	private static JSONArray place(View v) {
		int[] at = new int[2];
		v.getLocationOnScreen(at);
		return new JSONArray()
			.put(at[0])
			.put(at[1])
			.put(at[0] + v.getWidth())
			.put(at[1] + v.getHeight());
	}

	/** Every view, with the keys, which are drawn and not views, taken from what a screen reader gets. */
	private static JSONObject tree(View v, JSONArray keys) throws JSONException {
		JSONObject o = new JSONObject()
			.put("class", v.getClass().getName())
			.put("place", place(v))
			.put("shown", v.isShown());
		if (v.getContentDescription() != null) o.put("says", v.getContentDescription().toString());
		AccessibilityNodeProvider parts = v.isShown() ? v.getAccessibilityNodeProvider() : null;
		if (parts != null) for (int id = 0; ; id++) {
			AccessibilityNodeInfo n = parts.createAccessibilityNodeInfo(id);
			if (n == null) break;
			Rect r = new Rect();
			n.getBoundsInScreen(r);
			keys.put(
				new JSONObject()
					.put("says", String.valueOf(n.getContentDescription()))
					.put("place", new JSONArray().put(r.left).put(r.top).put(r.right).put(r.bottom))
			);
		}
		if (v instanceof ViewGroup) {
			JSONArray inside = new JSONArray();
			for (int i = 0; i < ((ViewGroup) v).getChildCount(); i++) inside.put(tree(((ViewGroup) v).getChildAt(i), keys));
			o.put("inside", inside);
		}
		return o;
	}
}
