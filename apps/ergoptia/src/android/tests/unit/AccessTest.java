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

	// ----- Without colors -----

	/** Machado, Oliveira and Fernandes (2009), complete protanopia, deuteranopia and tritanopia, then no color at all. */
	static final float[][] EYES = {
		{ .152286f, 1.052583f, -.204868f, .114503f, .786281f, .099216f, -.003882f, -.048116f, 1.051998f },
		{ .367322f, .860646f, -.227968f, .280085f, .672501f, .047413f, -.011820f, .042940f, .968881f },
		{ 1.255528f, -.076749f, -.178779f, -.078411f, .930809f, .147602f, .004733f, .691367f, .303900f },
		{ .2126f, .7152f, .0722f, .2126f, .7152f, .0722f, .2126f, .7152f, .0722f },
	};
	static final String[] EYE_NAMES = { "protanopia", "deuteranopia", "tritanopia", "no color" };

	static double linear(int c) {
		double x = c / 255.0;
		return x <= .04045 ? x / 12.92 : Math.pow((x + .055) / 1.055, 2.4);
	}

	static double luminance(int color, float[] eye) {
		double r = linear(Color.red(color)),
			g = linear(Color.green(color)),
			b = linear(Color.blue(color));
		double[] o = new double[3];
		for (int i = 0; i < 3; i++) o[i] = Math.max(0, Math.min(1, eye[3 * i] * r + eye[3 * i + 1] * g + eye[3 * i + 2] * b));
		return .2126 * o[0] + .7152 * o[1] + .0722 * o[2];
	}

	Bitmap key(int kind) throws Exception {
		Bitmap all = Bitmap.createBitmap(v.getWidth(), v.getHeight(), Bitmap.Config.ARGB_8888);
		v.draw(new Canvas(all));
		RectF r = new RectF();
		java.lang.reflect.Method box = KeyboardView.class.getDeclaredMethod("box", Board.Key.class, RectF.class);
		box.setAccessible(true);
		for (Board.Key q : ((Board) g("board")).keys) if (q.kind == kind) {
			box.invoke(v, q, r);
			break;
		}
		return Bitmap.createBitmap(all, (int) r.left, (int) r.top, (int) r.width(), (int) r.height());
	}

	/** The share of two drawings that differ by at least 3:1 in light, for this eye. */
	static double apart(Bitmap a, Bitmap b, float[] eye) {
		int n = 0,
			all = 0;
		for (int y = 0; y < a.getHeight(); y += 2)
			for (int x = 0; x < a.getWidth(); x += 2) {
				double p = luminance(a.getPixel(x, y), eye),
					q = luminance(b.getPixel(x, y), eye);
				all++;
				if ((Math.max(p, q) + .05) / (Math.min(p, q) + .05) >= 3) n++;
			}
		return (100.0 * n) / all;
	}

	/** Shift and AltGr show that they are off, on for one letter or locked by light or shape, not by color alone. */
	@Test
	public void states() throws Exception {
		open(1170);
		p.edit().putBoolean("caps", false).commit();
		for (String theme : Palette.THEMES)
			for (String style : Dress.STYLES) {
				p.edit().putString("theme", theme).putString("style", style).commit();
				settle();
				for (int kind : new int[] { Board.SHIFT, Board.ALT }) {
					Bitmap[] b = new Bitmap[3];
					for (int i = 0; i < 3; i++) {
						v.shift = kind == Board.SHIFT ? i : 0;
						v.alt = kind == Board.ALT ? i : 0;
						b[i] = key(kind);
					}
					v.shift = v.alt = 0;
					for (int e = 0; e < EYES.length; e++)
						for (int[] two : new int[][] { { 0, 1 }, { 1, 2 }, { 0, 2 } }) {
							double d = apart(b[two[0]], b[two[1]], EYES[e]);
							if (d < 1) faults.add(
								(kind == Board.SHIFT ? "Shift " : "AltGr ") + theme + " " + style + " " + two[0] + "/" + two[1] + " " + EYE_NAMES[e] + String.format(Locale.ROOT, " %.1f %%", d)
							);
						}
				}
			}
		told();
	}
}
