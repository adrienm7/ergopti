package probe;

import android.app.Activity;
import android.appwidget.AppWidgetHost;
import android.appwidget.AppWidgetHostView;
import android.appwidget.AppWidgetManager;
import android.content.BroadcastReceiver;
import android.content.ComponentName;
import android.graphics.drawable.GradientDrawable;
import android.os.Build;
import android.os.Bundle;
import android.util.SizeF;
import android.view.View;
import android.view.ViewGroup;
import android.view.WindowManager;
import android.widget.FrameLayout;
import android.widget.ImageView;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/**
 * A home screen of its own: it holds the widgets of the keyboard as a launcher does, and tells what Android put in
 * each. The shell must first allow it to: « appwidget grantbind ».
 */
public final class Shelf extends Activity {

	/** The number of this home screen among those of the application. */
	private static final int HOST = 1;
	/** The room around a widget, in dp. */
	private static final int GAP = 12;
	/** What stands behind the widgets, as a picture of the user would. */
	private static final int[] SKY = { 0xff2f6f9f, 0xffd9905b };

	private final List<String> names = new ArrayList<String>();
	private final List<AppWidgetHostView> views = new ArrayList<AppWidgetHostView>();
	private AppWidgetHost host;
	private FrameLayout page;
	private BroadcastReceiver answers;

	@Override
	protected void onCreate(Bundle b) {
		super.onCreate(b);
		// A widget is also looked at while the phone is locked.
		if (Build.VERSION.SDK_INT >= 27) setShowWhenLocked(true);
		else getWindow().addFlags(WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED);
		page = new FrameLayout(this);
		page.setFitsSystemWindows(true);
		page.setBackground(new GradientDrawable(GradientDrawable.Orientation.TL_BR, SKY));
		setContentView(page);
		host = new AppWidgetHost(this, HOST);
		// The page made again, at night for instance, begins empty.
		host.deleteHost();
		host.startListening();
		answers = Answers.on(
			this,
			"probe.SHELF",
			new Answers.Source() {
				public String answer(String what) throws Exception {
					if (what.equals("state")) return state().toString();
					if (what.startsWith("show=")) return String.valueOf(show(what.substring(5).split(",")));
					throw new IllegalArgumentException(what);
				}
			}
		);
	}

	@Override
	protected void onDestroy() {
		unregisterReceiver(answers);
		host.stopListening();
		super.onDestroy();
	}

	private int px(float dp) {
		return Math.round(dp * getResources().getDisplayMetrics().density);
	}

	/** Puts as many of these, « name:width:height » in dp, as the screen has room for; how many. */
	private int show(String[] wanted) {
		host.deleteHost();
		page.removeAllViews();
		names.clear();
		views.clear();
		int wide = page.getWidth() - page.getPaddingLeft() - page.getPaddingRight(),
			high = page.getHeight() - page.getPaddingTop() - page.getPaddingBottom(),
			gap = px(GAP),
			x = gap,
			y = gap,
			row = 0;
		for (String one : wanted) {
			String[] f = one.split(":");
			int w = Integer.parseInt(f[1]),
				h = Integer.parseInt(f[2]);
			if (x > gap && x + px(w) > wide) {
				x = gap;
				y += row + gap;
				row = 0;
			}
			if (y + px(h) > high) break;
			add(f[0], w, h, x, y);
			x += px(w) + gap;
			row = Math.max(row, px(h));
		}
		return names.size();
	}

	private void add(String name, int w, int h, int x, int y) {
		AppWidgetManager m = AppWidgetManager.getInstance(this);
		String app = getPackageName().substring(0, getPackageName().lastIndexOf('.'));
		int id = host.allocateAppWidgetId();
		Bundle size = new Bundle();
		size.putInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, w);
		size.putInt(AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH, w);
		size.putInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, h);
		size.putInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, h);
		if (Build.VERSION.SDK_INT >= 31) size.putParcelableArrayList(
			AppWidgetManager.OPTION_APPWIDGET_SIZES,
			new ArrayList<SizeF>(Collections.singletonList(new SizeF(w, h)))
		);
		if (
			!m.bindAppWidgetIdIfAllowed(id, new ComponentName(app, "keyboard.widgets." + name), size)
		) throw new IllegalStateException("Android refuses the widget " + name);
		AppWidgetHostView v = host.createView(this, id, m.getAppWidgetInfo(id));
		v.setPadding(0, 0, 0, 0);
		FrameLayout.LayoutParams at = new FrameLayout.LayoutParams(px(w), px(h));
		at.leftMargin = x;
		at.topMargin = y;
		page.addView(v, at);
		names.add(name);
		views.add(v);
	}

	// ----- What Android put in them -----

	private JSONArray state() throws JSONException {
		JSONArray all = new JSONArray();
		for (int i = 0; i < names.size(); i++) {
			JSONObject o = new JSONObject()
				.put("name", names.get(i))
				.put("place", place(views.get(i)))
				.put("drawn", false)
				.put("says", "")
				.put("touched", new JSONArray());
			for (int k = 0; k < views.get(i).getChildCount(); k++) read(views.get(i).getChildAt(k), o);
			all.put(o);
		}
		return all;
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

	/** Whether there is a picture, what a screen reader says first, and where a finger does something. */
	private static void read(View v, JSONObject o) throws JSONException {
		if (!v.isShown()) return;
		if (v instanceof ImageView && ((ImageView) v).getDrawable() != null && v.getWidth() > 0) o.put("drawn", true);
		if (v.getContentDescription() != null && o.getString("says").isEmpty()) o.put(
			"says",
			v.getContentDescription().toString()
		);
		if (v.hasOnClickListeners()) o.getJSONArray("touched").put(place(v));
		if (v instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) v).getChildCount(); i++) read(
			((ViewGroup) v).getChildAt(i),
			o
		);
	}
}
