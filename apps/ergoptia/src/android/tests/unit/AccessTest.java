package keyboard;

import android.content.SharedPreferences;
import android.graphics.*;
import android.view.*;
import android.view.accessibility.AccessibilityNodeInfo;
import android.widget.*;
import java.util.*;
import java.util.List;
import org.json.*;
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
		if (w.getContentDescription() != null && w.getContentDescription().length() > 0) return (
			"" + w.getContentDescription()
		);
		return words(w).replace("null", "").trim();
	}

	/** Holds what a finger or a switch reaches in this view to its size, its name and its role. */
	void audit(String where, View w) {
		audit(where, w, false);
	}

	/** @param inside Whether something around it does the same when it is pressed, as the row of a switch. */
	private void audit(String where, View w, boolean inside) {
		if (w.getVisibility() != View.VISIBLE || w instanceof KeyboardView) return;
		boolean pressed =
			w.isClickable() &&
			(w.hasOnClickListeners() || w instanceof SeekBar || w instanceof EditText || w instanceof Button);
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
			if (
				role.endsWith("LinearLayout") ||
				role.endsWith("FrameLayout") ||
				role.endsWith("TextView") ||
				role.endsWith(".View")
			) faults.add(who + " has no role: " + role);
		}
		if (w instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) w).getChildCount(); i++) audit(
			where,
			((ViewGroup) w).getChildAt(i),
			inside || pressed
		);
	}

	/** Whether a part of this text is missing on the screen. */
	private static boolean cut(TextView t) {
		android.text.Layout l = t.getLayout();
		if (l == null || t instanceof EditText) return false;
		for (int i = 0; i < l.getLineCount(); i++) if (l.getEllipsisCount(i) > 0) return true;
		return l.getHeight() > t.getHeight() - t.getPaddingTop() - t.getPaddingBottom() + 3;
	}

	/** Holds every text of this view to 7:1 on what is drawn behind it, and to be seen whole. */
	void reads(String where, View all) {
		if (all.getWidth() == 0 || all.getHeight() == 0) return;
		reads(where, all, drawn(all), 0, 0);
	}

	private void reads(String where, View w, Bitmap all, int x, int y) {
		if (w.getVisibility() != View.VISIBLE || w instanceof KeyboardView) return;
		// A tile of a theme is drawn in the colors of that theme, which have their own test.
		if (w instanceof TextView && ((TextView) w).length() > 0 && !(w instanceof ThemeTile)) {
			TextView t = (TextView) w;
			int ink = t.getCurrentTextColor(),
				behind = behind(all, new Rect(x, y, x + w.getWidth(), y + w.getHeight()), ink);
			double c = behind == 0 ? Palette.TEXT : Palette.contrast(ink, behind);
			// A sign alone is no text: 3:1 is asked of it.
			double least = t.getText().toString().matches(".*[\\p{L}\\p{N}].*") ? Palette.TEXT : Shared.Look.CONTRAST_EDGE;
			if (cut(t)) faults.add(where + " « " + t.getText() + " » is cut");
			if (c < least - .05) faults.add(where + " « " + t.getText() + " »" + String.format(Locale.ROOT, " %.1f:1", c));
		}
		if (w instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) w).getChildCount(); i++) {
			View c = ((ViewGroup) w).getChildAt(i);
			reads(where, c, all, x + c.getLeft() - w.getScrollX(), y + c.getTop() - w.getScrollY());
		}
	}

	/** The color seen most in this area apart from the text, or 0 when the area is not all in sight. */
	private static int behind(Bitmap all, Rect r, int ink) {
		if (r.isEmpty() || !new Rect(0, 0, all.getWidth(), all.getHeight()).contains(r)) return 0;
		Map<Integer, Integer> seen = new HashMap<>();
		for (int i = r.left; i < r.right; i += 3) for (int j = r.top; j < r.bottom; j += 3) seen.merge(
			all.getPixel(i, j),
			1,
			Integer::sum
		);
		seen.remove(ink);
		if (seen.isEmpty()) return 0;
		int most = Collections.max(seen.entrySet(), Map.Entry.comparingByValue()).getKey();
		return Color.alpha(most) == 255 ? most : 0;
	}

	void told() {
		Assert.assertEquals("", String.join("\n", faults));
	}

	/** Every page of the settings, on a phone of this width. */
	private void everyPage(int width) throws Exception {
		open(width);
		p.edit().putString("theme", "custom").putString("back", "image").putString("last", "ergopti,azerty").commit();
		for (int i = Reglages.MENU; i < Reglages.PAGES.length; i++) {
			a.show(i);
			settle(a);
			String where = i < 0 ? "Menu" : Reglages.PAGES[i];
			audit(where, ((ViewGroup) a.findViewById(android.R.id.content)).getChildAt(0));
			java.lang.reflect.Field body = Reglages.class.getDeclaredField("body");
			body.setAccessible(true);
			reads(where, (View) body.get(a));
		}
		told();
	}

	@Test
	public void settings() throws Exception {
		everyPage(1170);
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void settingsByNight() throws Exception {
		everyPage(1170);
	}

	/** The narrowest phone still sold: nothing a finger presses shrinks to fit. */
	@Test
	@Config(qualifiers = "w320dp-h560dp-notnight-xhdpi")
	public void settingsOfANarrowPhone() throws Exception {
		everyPage(640);
	}

	/** Letters twice as large leave every part its size. */
	@Test
	public void settingsInLargeText() throws Exception {
		RuntimeEnvironment.setFontScale(2);
		everyPage(1170);
	}

	/** Every window a line of the settings opens. */
	@Test
	public void windows() throws Exception {
		open(1170);
		int opened = 0;
		for (int i = 0; i < Reglages.PAGES.length; i++) {
			a.show(i);
			settle(a);
			for (int n = 0; n < body().size(); n++) {
				View w = body().get(n);
				if (w instanceof SeekBar || inside(w) != null) continue;
				String where = Reglages.PAGES[i] + " / " + words(w);
				w.performClick();
				settle(a);
				android.app.AlertDialog d = dialog();
				if (d != null) {
					opened++;
					View all = d.getWindow().getDecorView();
					all.measure(
						View.MeasureSpec.makeMeasureSpec(WINDOW, View.MeasureSpec.EXACTLY),
						View.MeasureSpec.makeMeasureSpec(2 * WINDOW, View.MeasureSpec.AT_MOST)
					);
					all.layout(0, 0, all.getMeasuredWidth(), all.getMeasuredHeight());
					audit(where, all);
					reads(where, all);
					d.dismiss();
				}
				a.show(i);
				settle(a);
			}
		}
		Assert.assertTrue("windows seen: " + opened, opened > 100);
		told();
	}

	private static final int WINDOW = 1050;

	@Test
	public void pages() throws Exception {
		everyPanel();
	}

	@Test
	public void pagesInLargeText() throws Exception {
		RuntimeEnvironment.setFontScale(2);
		everyPanel();
	}

	/** One page of the keyboard: its parts, then its texts. */
	private void panel(String where) {
		settle();
		audit(where, fr.getChildAt(2));
		reads(where, fr.getChildAt(2));
	}

	private void everyPanel() throws Exception {
		open(1170);
		Clips c = (Clips) f(k, "clips");
		c.add("un texte");
		c.add("https://ergopti.fr");
		k.clips();
		panel("Copies");
		k.emojis();
		panel("Emojis");
		k.list();
		panel("Dispositions");
		k.list();
		Web.Net net = Web.net;
		Web.net = (address, most) -> {
			throw new java.io.IOException("no network in the tests");
		};
		p.edit()
			.putBoolean(Web.ON, true)
			.putString(Web.KEY + "giphy", "none")
			.commit();
		k.tool(9);
		panel("GIF");
		Web.net = net;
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
		for (String s : off)
			if (s.trim().isEmpty() || s.matches(".*[\\uE000-\\uF8FF].*")) faults.add("a key says « " + s + " »");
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

	/** This copy of the eyes answers the cases every system replays. */
	@Test
	public void eyes() throws Exception {
		JSONArray seen = Eyes.SHARED.getJSONArray("seen"),
			pairs = Eyes.SHARED.getJSONArray("contrasts");
		Assert.assertTrue(seen.length() > 0 && pairs.length() > 0);
		for (Eyes eye : Eyes.values()) {
			for (int i = 0; i < seen.length(); i++) {
				JSONObject one = seen.getJSONObject(i);
				Assert.assertEquals(
					one + " " + eye,
					Color.parseColor(one.getString(eye.id())),
					eye.seen(Color.parseColor(one.getString("color")))
				);
			}
			for (int i = 0; i < pairs.length(); i++) {
				JSONObject two = pairs.getJSONObject(i);
				double told = eye.contrast(Color.parseColor(two.getString("a")), Color.parseColor(two.getString("b")));
				Assert.assertEquals(two + " " + eye, two.getDouble(eye.id()), told, .01);
			}
		}
	}

	Bitmap key(int kind) throws Exception {
		Bitmap all = Bitmap.createBitmap(v.getWidth(), v.getHeight(), Bitmap.Config.ARGB_8888);
		v.draw(new Canvas(all));
		RectF r = new RectF();
		java.lang.reflect.Method box = KeyboardView.class.getDeclaredMethod("box", Board.Key.class, RectF.class);
		box.setAccessible(true);
		for (Board.Key q : ((Board) g("board")).keys)
			if (q.kind == kind) {
				box.invoke(v, q, r);
				break;
			}
		return Bitmap.createBitmap(all, (int) r.left, (int) r.top, (int) r.width(), (int) r.height());
	}

	/** The share of two drawings that differ by at least 3:1 in light, for this eye. */
	static double apart(Bitmap a, Bitmap b, Eyes eye) {
		int n = 0,
			all = 0;
		for (int y = 0; y < a.getHeight(); y += 2) for (int x = 0; x < a.getWidth(); x += 2) {
			all++;
			if (eye.contrast(a.getPixel(x, y), b.getPixel(x, y)) >= Shared.Look.CONTRAST_EDGE) n++;
		}
		return (100.0 * n) / all;
	}

	/** Shift and AltGr show that they are off, on for one letter or locked by light or shape, not by color alone. */
	@Test
	public void states() throws Exception {
		open(1170);
		p.edit().putBoolean("caps", false).commit();
		List<String> themes = new ArrayList<>(Arrays.asList(Palette.THEMES));
		themes.addAll(Arrays.asList(Palette.READY));
		for (String theme : themes)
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
					for (Eyes eye : Eyes.values())
						for (int[] two : new int[][] {
							{ 0, 1 },
							{ 1, 2 },
							{ 0, 2 },
						}) {
							double d = apart(b[two[0]], b[two[1]], eye);
							if (d < 1) faults.add(
								(kind == Board.SHIFT ? "Shift " : "AltGr ") +
									theme +
									" " +
									style +
									" " +
									two[0] +
									"/" +
									two[1] +
									" " +
									eye.id() +
									String.format(Locale.ROOT, " %.1f %%", d)
							);
						}
				}
			}
		told();
	}

	/** The bar alone, with this word offered. */
	private Bitmap offered(boolean sure) throws Exception {
		Tip word = new Tip("", "maison", null) {
			public void run() {}
		};
		word.sure = sure;
		v.tips = new ArrayList<Tip>(Arrays.asList(word));
		v.rebuild();
		v.invalidate();
		RectF bar = new RectF(0, (float) g("barTop"), v.getWidth(), (float) g("barTop") + (float) g("bar"));
		return Bitmap.createBitmap(drawn(v), 0, (int) bar.top, (int) bar.width(), (int) bar.height());
	}

	/** Which parts of the bar differ, for the smallest thing that must: a sign on one button. */
	private void differs(String what, Bitmap a, Bitmap b, double least) {
		for (Eyes eye : Eyes.values()) {
			double d = apart(a, b, eye);
			if (d < least) faults.add(what + " " + eye.id() + String.format(Locale.ROOT, " %.2f %%", d));
		}
	}

	/** What Space will correct is no mere suggestion, and the text left alone shows it, for every eye. */
	@Test
	public void corrections() throws Exception {
		open(1170);
		// All the usual buttons leave the one that turns the corrections off no room at rest on this phone.
		p.edit()
			.putBoolean("tool" + KeyboardView.STAND_TOOL, false)
			.commit();
		List<String> themes = new ArrayList<>(Arrays.asList(Palette.THEMES));
		themes.addAll(Arrays.asList(Palette.READY));
		for (String theme : themes)
			for (String style : Dress.STYLES) {
				p.edit().putString("theme", theme).putString("style", style).putBoolean(KeyboardView.QUIET, true).commit();
				settle();
				Bitmap plain = offered(false);
				// The sign of Space is a line as wide as a letter: it is little of the whole bar.
				differs("correction " + theme + " " + style, plain, offered(true), .3);
				v.tips = new ArrayList<Tip>();
				v.quiet = false;
				v.rebuild();
				drawn(v);
				RectF box = (RectF) g("quietBox");
				Assert.assertFalse(theme, box.isEmpty());
				Bitmap[] two = new Bitmap[2];
				for (int i = 0; i < 2; i++) {
					v.quiet = i == 1;
					v.rebuild();
					Bitmap all = drawn(v);
					two[i] = Bitmap.createBitmap(all, (int) box.left, (int) box.top, (int) box.width(), (int) box.height());
				}
				v.quiet = false;
				differs("left alone " + theme + " " + style, two[0], two[1], 1);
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
			for (Eyes eye : Eyes.values()) {
				double d = apart(on, off, eye);
				if (d < 1) faults.add(who + " " + eye.id() + String.format(Locale.ROOT, " %.1f %%", d));
			}
		}
	}

	/** A menu of the list of layouts, opened again when a choice has closed it. */
	View opened(String menu) {
		View list = fr.getChildAt(2);
		View open = shownMenu(list);
		if (open == null) starting(list, menu).performClick();
		settle();
		return shownMenu(list);
	}

	static View shownMenu(View w) {
		if (w instanceof ClipMenu) return w;
		if (w instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) w).getChildCount(); i++) {
			View found = shownMenu(((ViewGroup) w).getChildAt(i));
			if (found != null) return found;
		}
		return null;
	}

	/** The button whose name starts so. */
	static View starting(View w, String name) {
		if (w.hasOnClickListeners() && name(w).startsWith(name)) return w;
		if (w instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) w).getChildCount(); i++) {
			View found = starting(((ViewGroup) w).getChildAt(i), name);
			if (found != null) return found;
		}
		return null;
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
			p.edit()
				.putString("theme", theme)
				.putBoolean(Web.ON, true)
				.putString(Web.KEY + "giphy", "none")
				.commit();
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
			tabs += choices("Filtre " + theme, () -> opened("Filtrer : "));
			k.list();
			k.list();
			settle();
			tabs += choices("Tri " + theme, () -> opened("Trier : "));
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
			for (Eyes eye : Eyes.values()) {
				double d = apart(Bitmap.createBitmap(one, x, y, w, h), Bitmap.createBitmap(other, x, y, w, h), eye);
				if (d < 5) faults.add(theme + " " + eye.id() + String.format(Locale.ROOT, " %.1f %%", d));
			}
			ev(MotionEvent.ACTION_CANCEL, e.centerX(), e.centerY());
		}
		told();
	}

	// ----- Whatever the colors -----

	/** The best a text can do on this color: 7:1, or what black or white gives on a color of middle light. */
	static double best(int on) {
		return Math.min(Palette.TEXT, Math.max(Palette.contrast(Color.BLACK, on), Palette.contrast(Color.WHITE, on)));
	}

	/** Whatever colors the user picks, what is written on the keys reads and what is drawn on them stands out. */
	@Test
	public void ownColors() throws Exception {
		p = Store.prefs(RuntimeEnvironment.getApplication());
		Random r = new Random(7);
		Map<String, Integer> worst = new TreeMap<>();
		Map<String, String> example = new TreeMap<>();
		int all = 2000;
		for (int n = 0; n < all; n++) {
			SharedPreferences.Editor e = p.edit().clear().putString("theme", "custom");
			StringBuilder set = new StringBuilder();
			for (String key : new String[] { "cBack", "cKey", "cHot", "cFn", "cText", "cEnter" }) {
				if (key.length() > 4 && key.charAt(1) != 'B' && r.nextBoolean()) continue;
				int c = 0xff000000 | r.nextInt(1 << 24);
				e.putInt(key, c);
				set.append(key).append(' ').append(Integer.toHexString(c)).append(' ');
			}
			e.commit();
			Palette q = Palette.of(RuntimeEnvironment.getApplication());
			Map<String, double[]> pairs = new LinkedHashMap<>();
			pairs.put("a letter", new double[] { Palette.contrast(q.ink, q.key), best(q.key) });
			pairs.put("a letter kept on", new double[] { Palette.contrast(q.onInk, q.ink), best(q.ink) });
			pairs.put("the name of the layout", new double[] { Palette.contrast(q.specialInk, q.special), best(q.special) });
			pairs.put("the corner of a key", new double[] { Palette.contrast(q.dim, q.key), Palette.SIGN });
			pairs.put("a dead key", new double[] { Palette.contrast(q.mark, q.key), Palette.SIGN });
			for (String style : Dress.STYLES)
				for (int kind : new int[] { Board.SHIFT, Board.ENTER, Board.STAR, Board.SPACE })
					for (boolean on : new boolean[] { false, true }) {
						Dress d = Dress.of(style, q, kind, .5f, on);
						pairs.put(style + " " + kind + (on ? " on" : ""), new double[] {
							Palette.contrast(d.ink, d.fill),
							Palette.SIGN,
						});
					}
			for (Map.Entry<String, double[]> x : pairs.entrySet())
				if (x.getValue()[0] < x.getValue()[1] - .05) {
					worst.merge(x.getKey(), 1, Integer::sum);
					example.putIfAbsent(
						x.getKey(),
						String.format(Locale.ROOT, "%.1f for %.1f: %s", x.getValue()[0], x.getValue()[1], set)
					);
				}
		}
		for (String s : worst.keySet()) faults.add(s + ": " + worst.get(s) + " of " + all + ", " + example.get(s));
		told();
	}

	/** The letter of a key reads while a finger is on it, and so does the one shown above it. */
	@Test
	public void underTheFinger() throws Exception {
		open(1170);
		for (int[] set : new int[][] {
			{ 0xffbb0f17, 0xffa37734, 0xff7d984a },
			{ BLACK, 0xff8a8a8a, 0xff9a9a9a },
			{ 0xfff0f0f0, 0xffffffff, 0xffc0c0c0 },
		}) {
			p.edit()
				.putString("theme", "custom")
				.putInt("cBack", set[0])
				.putInt("cKey", set[1])
				.putInt("cText", set[2])
				.putBoolean("bubble", true)
				.commit();
			settle();
			String code = null;
			for (String c : ((Layout) g("layout")).rows.keySet()) if ("e".equals(((Layout) g("layout")).at(c, 0))) code = c;
			float[] at = at(Board.CHAR, code);
			float d = v.getResources().getDisplayMetrics().density;
			ev(MotionEvent.ACTION_DOWN, at[0], at[1]);
			Bitmap all = drawn(v);
			ev(MotionEvent.ACTION_CANCEL, at[0], at[1]);
			int side = (int) (14 * d);
			for (int up : new int[] { 0, 1 }) {
				int y = (int) (at[1] - up * ((float) g("rowH") / 2 + 33 * d));
				int fill = all.getPixel((int) at[0] - side, y - side / 2);
				double most = 1;
				for (int i = -side; i < side; i++) for (int j = -side; j < side; j++) most = Math.max(
					most,
					Palette.contrast(fill, all.getPixel((int) at[0] + i, y + j))
				);
				if (most < best(fill) - .1) faults.add(
					(up == 1 ? "above " : "on ") +
						Integer.toHexString(set[1]) +
						String.format(Locale.ROOT, " %.1f for %.1f", most, best(fill))
				);
			}
		}
		told();
	}

	/** With the animations of Android off, the tabs of the emojis are at once where they go. */
	@Test
	public void nothingGlides() throws Exception {
		open(1170);
		java.lang.reflect.Method scale = android.animation.ValueAnimator.class.getDeclaredMethod(
			"setDurationScale",
			float.class
		);
		scale.setAccessible(true);
		scale.invoke(null, 0f);
		try {
			k.emojis();
			settle();
			List<ViewGroup> tabs = new ArrayList<>();
			groups(fr.getChildAt(2), tabs);
			HorizontalScrollView bar = (HorizontalScrollView) tabs.get(0).getParent();
			java.lang.reflect.Method scrolled = Emojis.class.getDeclaredMethod("scrolled", int.class);
			scrolled.setAccessible(true);
			java.lang.reflect.Field rows = Emojis.class.getDeclaredField("rows");
			rows.setAccessible(true);
			int last = ((android.widget.Adapter) rows.get(fr.getChildAt(2))).getCount() - 1;
			Assert.assertEquals(0, bar.getScrollX());
			// Just after another move Android jumps by itself.
			ShadowLooper.idleMainLooper(1, java.util.concurrent.TimeUnit.SECONDS);
			scrolled.invoke(fr.getChildAt(2), last);
			Assert.assertEquals(tabs.get(0).getWidth() - bar.getWidth(), bar.getScrollX());
		} finally {
			scale.invoke(null, 1f);
		}
	}

	/** The border that contrasts stands out at 3:1 from the background, around every part and on every theme. */
	@Test
	public void strongEdges() throws Exception {
		open(1170);
		Random r = new Random(11);
		for (int n = 0; n < Palette.THEMES.length + 500; n++) {
			boolean own = n >= Palette.THEMES.length;
			String theme = own ? "custom" : Palette.THEMES[n];
			SharedPreferences.Editor e = p.edit().putString("theme", theme).putString(Palette.EDGE, "strong");
			if (own) for (String key : new String[] { "cBack", "cKey", "cHot", "cFn", "cEnter" })
				e.putInt(key, BLACK | r.nextInt(1 << 24));
			e.commit();
			Palette q = Palette.of(k);
			for (int fill : new int[] { q.key, q.special, q.enter, q.accent, q.pale, q.vivid, Palette.clear(q.key, 90) }) {
				int line = q.edge(fill);
				if (Palette.contrast(line, q.back) < 3) faults.add(
					theme + " " + Integer.toHexString(fill) + String.format(Locale.ROOT, " %.2f", Palette.contrast(line, q.back))
				);
				if (line >>> 24 != 255) faults.add(theme + " is seen through");
			}
			Assert.assertTrue("a line is there", q.edge > 0);
		}
		told();
	}

	/** Android's texts of high contrast bring that border, unless the user picked another one. */
	@Test
	public void strongEdgesByThemselves() throws Exception {
		open(1170);
		p.edit().putString("theme", "dark").commit();
		int usual = Palette.of(k).edge(v.colors.key);
		android.provider.Settings.Secure.putInt(k.getContentResolver(), "high_text_contrast_enabled", 1);
		int strong = Palette.of(k).edge(v.colors.key);
		Assert.assertTrue(Palette.contrast(usual, v.colors.back) < 3);
		Assert.assertTrue(Palette.contrast(strong, v.colors.back) >= 3);
		k.onFinishInputView(false);
		k.onStartInputView(k.i, false);
		Assert.assertEquals("the keyboard follows when it opens again", strong, v.colors.edge(v.colors.key));
		p.edit().putString(Palette.EDGE, "none").commit();
		Assert.assertEquals(0, Palette.of(k).edge);
		p.edit().putString(Palette.EDGE, "darker").commit();
		Assert.assertTrue(Palette.contrast(Palette.of(k).edge(v.colors.key), v.colors.key) < 3);
	}

	private static final int BLACK = 0xff000000;
}
