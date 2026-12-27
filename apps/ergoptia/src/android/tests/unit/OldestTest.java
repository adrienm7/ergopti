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
		Assert.assertTrue(n.createAccessibilityNodeInfo(-1).getChildCount() > 40);
		Assert.assertNotNull(n.createAccessibilityNodeInfo(3).getContentDescription());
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
}
