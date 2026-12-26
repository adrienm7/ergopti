package keyboard;

import android.graphics.*;
import android.view.*;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.*;

/** Every screen, from a small phone to a large tablet, lying down, unfolding or read from right to left. */
public class ScreensTest extends Bench {

	/** Every key stands in the keyboard, apart from the others, and a finger can press it. */
	void fits(String where) throws Exception {
		Bitmap b = Bitmap.createBitmap(fr.getWidth(), fr.getHeight(), Bitmap.Config.ARGB_8888);
		fr.draw(new Canvas(b));
		Board d = (Board) g("board");
		float unit = (float) g("unit"),
			row = (float) g("rowH"),
			side = (float) g("side"),
			dp = k.getResources().getDisplayMetrics().density;
		Assert.assertTrue(where + ": rows of " + row / dp + " dp", row / dp >= 34);
		for (Board.Key q : d.keys) {
			String key = where + " key " + q.kind + " " + q.code;
			Assert.assertTrue(key, side + q.x * unit > -1 && side + (q.x + q.w) * unit < fr.getWidth() + 1);
			for (Board.Key o : d.keys)
				Assert.assertFalse(
					key + " on " + o.kind + " " + o.code,
					o != q && q.x + q.w > o.x + .02f && o.x + o.w > q.x + .02f && q.y + q.h > o.y + .02f && o.y + o.h > q.y + .02f
				);
		}
		v.shift = 0;
		k.f.e.clear();
		tap(0, "KeyJ");
		Assert.assertEquals(where, 1, k.f.e.length());
	}

	void screen(String qualifiers, int width) throws Exception {
		RuntimeEnvironment.setQualifiers(qualifiers);
		start(width);
		Store.prefs(k).edit().putBoolean("caps", false).commit();
		settle();
		for (boolean whole : new boolean[] { false, true }) {
			Store.prefs(k).edit().putBoolean("whole", whole).commit();
			settle();
			fits(qualifiers + (whole ? " whole" : ""));
		}
	}

	@Test
	public void sizes() throws Exception {
		screen("w320dp-h480dp-port-mdpi", 320);
		screen("w360dp-h640dp-port-xhdpi", 720);
		screen("w600dp-h960dp-port-hdpi", 900);
		screen("w1280dp-h800dp-land-mdpi", 1280);
		screen("w1920dp-h1200dp-land-mdpi", 1920);
		screen("w860dp-h390dp-land-xxhdpi", 2580);
	}

	/** Folding, unfolding and turning in the middle of a word lose nothing of it. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-port-480dpi")
	public void folding() throws Exception {
		start(1170);
		Store.prefs(k)
			.edit()
			.putBoolean("caps", false)
			.putBoolean("words_fr", false)
			.putBoolean("words_en", false)
			.commit();
		settle();
		v.shift = 0;
		chars("un");
		v.shift = 2;
		int[] widths = { 2100, 1170, 2580, 1170 };
		String[] q = { "w700dp-h780dp", "w390dp-h860dp-port", "w860dp-h390dp-land", "w390dp-h860dp-port" };
		for (int i = 0; i < widths.length; i++) {
			// A finger is down while the screen changes.
			float[] p = at(0, "KeyJ");
			ev(0, p[0], p[1]);
			RuntimeEnvironment.setQualifiers("+" + q[i]);
			k.onConfigurationChanged(k.getResources().getConfiguration());
			fr = (android.widget.FrameLayout) k.onCreateInputView();
			W = widths[i];
			lay();
			v = (KeyboardView) fr.getChildAt(1);
			k.onStartInput(k.i, true);
			k.onStartInputView(k.i, true);
			settle();
			v.shift = 0;
			String before = k.f.e.toString();
			chars("e");
			eq(before + "e");
			Assert.assertEquals(i % 2 == 0, (boolean) g("wide"));
		}
		eq("uneeee");
		for (int i = 0; i < 20; i++) k.tool(0);
		eq("");
	}

	/** A phone in Arabic or Hebrew: the keys keep their places, and the letters go in the order of typing. */
	@Test
	public void rightToLeft() throws Exception {
		for (String language : new String[] { "ar-ldrtl", "iw-ldrtl", "fr-ldltr" }) {
			RuntimeEnvironment.setQualifiers(language + "-w390dp-h860dp-port-480dpi");
			start(1170);
			Store.prefs(k).edit().putBoolean("caps", false).commit();
			Store.choose(k, "ergopti");
			settle();
			Assert.assertTrue(at(0, "KeyA")[0] < at(0, "KeyL")[0]);
			fits(language);
			k.f.e.clear();
			write("שלום ");
			write("عربي 12");
			eq("שלום عربي 12");
			k.word();
			k.word();
			eq("שלום ");
			for (Runnable page : new Runnable[] { k::clips, k::emojis, k::list }) {
				page.run();
				settle();
				Assert.assertEquals(fr.getWidth(), fr.getChildAt(2).getWidth());
				fr.draw(new Canvas(Bitmap.createBitmap(100, 100, Bitmap.Config.ARGB_8888)));
				k.close();
			}
		}
	}

	/** Letters twice as large, as the settings of Android allow. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-port-480dpi")
	public void largeText() throws Exception {
		RuntimeEnvironment.setFontScale(2);
		start(1170);
		settle();
		fits("large text");
		Reglages a = page();
		for (int i = Reglages.MENU; i < Reglages.PAGES.length; i++) {
			a.show(i);
			ShadowLooper.idleMainLooper();
		}
		((ViewGroup) a.findViewById(android.R.id.content)).draw(
			new Canvas(Bitmap.createBitmap(100, 100, Bitmap.Config.ARGB_8888))
		);
	}

	/** Lying down, the keyboard leaves at least a quarter of the screen to the application. */
	@Test
	public void lyingDown() throws Exception {
		for (String[] s : new String[][] {
			{ "w640dp-h360dp-land-xhdpi", "1280" },
			{ "w860dp-h390dp-land-xxhdpi", "2580" },
			{ "w915dp-h412dp-land-xxhdpi", "2745" },
		}) {
			RuntimeEnvironment.setQualifiers(s[0]);
			start(Integer.parseInt(s[1]));
			settle();
			float share = fr.getHeight() / (float) k.getResources().getDisplayMetrics().heightPixels;
			Assert.assertTrue(s[0] + ": " + share, share < .75f);
		}
	}
}
