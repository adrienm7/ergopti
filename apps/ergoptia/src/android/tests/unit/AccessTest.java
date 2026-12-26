package keyboard;

import android.graphics.*;
import android.view.*;
import android.view.accessibility.AccessibilityNodeInfo;
import android.widget.*;
import java.util.*;
import org.junit.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.*;

/** What a person who does not see, sees no color, or presses with a switch meets: names, roles, states, sizes and shapes. */
@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
public class AccessTest extends Options {

	/** The side of what a finger presses, in dp (WCAG 2.2 and Android). */
	static final float TARGET = 48;

	final Set<String> faults = new TreeSet<>();

	static String name(View w) {
		if (w.getContentDescription() != null && w.getContentDescription().length() > 0) return "" + w.getContentDescription();
		return words(w).replace("null", "").trim();
	}

	/** Holds what a finger or a switch reaches in this view to its size, its name and its role. */
	void audit(String where, View w) {
		audit(where, w, false);
	}

	/** @param inside Whether something around it does the same when it is pressed, as the row of a switch. */
	private void audit(String where, View w, boolean inside) {
		if (w.getVisibility() != View.VISIBLE || w instanceof KeyboardView) return;
		boolean pressed = w.isClickable() && (w.hasOnClickListeners() || w instanceof SeekBar || w instanceof EditText || w instanceof Button);
		if (pressed && !inside && w.getWidth() > 0) {
			float dp = w.getResources().getDisplayMetrics().density;
			AccessibilityNodeInfo n = AccessibilityNodeInfo.obtain();
			w.onInitializeAccessibilityNodeInfo(n);
			if (w.getAccessibilityDelegate() != null) w.getAccessibilityDelegate().onInitializeAccessibilityNodeInfo(w, n);
			String who = where + " « " + name(w) + " »";
			if (name(w).isEmpty() && !(w instanceof EditText)) faults.add(who + " has no name");
			if (w.getWidth() < TARGET * dp - 1 || w.getHeight() < TARGET * dp - 1) faults.add(
				who + " is " + Math.round(w.getWidth() / dp) + " x " + Math.round(w.getHeight() / dp) + " dp"
			);
			if (!w.isFocusable()) faults.add(who + " is out of reach of a switch");
			String role = "" + n.getClassName();
			if (role.endsWith("LinearLayout") || role.endsWith("FrameLayout") || role.endsWith("TextView") || role.endsWith(".View")) faults.add(
				who + " has no role: " + role
			);
		}
		if (w instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) w).getChildCount(); i++) audit(where, ((ViewGroup) w).getChildAt(i), inside || pressed);
	}

	void told() {
		Assert.assertEquals("", String.join("\n", faults));
	}

	@Test
	public void settings() throws Exception {
		open(1170);
		p.edit().putString("theme", "custom").putString("back", "image").putString("last", "ergopti,azerty").commit();
		for (int i = Reglages.MENU; i < Reglages.PAGES.length; i++) {
			a.show(i);
			settle(a);
			audit(i < 0 ? "Menu" : Reglages.PAGES[i], ((ViewGroup) a.findViewById(android.R.id.content)).getChildAt(0));
		}
		told();
	}

	@Test
	public void pages() throws Exception {
		open(1170);
		Clips c = (Clips) f(k, "clips");
		c.add("un texte");
		c.add("https://ergopti.fr");
		k.clips();
		settle();
		audit("Copies", fr.getChildAt(2));
		k.emojis();
		settle();
		audit("Emojis", fr.getChildAt(2));
		k.list();
		settle();
		audit("Dispositions", fr.getChildAt(2));
		told();
	}

	/** Every part of the keyboard says what it is; those that are on or chosen say it too. */
	@Test
	public void keys() throws Exception {
		open(1170);
		p.edit().putBoolean("caps", false).commit();
		settle();
		Set<String> off = said();
		v.shift = 1;
		Set<String> on = said();
		v.shift = 2;
		Set<String> locked = said();
		v.shift = 0;
		v.alt = 1;
		Set<String> alt = said();
		v.alt = 0;
		Assert.assertNotEquals(off, on);
		Assert.assertNotEquals("locked is not once", on, locked);
		Assert.assertNotEquals(off, alt);
		for (String s : off) if (s.trim().isEmpty() || s.matches(".*[\\uE000-\\uF8FF].*")) faults.add("a key says « " + s + " »");
		told();
	}

	Set<String> said() {
		v.draw(new Canvas(sheet()));
		android.view.accessibility.AccessibilityNodeProvider n = v.getAccessibilityNodeProvider();
		Set<String> l = new LinkedHashSet<>();
		int all = n.createAccessibilityNodeInfo(View.NO_ID).getChildCount();
		for (int i = 0; i < all; i++) l.add("" + n.createAccessibilityNodeInfo(i).getContentDescription());
		return l;
	}
}
