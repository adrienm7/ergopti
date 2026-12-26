package keyboard;

import android.graphics.*;
import android.view.*;
import android.view.accessibility.AccessibilityNodeInfo;
import android.widget.*;
import java.util.*;
import java.util.List;
import org.junit.*;
import org.robolectric.RuntimeEnvironment;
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

	static Bitmap drawn(View w) {
		Bitmap b = Bitmap.createBitmap(w.getWidth(), w.getHeight(), Bitmap.Config.ARGB_8888);
		w.draw(new Canvas(b));
		return b;
	}

	/** A part as it is seen: over what its group draws behind it. */
	static Bitmap part(View w) {
		return Bitmap.createBitmap(drawn((View) w.getParent()), w.getLeft(), w.getTop(), w.getWidth(), w.getHeight());
	}

	/** The part of this name, chosen or not. */
	static View again(View w, String part) {
		if (w.hasOnClickListeners() && name(w).replace(", choisi", "").equals(part)) return w;
		if (w instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) w).getChildCount(); i++) {
			View found = again(((ViewGroup) w).getChildAt(i), part);
			if (found != null) return found;
		}
		return null;
	}

	/** The groups of this view in which one part is chosen among several that a finger presses. */
	static void groups(View w, List<ViewGroup> to) {
		if (!(w instanceof ViewGroup) || w.getVisibility() != View.VISIBLE) return;
		ViewGroup g = (ViewGroup) w;
		int on = 0,
			pressed = 0;
		for (int i = 0; i < g.getChildCount(); i++) {
			if (g.getChildAt(i).isSelected()) on++;
			if (g.getChildAt(i).hasOnClickListeners()) pressed++;
		}
		if (on == 1 && pressed > 1 && g.getWidth() > 0) to.add(g);
		for (int i = 0; i < g.getChildCount(); i++) groups(g.getChildAt(i), to);
	}

	/** Holds the chosen part of each group to look another way, for every eye, once another part is chosen. */
	int choices(String where, java.util.function.Supplier<View> all) {
		for (int n = 0; ; n++) {
			List<ViewGroup> l = new ArrayList<>();
			groups(all.get(), l);
			if (n >= l.size()) return n;
			ViewGroup g = l.get(n);
			View was = null,
				next = null;
			for (int i = 0; i < g.getChildCount(); i++) {
				View c = g.getChildAt(i);
				if (c.isSelected()) was = c;
				else if (next == null && c.hasOnClickListeners()) next = c;
			}
			String part = name(was).replace(", choisi", ""),
				who = where + " « " + part + " »";
			Bitmap on = part(was);
			next.performClick();
			settle();
			View then = was.isSelected() ? again(all.get(), part) : was; // Marked where it stands, or on a page made anew.
			if (then == null || then.isSelected()) throw new AssertionError(who + " is still chosen or gone");
			Bitmap off = part(then);
			if (on.getWidth() != off.getWidth() || on.getHeight() != off.getHeight()) continue; // Its size tells it.
			for (int e = 0; e < EYES.length; e++) {
				double d = apart(on, off, EYES[e]);
				if (d < 1) faults.add(who + " " + EYE_NAMES[e] + String.format(Locale.ROOT, " %.1f %%", d));
			}
		}
	}

	/** A page of the settings opened anew, as a choice of theme starts them again. */
	View opened(int i) {
		a = page();
		a.show(i);
		settle(a);
		return ((ViewGroup) a.findViewById(android.R.id.content)).getChildAt(0);
	}

	/** What is chosen among several shows it by light or shape: the tabs of the keyboard and the choices of the settings. */
	@Test
	public void chosen() throws Exception {
		open(1170);
		Web.Net net = Web.net;
		Web.net = (address, most) -> {
			throw new java.io.IOException("no network in the tests");
		};
		int tabs = 0,
			choices = 0;
		for (String theme : Palette.THEMES) {
			p.edit().putString("theme", theme).putBoolean(Web.ON, true).putString(Web.KEY + "giphy", "none").commit();
			settle();
			k.emojis();
			settle();
			tabs += choices("Emojis " + theme, () -> fr.getChildAt(2));
			((Clips) f(k, "clips")).add("un texte");
			((Clips) f(k, "clips")).add("https://ergopti.fr");
			k.clips();
			settle();
			again(fr.getChildAt(2), "Aujourd’hui").performClick();
			settle();
			tabs += choices("Copies " + theme, () -> fr.getChildAt(2));
			k.list();
			settle();
			tabs += choices("Dispositions " + theme, () -> fr.getChildAt(2));
			k.tool(9);
			settle();
			tabs += choices("GIF " + theme, () -> fr.getChildAt(2));
		}
		for (String night : new String[] { "notnight", "night" }) {
			RuntimeEnvironment.setQualifiers("+" + night);
			for (int i = 0; i < Reglages.PAGES.length; i++) {
				int n = i;
				choices += choices(Reglages.PAGES[i] + " " + night, () -> opened(n));
			}
		}
		Web.net = net;
		Assert.assertEquals("tabs seen", 5 * Palette.THEMES.length, tabs);
		Assert.assertTrue("choices seen: " + choices, choices > 1);
		told();
	}

	/** The accents of a held key show by light which one the finger is on. */
	@Test
	public void accents() throws Exception {
		open(1170);
		RectF e = new RectF();
		java.lang.reflect.Method box = KeyboardView.class.getDeclaredMethod("box", Board.Key.class, RectF.class);
		box.setAccessible(true);
		for (String theme : Palette.THEMES) {
			p.edit().putString("theme", theme).commit();
			settle();
			String code = null;
			for (String c : ((Layout) g("layout")).rows.keySet()) if ("e".equals(((Layout) g("layout")).at(c, 0))) code = c;
			for (Board.Key q : ((Board) g("board")).keys) if (code.equals(q.code)) box.invoke(v, q, e);
			ev(MotionEvent.ACTION_DOWN, e.centerX(), e.centerY());
			ShadowLooper.idleMainLooper(1, java.util.concurrent.TimeUnit.SECONDS);
			Bitmap one = drawn(v);
			ev(MotionEvent.ACTION_MOVE, e.centerX() + 46 * v.getResources().getDisplayMetrics().density, e.centerY());
			Bitmap other = drawn(v);
			Object finger = ((Map<?, ?>) g("fingers")).values().iterator().next();
			java.lang.reflect.Field place = finger.getClass().getDeclaredField("pop");
			place.setAccessible(true);
			RectF pop = (RectF) place.get(finger);
			int x = (int) pop.left,
				y = (int) pop.top,
				w = (int) pop.width(),
				h = (int) pop.height();
			for (int i = 0; i < EYES.length; i++) {
				double d = apart(Bitmap.createBitmap(one, x, y, w, h), Bitmap.createBitmap(other, x, y, w, h), EYES[i]);
				if (d < 5) faults.add(theme + " " + EYE_NAMES[i] + String.format(Locale.ROOT, " %.1f %%", d));
			}
			ev(MotionEvent.ACTION_CANCEL, e.centerX(), e.centerY());
		}
		told();
	}
}
