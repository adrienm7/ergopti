package keyboard;

import android.content.*;
import android.graphics.*;
import android.os.*;
import android.text.*;
import android.view.*;
import android.view.inputmethod.*;
import android.widget.*;
import java.io.*;
import java.util.List;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.*;

/** Themes, colors, drawings and pictures of the keys. */
public class LooksTest extends Bench {

	/** On the picture of a page, a finger or a screen reader asks to change a key, and writes nothing. */
	@Test
	public void aPictureAsksToChangeAKey() throws Exception {
		start(1170);
		v.preview(Mode.now(Store.prefs(k), false));
		tap(Board.CHAR, "KeyA");
		Assert.assertEquals("KeyA", k.edited);
		k.edited = null;
		tap(Board.SHIFT, null);
		Assert.assertNull("only what writes can be changed", k.edited);
		for (int i = 0; k.edited == null; i++) v.getAccessibilityNodeProvider().performAction(
			i,
			android.view.accessibility.AccessibilityNodeInfo.ACTION_CLICK,
			null
		);
		eq("");
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
	public void folded() throws Exception {
		start(1170);
		shot(fr, "folded");
		Store.choose(k, "azerty");
		ShadowLooper.idleMainLooper();
		lay();
		chars("coeur ");
		eq("cœur ");
		shot(fr, "folded_azerty");
		k.list();
		lay();
		ShadowLooper.idleMainLooper();
		lay();
		shot(fr, "list");
		k.list();
		Bitmap b = Bitmap.createBitmap(800, 500, Bitmap.Config.ARGB_8888);
		Canvas c = new Canvas(b);
		Paint q = new Paint();
		q.setShader(new LinearGradient(0, 0, 800, 500, 0xffff8a00, 0xff4b2bd6, Shader.TileMode.CLAMP));
		c.drawPaint(q);
		try (FileOutputStream o = new FileOutputStream(Fond.file(k))) {
			b.compress(Bitmap.CompressFormat.PNG, 100, o);
		}
		Store.prefs(k)
			.edit()
			.putString("theme", "custom")
			.putString("back", "image")
			.putLong("backAt", 5)
			.putInt("solid", 45)
			.putInt("round", 20)
			.putInt("space", 8)
			.commit();
		ShadowLooper.idleMainLooper();
		lay();
		shot(fr, "folded_image");
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void looks() throws Exception {
		start(1170);
		for (String s : KeyboardView.LOOKS) {
			Store.prefs(k).edit().putString("look", s).commit();
			ShadowLooper.idleMainLooper();
			lay();
			shot(fr, "look_" + s);
		}
		Bottom.Cell c = new Bottom.Cell(Bottom.TEXT, 1.3f);
		c.text = "a, b: c|d = €";
		c.label = "moi";
		java.util.List<Bottom.Cell> r = Bottom.parse(Bottom.COMPACT);
		r.add(1, c);
		String w = Bottom.write(r);
		Assert.assertEquals(c.text, Bottom.parse(w).get(1).text);
		r.add(2, new Bottom.Cell("voice", 1));
		r.add(new Bottom.Cell("settings", 1));
		int tall = fr.getHeight();
		Store.prefs(k)
			.edit()
			.putString("look", "relief")
			.putString("rowFold", Bottom.write(r))
			.putBoolean("bar", false)
			.putBoolean("bumps", true)
			.putBoolean("capitals", true)
			.putInt("lines", 14)
			.putString("font", "serif")
			.commit();
		ShadowLooper.idleMainLooper();
		lay();
		Assert.assertTrue(fr.getHeight() < tall);
		shot(fr, "look_own");
		tap(Board.TEXT, c.text);
		eq(c.text);
		at(Board.VOICE, null);
	}

	/** The settings show the keyboard only when the button at the corner asks for it, and remember it. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void preview() throws Exception {
		for (boolean before : new boolean[] { false, true }) {
			Reglages r = Robolectric.buildActivity(
				Reglages.class,
				new android.content.Intent().putExtra(Reglages.PAGE, Reglages.STYLE)
			)
				.setup()
				.get();
			java.lang.reflect.Field frame = Reglages.class.getDeclaredField("frame"),
				peek = Reglages.class.getDeclaredField("peek");
			frame.setAccessible(true);
			peek.setAccessible(true);
			Assert.assertEquals(before ? View.VISIBLE : View.GONE, ((View) frame.get(r)).getVisibility());
			View root = r.findViewById(android.R.id.content);
			root.measure(
				View.MeasureSpec.makeMeasureSpec(1170, View.MeasureSpec.EXACTLY),
				View.MeasureSpec.makeMeasureSpec(2580, View.MeasureSpec.EXACTLY)
			);
			root.layout(0, 0, 1170, 2580);
			shot((android.view.ViewGroup) root, "preview_" + before);
			((View) peek.get(r)).performClick();
			Assert.assertEquals(before ? View.GONE : View.VISIBLE, ((View) frame.get(r)).getVisibility());
			Assert.assertNotNull(((View) peek.get(r)).getContentDescription());
		}
	}

	/** The glow of the star goes slowly from blue to red and back; every style stays readable. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void starStyles() throws Exception {
		start(1170);
		Assert.assertEquals(0, KeyboardView.turn(0, 20), .001f);
		Assert.assertEquals(1, KeyboardView.turn(10000, 20), .001f);
		Assert.assertEquals(0, KeyboardView.turn(20000, 20), .001f);
		for (int t = 0; t < 20000; t += 100) Assert.assertTrue(
			Math.abs(KeyboardView.turn(t + 100, 20) - KeyboardView.turn(t, 20)) < .02f
		);
		Assert.assertEquals(Shared.Look.STARS_ID.length, Dress.STAR_NAMES.length);
		for (String s : Shared.Look.STARS_ID) {
			set(Dress.STAR, s, KeyboardView.GLOW_WHEN, "always");
			for (String theme : new String[] { Palette.theme(Store.prefs(k)), "dark", "light" }) {
				Dress d = Dress.star(s, Dress.STYLES[0], Palette.of(k, theme));
				Assert.assertTrue(s + theme, Palette.contrast(d.ink, d.fill) >= Palette.SIGN);
			}
			shot(fr, "star_" + s);
		}
		// Without a hotstring the star is still and repeats the letter; with one it glows.
		set(Dress.STAR, "shift", KeyboardView.GLOW_WHEN, "useful");
		k.f.e.clear();
		chars("zz");
		Assert.assertEquals(0L, g("readied"));
		shot(fr, "star_rest");
		chars("★");
		eq("zzz");
		k.f.e.clear();
		chars("ct");
		Assert.assertTrue((Long) g("readied") > 0);
		ShadowLooper.idleMainLooper(1, java.util.concurrent.TimeUnit.SECONDS);
		shot(fr, "star_ready");
		chars("★");
		Assert.assertEquals(0L, g("readied"));
		k.f.e.clear();
		chars("ct");
		ShadowLooper.idleMainLooper(4, java.util.concurrent.TimeUnit.SECONDS);
		shot(fr, "star_red");
	}

	/** Enter wears the hue of the theme and stays readable; ★ and what is on keep the accent. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void enterColor() throws Exception {
		start(1170);
		for (String s : Palette.ENTERS) {
			Store.prefs(k).edit().putString(Palette.ENTER, s).commit();
			for (String theme : new String[] { Palette.theme(Store.prefs(k)), "dark", "light" }) {
				Palette p = Palette.of(k, theme);
				Dress d = Dress.of(Dress.STYLES[0], p, Board.ENTER, 1, false);
				Assert.assertTrue(s + theme, Palette.contrast(d.ink, d.fill) >= Palette.SIGN);
				Assert.assertTrue(s + theme, Palette.contrast(d.fill, p.key) >= 1.3);
				Assert.assertEquals(p.deep, Dress.of(Dress.STYLES[0], p, Board.SHIFT, 0, true).fill);
				if (theme.equals("dark") || theme.equals("light") || s.equals("accent")) continue;
				float[] a = new float[3],
					b = new float[3];
				android.graphics.Color.colorToHSV(p.key, a);
				android.graphics.Color.colorToHSV(d.fill, b);
				Assert.assertEquals(s, a[0], b[0], 6);
			}
			ShadowLooper.idleMainLooper();
			lay();
			shot(fr, "enter_" + s);
		}
	}

	/** The line around a key is lighter on a dark theme and darker on a light one, unless the settings say otherwise. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void edges() throws Exception {
		start(1170);
		shot(fr, "edge_dark");
		for (String theme : new String[] { "dark", "light" }) {
			Store.prefs(k).edit().remove(Palette.EDGE).commit();
			Palette p = Palette.of(k, theme);
			boolean dark = theme.equals("dark");
			Assert.assertEquals(Shared.Defaults.EDGE_WIDTH, p.edge);
			Assert.assertEquals(dark, Palette.luminance(p.edge(p.key)) > Palette.luminance(p.key));
			Store.prefs(k)
				.edit()
				.putString(Palette.EDGE, dark ? "darker" : "lighter")
				.commit();
			p = Palette.of(k, theme);
			Assert.assertEquals(dark, Palette.luminance(p.edge(p.special)) < Palette.luminance(p.special));
			Assert.assertEquals(90, p.edge(Palette.clear(p.key, 90)) >>> 24);
			Store.prefs(k).edit().putString(Palette.EDGE, "none").commit();
			Assert.assertEquals(0, Palette.of(k, theme).edge);
		}
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
	public void edgesByDay() throws Exception {
		start(1170);
		Store.prefs(k).edit().putString("theme", "light").commit();
		ShadowLooper.idleMainLooper();
		lay();
		shot(fr, "edge_light");
	}

	@Test
	@Config(qualifiers = "notnight")
	public void colorsDay() throws Exception {
		colors("day ");
	}

	@Test
	@Config(qualifiers = "night")
	public void colorsNight() throws Exception {
		colors("night ");
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
	public void launcherIcon() throws Exception {
		Context c = RuntimeEnvironment.getApplication();
		android.graphics.drawable.AdaptiveIconDrawable icon =
			(android.graphics.drawable.AdaptiveIconDrawable) c.getDrawable(R.mipmap.icon);
		Bitmap b = Bitmap.createBitmap(432, 432, Bitmap.Config.ARGB_8888);
		icon.setBounds(0, 0, 432, 432);
		icon.draw(new Canvas(b));
		try (FileOutputStream o = new FileOutputStream("out/shots/icon.png")) {
			b.compress(Bitmap.CompressFormat.PNG, 100, o);
		}
		int star = b.getPixel(216, 216);
		Assert.assertTrue(Palette.luminance(star) < .1);
		Assert.assertNotEquals(star, b.getPixel(216, 340));
	}

	void dressed(String when) throws Exception {
		start(1170);
		Store.prefs(k).edit().putBoolean("caps", false).commit();
		for (int i = 0; i < 9; i++) {
			Store.prefs(k).edit().putString("theme", Palette.THEMES[i]).commit();
			ShadowLooper.idleMainLooper();
			lay();
			shot(fr, "theme_" + when + "_" + i);
		}
		for (String style : Dress.STYLES) {
			Store.prefs(k).edit().putString("theme", "system").putString("style", style).commit();
			ShadowLooper.idleMainLooper();
			v.shift = 0;
			lay();
			shot(fr, "style_" + when + "_" + style);
			for (int kind = 0; kind < 30; kind++) for (boolean on : new boolean[] { true, false })
				for (int at = 0; at < 5; at++) {
					Dress d = Dress.of(style, v.colors, kind, at / 4f, on);
					Assert.assertTrue(
						style + kind + on + at + " " + Palette.contrast(d.ink, d.fill),
						Palette.contrast(d.ink, d.fill) >= Palette.SIGN - .1
					);
				}
		}
		for (String sign : KeyboardView.WORD_SIGNS) {
			Store.prefs(k)
				.edit()
				.putString("style", Dress.STYLES[0])
				.putString("wordSign", sign)
				.putString("rowFold", "shift,star,space,back,word,delete,deleteword")
				.commit();
			ShadowLooper.idleMainLooper();
			lay();
			shot(fr, "sign_" + when + "_" + sign);
		}
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void dressedNight() throws Exception {
		dressed("night");
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
	public void dressedDay() throws Exception {
		dressed("day");
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void corners() throws Exception {
		start(1170);
		Store.prefs(k).edit().putBoolean("caps", false).commit();
		v.shift = 0;
		Bitmap[] drawn = new Bitmap[3];
		for (int i = 0; i < drawn.length; i++) {
			Store.prefs(k)
				.edit()
				.putBoolean(KeyboardView.CORNER_ALT, i > 0)
				.putBoolean(KeyboardView.CORNER_BOTH, i > 1)
				.commit();
			ShadowLooper.idleMainLooper();
			lay();
			shot(fr, "corners_" + i);
			drawn[i] = Bitmap.createBitmap(v.getWidth(), v.getHeight(), Bitmap.Config.ARGB_8888);
			v.draw(new Canvas(drawn[i]));
		}
		Assert.assertFalse(drawn[0].sameAs(drawn[1]));
		Assert.assertFalse(drawn[1].sameAs(drawn[2]));
	}

	/** Without a picture behind them the keys are whole, whatever an earlier picture left in the settings. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void wholeKeys() throws Exception {
		start(1170);
		Store.prefs(k).edit().putInt("solid", 40).commit();
		ShadowLooper.idleMainLooper();
		lay();
		Assert.assertEquals(255, g("solid"));
		float[] p = at(Board.STAR, null);
		for (String back : new String[] { "", "image" }) {
			Store.prefs(k).edit().putString("back", back).commit();
			ShadowLooper.idleMainLooper();
			lay();
			Bitmap b = Bitmap.createBitmap(v.getWidth(), v.getHeight(), Bitmap.Config.ARGB_8888);
			v.draw(new Canvas(b));
			Assert.assertEquals(
				Dress.star(Shared.Look.STARS_ID[0], Dress.STYLES[0], v.colors).fill,
				b.getPixel((int) p[0] - 50, (int) p[1] + 40)
			);
		}
	}
}
