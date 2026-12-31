package keyboard;

import android.content.Context;
import android.content.SharedPreferences;
import android.view.View;
import android.view.ViewGroup;
import android.view.ViewTreeObserver;
import android.view.inputmethod.InputMethodManager;
import android.widget.LinearLayout;
import android.widget.ScrollView;

/**
 * The drawing of the keyboard under the settings. It never stands with the real one: the button closes that one first,
 * and a field that is touched closes the drawing. It is never cut either: where it would leave too little of the page, it
 * stands at its end and scrolls with it.
 */
final class DrawnKeys implements ViewTreeObserver.OnGlobalFocusChangeListener, ViewTreeObserver.OnGlobalLayoutListener {

	/** Whether our own keyboard is on the screen: a tablet showed it without a word to the window under it. */
	private static boolean up;
	/** Draws the settings that are on the screen anew; null without any. */
	private static Runnable seen;

	private final Ui ui;
	private final LinearLayout root;
	private final View keys, button;
	/** What scrolls on the page shown. */
	private ScrollView page;
	/** Whether Android says that a keyboard is open. */
	private boolean covered;
	/** Whether the drawing was just asked for, and is to be brought in sight. */
	private boolean sought;
	/** The height of the drawing under the page: at the end of a narrower one it may be lower, and would come and go. */
	private int need;

	DrawnKeys(Ui ui, LinearLayout root, View keys, View button) {
		this.ui = ui;
		this.root = root;
		this.keys = keys;
		this.button = button;
		Ui.tap(
			button,
			new Act() {
				void run() {
					if (keys.getVisibility() == View.VISIBLE) close();
					else ask();
				}
			}
		);
		root.getViewTreeObserver().addOnGlobalFocusChangeListener(this);
		root.getViewTreeObserver().addOnGlobalLayoutListener(this);
	}

	/** Our keyboard comes or leaves. */
	static void up(boolean is) {
		up = is;
		if (seen != null) seen.run();
	}

	/** The settings come to the screen or leave it. */
	void live(boolean is) {
		seen = is
			? new Runnable() {
					public void run() {
						draw();
					}
				}
			: null;
		draw();
	}

	void covered(boolean is) {
		covered = is;
		draw();
	}

	void on(ScrollView page) {
		this.page = page;
		need = 0;
		draw();
	}

	/** Shows the drawing, once the real keyboard has left. */
	void ask() {
		sought = true;
		// Without its focus a field asks for the keyboard no more, until it is touched.
		root.requestFocus();
		InputMethodManager real = (InputMethodManager) ui.a.getSystemService(Context.INPUT_METHOD_SERVICE);
		real.hideSoftInputFromWindow(root.getWindowToken(), 0);
		set(true);
	}

	private void close() {
		set(false);
	}

	private void set(boolean is) {
		ui.prefs.edit().putBoolean(Reglages.PREVIEW, is).apply();
		draw();
	}

	void draw() {
		boolean is = ui.prefs.getBoolean(Reglages.PREVIEW, false) && !covered && !up;
		keys.setVisibility(is ? View.VISIBLE : View.GONE);
		button.setSelected(is);
		button.setContentDescription(is ? Shared.Texts.DRAWING_HIDE : Shared.Texts.DRAWING_SHOW);
	}

	@Override
	public void onGlobalFocusChanged(View before, View now) {
		if (now != null && now.onCheckIsTextEditor() && keys.getVisibility() == View.VISIBLE) close();
	}

	/** Under the page where both have room, else at its end. */
	@Override
	public void onGlobalLayout() {
		if (keys.getVisibility() != View.VISIBLE) return;
		int room =
			root.getHeight() -
			root.getPaddingTop() -
			root.getPaddingBottom() -
			((View) button.getParent().getParent()).getHeight();
		if (keys.getParent() == root) need = keys.getHeight();
		ViewGroup into = room - need >= ui.px(Shared.Tuning.PAGES_LEAST_ROOM) ? root : (ViewGroup) page.getChildAt(0);
		if (keys.getParent() != into) {
			((ViewGroup) keys.getParent()).removeView(keys);
			into.addView(keys, new LinearLayout.LayoutParams(-1, -2));
			return;
		}
		if (!sought) return;
		sought = false;
		if (into != root) page.scrollTo(0, into.getHeight());
	}
}
