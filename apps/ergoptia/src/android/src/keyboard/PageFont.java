package keyboard;

import android.app.Activity;
import android.content.SharedPreferences;
import android.graphics.Typeface;
import android.graphics.fonts.FontStyle;
import android.os.Build;
import android.view.*;
import android.view.inspector.WindowInspector;
import android.widget.TextView;
import java.util.*;

/**
 * Writes the pages of the app in the font of the keys, when the user asks for it. The pages build their lines as they
 * go, so the font is put on what each layout brings, and the font a text had comes back once the setting is off.
 */
final class PageFont
	implements
		ViewTreeObserver.OnGlobalLayoutListener,
		ViewTreeObserver.OnWindowFocusChangeListener,
		SharedPreferences.OnSharedPreferenceChangeListener
{

	static final String ON = "pageFont";
	/** The tag of a text that shows a font of its own. */
	static final Object OWN = new Object();

	private final View root;
	private final SharedPreferences prefs;
	/** The font each text had before this one. */
	private final Map<TextView, Typeface> before = new WeakHashMap<TextView, Typeface>();
	private final Set<View> windows = Collections.newSetFromMap(new WeakHashMap<View, Boolean>());

	private PageFont(View root) {
		this.root = root;
		prefs = Store.prefs(root.getContext());
	}

	/** Follows the setting for as long as this page lives. */
	static PageFont follow(Activity a) {
		PageFont f = new PageFont(a.getWindow().getDecorView());
		f.watch(f.root);
		f.root.getViewTreeObserver().addOnWindowFocusChangeListener(f);
		// Android holds this listener weakly: the page keeps it.
		f.prefs.registerOnSharedPreferenceChangeListener(f);
		return f;
	}

	private void watch(View window) {
		if (!windows.add(window)) return;
		window.getViewTreeObserver().addOnGlobalLayoutListener(this);
		dress(window);
	}

	@Override
	public void onGlobalLayout() {
		for (View w : new ArrayList<View>(windows)) dress(w);
	}

	/** A dialog takes the focus of the page. Before Android 10, no app can find it, and it keeps the font of Android. */
	@Override
	public void onWindowFocusChanged(boolean focused) {
		if (focused || Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return;
		for (View w : WindowInspector.getGlobalWindowViews()) watch(w);
	}

	@Override
	public void onSharedPreferenceChanged(SharedPreferences p, String key) {
		onGlobalLayout();
	}

	private void dress(View v) {
		boolean on = prefs.getBoolean(ON, Shared.Defaults.PAGE_FONT);
		if (!on && before.isEmpty()) return;
		Typeface family = on ? Fonts.family(v.getContext(), prefs.getString(Fonts.FONT, Shared.Defaults.FONT)) : null;
		dress(v, family, on && prefs.getBoolean("heavy", Shared.Defaults.HEAVY), on ? Fonts.space(prefs) : 0);
	}

	/** Puts this font on every text of a view, or what each had when there is none. */
	private void dress(View v, Typeface family, boolean heavy, float space) {
		if (v instanceof ViewGroup) {
			ViewGroup g = (ViewGroup) v;
			for (int i = 0; i < g.getChildCount(); i++) dress(g.getChildAt(i), family, heavy, space);
			return;
		}
		if (!(v instanceof TextView) || v.getTag() == OWN) return;
		TextView t = (TextView) v;
		if (family == null) {
			if (!before.containsKey(t)) return;
			t.setTypeface(before.remove(t));
			t.setLetterSpacing(space);
			return;
		}
		if (!before.containsKey(t)) before.put(t, t.getTypeface());
		Typeface next = Typeface.create(family, heavy || bold(before.get(t)) ? Typeface.BOLD : Typeface.NORMAL);
		if (!next.equals(t.getTypeface())) t.setTypeface(next);
		if (t.getLetterSpacing() != space) t.setLetterSpacing(space);
	}

	private static boolean bold(Typeface t) {
		return (
			t != null &&
			(t.isBold() || (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P && t.getWeight() >= FontStyle.FONT_WEIGHT_MEDIUM))
		);
	}
}
