package keyboard;

import android.view.*;
import org.junit.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.*;

/** Android 8, the oldest one the application installs on: whatever it lacks must not be asked for. */
@Config(sdk = 26, qualifiers = "w390dp-h860dp-notnight-480dpi")
public class OldestTest extends Bench {

	@Test
	public void typed() throws Exception {
		Assert.assertEquals("the least version of the manifest", 26, android.os.Build.VERSION.SDK_INT);
		start(1170);
		ready();
		chars("bjr★ il etait ");
		eq("bonjour il était ");
		k.back();
		k.tool(0);
		k.word();
		k.voice();
		k.speak();
		for (String a : Gestes.IDS) if (!a.equals(Gestes.NONE) && !a.equals(Bottom.TEXT)) k.act(a);
		for (String look : KeyboardView.LOOKS)
			for (String style : Dress.STYLES) {
				Store.prefs(k).edit().putString("look", look).putString("style", style).commit();
				ShadowLooper.idleMainLooper();
				lay();
				fr.draw(
					new android.graphics.Canvas(
						android.graphics.Bitmap.createBitmap(300, 300, android.graphics.Bitmap.Config.ARGB_8888)
					)
				);
			}
		android.view.accessibility.AccessibilityNodeProvider n = v.getAccessibilityNodeProvider();
		int keys = n.createAccessibilityNodeInfo(-1).getChildCount();
		Assert.assertTrue(keys > 40);
		// Android 8 refuses an action whose number it kept for its own: each key is read, with all of its actions.
		for (int key = 0; key < keys; key++) Assert.assertNotNull(
			n.createAccessibilityNodeInfo(key).getContentDescription()
		);
	}

	@Test
	public void opened() throws Exception {
		start(1170);
		((Clips) f(k, "clips")).add("un texte");
		Runnable[] pages = { k::clips, k::emojis, k::list };
		for (Runnable p : pages) {
			p.run();
			settle();
			fr.draw(
				new android.graphics.Canvas(
					android.graphics.Bitmap.createBitmap(300, 300, android.graphics.Bitmap.Config.ARGB_8888)
				)
			);
			Assert.assertEquals(3, fr.getChildCount());
			k.close();
		}
		Reglages a = page();
		for (int i = Reglages.MENU; i < Reglages.PAGES.length; i++) {
			a.show(i);
			ShadowLooper.idleMainLooper();
		}
		View root = ((ViewGroup) a.findViewById(android.R.id.content)).getChildAt(0);
		Assert.assertTrue(root.getHeight() > 0);
	}

	/** Its bar cannot show the keyboard behind it: it takes its color, and that of nothing around a floating one. */
	@Test
	@SuppressWarnings("deprecation")
	public void theBarOfAndroidTakesTheColorOfTheKeys() {
		for (String where : new String[] { Stand.FULL, Stand.FLOAT })
			for (String theme : new String[] { "light", "dark" }) {
				Store.prefs(org.robolectric.RuntimeEnvironment.getApplication())
					.edit()
					.putString("theme", theme)
					.putString(Stand.WHERE + Stand.NARROW, where)
					.commit();
				start(1170);
				k.setInputView(fr);
				k.onStartInputView(k.i, false);
				View stage = fr;
				while (!(stage instanceof Stage)) stage = (View) stage.getParent();
				// The width of the screen tells which place the keyboard has on it.
				stage.measure(
					View.MeasureSpec.makeMeasureSpec(1170, View.MeasureSpec.EXACTLY),
					View.MeasureSpec.makeMeasureSpec(2580, View.MeasureSpec.AT_MOST)
				);
				Window w = k.getWindow().getWindow();
				String said = where + " " + theme;
				Assert.assertEquals(said, where.equals(Stand.FLOAT) ? 0 : v.colors.back, w.getNavigationBarColor());
				Assert.assertEquals(said, 0, w.getStatusBarColor());
				Assert.assertEquals(
					said,
					theme.equals("light"),
					(w.getDecorView().getSystemUiVisibility() & View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR) != 0
				);
			}
	}

	/** The fonts of the phone and the dialogs cannot be found there; the page is written in the chosen font all the same. */
	@Test
	public void theFontOfThePages() throws Exception {
		start(1170);
		Assert.assertTrue(Fonts.phone().isEmpty());
		Store.prefs(k).edit().putString("font", "lexend").putBoolean(PageFont.ON, true).commit();
		android.app.Activity a = page();
		android.widget.TextView t = new android.widget.TextView(a);
		t.setTypeface(android.graphics.Typeface.MONOSPACE);
		((ViewGroup) a.getWindow().getDecorView()).addView(t);
		org.robolectric.util.ReflectionHelpers.<PageFont>getField(a, "pageFont").onWindowFocusChanged(false);
		a.getWindow().getDecorView().getViewTreeObserver().dispatchOnGlobalLayout();
		Assert.assertNotEquals(android.graphics.Typeface.MONOSPACE, t.getTypeface());
	}
}
